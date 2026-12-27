import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show MethodChannel, PlatformException, Uint8List;
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:share_plus/share_plus.dart';

import '../models/detection_model.dart';
import '../widgets/bounding_box_painter.dart';

class GallerySaveResult {
  final bool success;
  final bool permissionDenied;
  final String fileName;
  final String message;

  const GallerySaveResult({
    required this.success,
    required this.fileName,
    required this.message,
    this.permissionDenied = false,
  });
}

/// Helper terpusat untuk:
/// 1. Merender gambar hasil deteksi (After) beresolusi penuh via offscreen Canvas (`dart:ui`).
/// 2. Menyimpan & membersihkan pasangan file lokal Before & After per riwayat pemeriksaan.
/// 3. Menyimpan foto After/Before ke Galeri perangkat (Android MediaStore Scoped Storage).
class DetectionImageService {
  static const MethodChannel _galleryChannel =
      MethodChannel('id.motocheck.mobile/gallery');
  static const int _maxRenderDimension = 2048;

  DetectionImageService._();

  static String _sanitizeToken(String raw) {
    final cleaned = raw
        .trim()
        .toUpperCase()
        .replaceAll(RegExp(r'[^A-Z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    if (cleaned.isEmpty) return 'SCAN';
    return cleaned.length > 24 ? cleaned.substring(0, 24) : cleaned;
  }

  static String buildExportFileName({
    required bool isAfter,
    String? plateNumber,
    String? recordId,
    bool isPng = true,
    DateTime? now,
  }) {
    final ts = DateFormat('yyyyMMdd_HHmmss').format(now ?? DateTime.now());
    final tag = isAfter ? 'After' : 'Before';
    final labelSrc = (plateNumber ?? '').trim().isNotEmpty
        ? plateNumber!
        : ((recordId ?? '').trim().isNotEmpty ? recordId! : 'IMG');
    final token = _sanitizeToken(labelSrc);
    final ext = isPng ? 'png' : 'jpg';
    return 'MotoCheck_${tag}_${token}_$ts.$ext';
  }

  static Future<Directory?> _mediaDirectory() async {
    if (kIsWeb || const bool.fromEnvironment('FLUTTER_TEST')) return null;
    try {
      final base = await getApplicationDocumentsDirectory();
      final dir = Directory('${base.path}${Platform.pathSeparator}inspection_media');
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      return dir;
    } catch (_) {
      return null;
    }
  }

  static String _safeRecordKey(String recordId) {
    final clean = recordId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '');
    return clean.isEmpty ? 'unknown' : clean;
  }

  static Future<File?> getLocalBeforeFile(String recordId) async {
    if (recordId.trim().isEmpty) return null;
    final dir = await _mediaDirectory();
    if (dir == null) return null;
    final file = File('${dir.path}${Platform.pathSeparator}${_safeRecordKey(recordId)}_before.jpg');
    return (await file.exists()) ? file : null;
  }

  static Future<File?> getLocalAfterFile(String recordId) async {
    if (recordId.trim().isEmpty) return null;
    final dir = await _mediaDirectory();
    if (dir == null) return null;
    final file = File('${dir.path}${Platform.pathSeparator}${_safeRecordKey(recordId)}_after.png');
    return (await file.exists()) ? file : null;
  }

  /// Merender foto asli + seluruh bounding box & label deteksi ke buffer PNG tajam
  /// sesuai resolusi asli foto (dibatasi aman maks 2048px untuk mencegah OutOfMemory).
  static Future<Uint8List> renderAnnotatedImageBytes({
    required Uint8List rawImageBytes,
    required DetectionRecord record,
  }) async {
    if (record.boxes.isEmpty) return rawImageBytes;

    ui.Codec? codec;
    ui.FrameInfo? frame;
    ui.Image? srcImage;
    ui.Picture? picture;
    ui.Image? outImage;

    try {
      codec = await ui.instantiateImageCodec(rawImageBytes);
      frame = await codec.getNextFrame();
      srcImage = frame.image;

      final naturalW = srcImage.width;
      final naturalH = srcImage.height;
      if (naturalW <= 0 || naturalH <= 0) return rawImageBytes;

      final maxSide = math.max(naturalW, naturalH);
      final downscale =
          maxSide > _maxRenderDimension ? _maxRenderDimension / maxSide : 1.0;
      final outW = math.max(1, (naturalW * downscale).round());
      final outH = math.max(1, (naturalH * downscale).round());

      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(
        recorder,
        ui.Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()),
      );

      final srcRect = ui.Rect.fromLTWH(
        0,
        0,
        naturalW.toDouble(),
        naturalH.toDouble(),
      );
      final dstRect = ui.Rect.fromLTWH(
        0,
        0,
        outW.toDouble(),
        outH.toDouble(),
      );
      canvas.drawImageRect(
        srcImage,
        srcRect,
        dstRect,
        ui.Paint()..filterQuality = ui.FilterQuality.high,
      );

      final boxImgW = record.imageWidth > 0 ? record.imageWidth : naturalW;
      final boxImgH = record.imageHeight > 0 ? record.imageHeight : naturalH;
      final painter = BoundingBoxPainter(
        detections: record.boxes,
        imageWidth: boxImgW,
        imageHeight: boxImgH,
        scaleForResolution: true,
      );
      painter.paint(canvas, ui.Size(outW.toDouble(), outH.toDouble()));

      picture = recorder.endRecording();
      outImage = await picture.toImage(outW, outH);
      final byteData = await outImage.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return rawImageBytes;
      return byteData.buffer.asUint8List();
    } finally {
      outImage?.dispose();
      picture?.dispose();
      srcImage?.dispose();
      codec?.dispose();
    }
  }

  /// Menyimpan pasangan lokal Before (asli) dan After (hasil deteksi beranotasi) untuk riwayat.
  static Future<void> saveLocalInspectionMedia({
    required String recordId,
    required Uint8List beforeBytes,
    required DetectionRecord record,
  }) async {
    if (recordId.trim().isEmpty || beforeBytes.isEmpty) return;
    final dir = await _mediaDirectory();
    if (dir == null) return;
    final key = _safeRecordKey(recordId);
    try {
      final beforeFile = File('${dir.path}${Platform.pathSeparator}${key}_before.jpg');
      await beforeFile.writeAsBytes(beforeBytes, flush: true);

      if (record.boxes.isNotEmpty) {
        final afterBytes = await renderAnnotatedImageBytes(
          rawImageBytes: beforeBytes,
          record: record,
        );
        final afterFile = File('${dir.path}${Platform.pathSeparator}${key}_after.png');
        await afterFile.writeAsBytes(afterBytes, flush: true);
      }
    } catch (_) {
      // Jangan mengganggu alur deteksi bila penyimpanan cache lokal terkendala
    }
  }

  /// Menghapus kedua file lokal Before & After saat riwayat dihapus pengguna.
  static Future<void> deleteLocalInspectionMedia(String recordId) async {
    if (recordId.trim().isEmpty) return;
    final dir = await _mediaDirectory();
    if (dir == null) return;
    final key = _safeRecordKey(recordId);
    for (final suffix in const ['_before.jpg', '_after.png']) {
      try {
        final f = File('${dir.path}${Platform.pathSeparator}$key$suffix');
        if (await f.exists()) {
          await f.delete();
        }
      } catch (_) {}
    }
  }

  /// Mengunduh bytes foto asli (Before) dari endpoint riwayat terautentikasi.
  static Future<Uint8List?> downloadNetworkImageBytes(
    String imageUrl, {
    Map<String, String>? headers,
    http.Client? client,
  }) async {
    if (imageUrl.trim().isEmpty) return null;
    final httpClient = client ?? http.Client();
    try {
      final resp = await httpClient
          .get(Uri.parse(imageUrl), headers: headers)
          .timeout(const Duration(seconds: 30));
      if (resp.statusCode == 200 && resp.bodyBytes.isNotEmpty) {
        return resp.bodyBytes;
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      if (client == null) {
        httpClient.close();
      }
    }
  }

  /// Menyimpan bytes foto (After atau Before) ke Galeri perangkat via MediaStore Android.
  static Future<GallerySaveResult> saveToGallery({
    required Uint8List bytes,
    required bool isAfter,
    String? plateNumber,
    String? recordId,
    bool isPng = true,
    bool isEnglish = false,
  }) async {
    final fileName = buildExportFileName(
      isAfter: isAfter,
      plateNumber: plateNumber,
      recordId: recordId,
      isPng: isPng,
    );
    final mimeType = isPng ? 'image/png' : 'image/jpeg';

    if (bytes.isEmpty) {
      return GallerySaveResult(
        success: false,
        fileName: fileName,
        message: isEnglish
            ? 'Image data is empty and cannot be saved.'
            : 'Data foto kosong sehingga tidak dapat disimpan.',
      );
    }

    if (!kIsWeb && Platform.isAndroid) {
      try {
        await _galleryChannel.invokeMethod<String>('saveImageToGallery', {
          'bytes': bytes,
          'filename': fileName,
          'mimeType': mimeType,
        });
        return GallerySaveResult(
          success: true,
          fileName: fileName,
          message: isEnglish
              ? 'Saved to Gallery (Pictures/MotoCheck): $fileName'
              : 'Foto tersimpan di Galeri (Pictures/MotoCheck): $fileName',
        );
      } on PlatformException catch (e) {
        if (e.code == 'PERMISSION_DENIED') {
          final status = await Permission.storage.request();
          if (status.isGranted) {
            try {
              await _galleryChannel.invokeMethod<String>('saveImageToGallery', {
                'bytes': bytes,
                'filename': fileName,
                'mimeType': mimeType,
              });
              return GallerySaveResult(
                success: true,
                fileName: fileName,
                message: isEnglish
                    ? 'Saved to Gallery (Pictures/MotoCheck): $fileName'
                    : 'Foto tersimpan di Galeri (Pictures/MotoCheck): $fileName',
              );
            } catch (retryErr) {
              return GallerySaveResult(
                success: false,
                fileName: fileName,
                message: isEnglish
                    ? 'Failed to save photo: $retryErr'
                    : 'Gagal menyimpan foto ke galeri: $retryErr',
              );
            }
          }
          return GallerySaveResult(
            success: false,
            permissionDenied: true,
            fileName: fileName,
            message: isEnglish
                ? 'Gallery storage permission was denied.'
                : 'Izin penyimpanan galeri ditolak.',
          );
        }
        return GallerySaveResult(
          success: false,
          fileName: fileName,
          message: isEnglish
              ? 'Failed to save photo: ${e.message ?? e.code}'
              : 'Gagal menyimpan foto: ${e.message ?? e.code}',
        );
      } catch (e) {
        return GallerySaveResult(
          success: false,
          fileName: fileName,
          message: isEnglish
              ? 'Failed to save photo: $e'
              : 'Gagal menyimpan foto: $e',
        );
      }
    }

    // Fallback aman untuk Web / iOS / Desktop
    try {
      if (kIsWeb) {
        await Share.shareXFiles(
          [XFile.fromData(bytes, name: fileName, mimeType: mimeType)],
          subject: fileName,
        );
      } else {
        final dir = await getTemporaryDirectory();
        final file = File('${dir.path}${Platform.pathSeparator}$fileName');
        await file.writeAsBytes(bytes, flush: true);
        await Share.shareXFiles([XFile(file.path)], subject: fileName);
      }
      return GallerySaveResult(
        success: true,
        fileName: fileName,
        message: isEnglish
            ? 'Photo ready to save: $fileName'
            : 'Foto siap disimpan: $fileName',
      );
    } catch (e) {
      return GallerySaveResult(
        success: false,
        fileName: fileName,
        message: isEnglish
            ? 'Failed to export photo: $e'
            : 'Gagal mengekspor foto: $e',
      );
    }
  }
}
