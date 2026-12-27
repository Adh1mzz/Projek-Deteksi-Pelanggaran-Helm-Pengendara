import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb, Uint8List;
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';

import '../core/constants/api_config.dart';
import '../core/theme/app_theme.dart';
import '../models/detection_model.dart';
import '../providers/auth_provider.dart';
import '../providers/detection_provider.dart';
import '../providers/locale_provider.dart';
import '../services/detection_image_service.dart';
import '../widgets/bounding_box_painter.dart';
import '../widgets/skeleton_card.dart';
import '../widgets/tnkb_plate_card.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _reload({String? status, String? search}) async {
    final token = context.read<AuthProvider>().accessToken;
    if (token == null || token.isEmpty) return;
    await context.read<DetectionProvider>().loadHistory(
          token,
          status: status,
          search: search,
        );
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      _reload(search: value);
    });
  }

  Future<bool> _confirmAndDelete(DetectionRecord record) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus Riwayat?'),
        content: Text(
          'Catatan pemeriksaan ${record.plateNumber.isNotEmpty ? record.plateNumber : 'ini'} akan dihapus secara permanen.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.violation),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return false;

    final token = context.read<AuthProvider>().accessToken;
    if (token == null) return false;
    final ok = await context.read<DetectionProvider>().deleteRecord(
          token: token,
          recordId: record.id,
        );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ok ? 'Riwayat dihapus.' : 'Gagal menghapus riwayat.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
    return ok;
  }

  Future<void> _showEditPlateDialog(DetectionRecord record) async {
    final plateCtrl = TextEditingController(text: record.plateNumber);
    final token = context.read<AuthProvider>().accessToken;
    if (token == null) return;

    final newPlate = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Ubah Plat Nomor'),
        content: TextField(
          controller: plateCtrl,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(
            labelText: 'Nomor Plat',
            hintText: 'Contoh: N 1234 ABC',
          ),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(plateCtrl.text.trim()),
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
    if (newPlate == null || !mounted) return;

    final res = await context.read<DetectionProvider>().updatePlateNumber(
          token: token,
          recordId: record.id,
          newPlateNumber: newPlate,
        );
    if (mounted && res != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Plat nomor berhasil diperbarui.'),
          backgroundColor: AppColors.compliant,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _openDetailSheet(DetectionRecord initialRecord) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) {
        return Consumer<DetectionProvider>(
          builder: (ctx, detProvider, _) {
            final record = detProvider.history.firstWhere(
              (r) => r.id == initialRecord.id,
              orElse: () => initialRecord,
            );
            final token = ctx.read<AuthProvider>().accessToken;
            final imgUrl = ApiConfig.resolveMediaUrl(record.imageUrl);
            final imgHeaders = (token != null && token.isNotEmpty)
                ? {'Authorization': 'Bearer $token'}
                : null;
            final timeStr = record.createdAt != null
                ? DateFormat('d MMM yyyy, HH:mm').format(record.createdAt!.toLocal())
                : '-';

            return DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.85,
              maxChildSize: 0.95,
              minChildSize: 0.5,
              builder: (_, scrollController) {
                return ListView(
                  controller: scrollController,
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.grey.shade400,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Detail Pemeriksaan',
                          style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                        IconButton(
                          onPressed: () async {
                            Navigator.of(ctx).pop();
                            await _confirmAndDelete(record);
                          },
                          icon: const Icon(
                            LucideIcons.trash2,
                            color: AppColors.violation,
                          ),
                          tooltip: 'Hapus',
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    _HistoryDetailPhotoSection(
                      record: record,
                      imageUrl: imgUrl,
                      imageHeaders: imgHeaders,
                      recentBeforeBytes: detProvider.getRecentBeforeBytes(record.id),
                    ),
                    const SizedBox(height: 14),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          children: [
                            _DetailRow(
                              label: 'Status',
                              value: record.isViolation
                                  ? 'Pelanggaran (Tanpa Helm)'
                                  : (record.isCompliant
                                      ? 'Patuh (Memakai Helm)'
                                      : 'Tidak Terdeteksi'),
                              valueColor: record.isViolation
                                  ? AppColors.violation
                                  : AppColors.compliant,
                            ),
                            const Divider(height: 20),
                            _DetailRow(label: 'Waktu', value: timeStr),
                            const Divider(height: 20),
                            _DetailRow(
                              label: 'Lokasi',
                              value: record.location.isNotEmpty
                                  ? record.location
                                  : '-',
                            ),
                            const Divider(height: 20),
                            _DetailRow(
                              label: 'Pengendara / Helm',
                              value:
                                  '${record.riderCount} orang • ${record.helmetCount} pakai helm • ${record.withoutHelmetCount} tanpa helm',
                            ),
                            const Divider(height: 20),
                            _DetailRow(
                              label: 'Boncengan / Spion',
                              value:
                                  '${record.isPillion ? 'Boncengan (${record.pillionCount})' : 'Sendiri'} • ${record.mirrorStatus}',
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    TnkbPlateCard(
                      plateNumber: record.plateNumber,
                      plateRegion: record.resolvedPlateRegion,
                      onEditPressed: () => _showEditPlateDialog(record),
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final detection = context.watch<DetectionProvider>();
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final strings = AppStrings.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(strings.historyTitle),
        actions: [
          IconButton(
            onPressed: detection.history.isEmpty
                ? null
                : () async {
                    try {
                      await detection.exportHistoryCsv();
                    } catch (e) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              strings.isEn
                                  ? 'Failed to export CSV: $e'
                                  : 'Gagal mengekspor CSV: $e',
                            ),
                            backgroundColor: AppColors.violation,
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                      }
                    }
                  },
            icon: const Icon(LucideIcons.download),
            tooltip: strings.isEn ? 'Export CSV' : 'Ekspor CSV',
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Kolom Pencarian
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 10),
              child: TextField(
                controller: _searchCtrl,
                onChanged: _onSearchChanged,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: strings.searchPlateHint,
                  prefixIcon: const Icon(LucideIcons.search),
                  suffixIcon: _searchCtrl.text.isNotEmpty
                      ? IconButton(
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() {});
                            _reload(search: '');
                          },
                          icon: const Icon(LucideIcons.x),
                        )
                      : null,
                ),
              ),
            ),

            // Chip Filter Horizontal
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                children: [
                  _FilterChipItem(
                    label: strings.filterAll,
                    selected: detection.activeFilter == 'semua',
                    onTap: () => _reload(status: 'semua'),
                  ),
                  const SizedBox(width: 8),
                  _FilterChipItem(
                    label: strings.compliant,
                    selected: detection.activeFilter == 'patuh',
                    onTap: () => _reload(status: 'patuh'),
                  ),
                  const SizedBox(width: 8),
                  _FilterChipItem(
                    label: strings.violations,
                    selected: detection.activeFilter == 'pelanggaran',
                    onTap: () => _reload(status: 'pelanggaran'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),

            // Daftar Riwayat
            Expanded(
              child: RefreshIndicator(
                onRefresh: () => _reload(),
                child: detection.isLoadingHistory && detection.history.isEmpty
                    ? ListView(
                        physics: AppTheme.platformScrollPhysics,
                        padding: const EdgeInsets.fromLTRB(20, 4, 20, 104),
                        children: const [
                          SkeletonCardList(count: 5, cardHeight: 88),
                        ],
                      )
                    : detection.errorMessage != null && detection.history.isEmpty
                        ? ListView(
                            physics: AppTheme.platformScrollPhysics,
                            children: [
                              const SizedBox(height: 80),
                              const Icon(
                                LucideIcons.wifiOff,
                                size: 44,
                                color: AppColors.violation,
                              ),
                              const SizedBox(height: 12),
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 24),
                                child: Text(
                                  detection.errorMessage!,
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 14),
                              Center(
                                child: OutlinedButton.icon(
                                  onPressed: () => _reload(),
                                  icon: const Icon(LucideIcons.refreshCw, size: 16),
                                  label: const Text('Coba lagi'),
                                ),
                              ),
                            ],
                          )
                        : detection.history.isEmpty
                        ? ListView(
                            physics: AppTheme.platformScrollPhysics,
                            children: [
                              const SizedBox(height: 80),
                              Icon(
                                LucideIcons.receiptText,
                                size: 48,
                                color: isDark
                                    ? AppColors.darkTextSecondary
                                    : AppColors.lightTextSecondary,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                strings.isEn
                                    ? 'No history records yet'
                                    : 'Belum ada data riwayat',
                                textAlign: TextAlign.center,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                strings.isEn
                                    ? 'Inspection results will appear here automatically.'
                                    : 'Hasil pemeriksaan akan muncul otomatis di sini.',
                                textAlign: TextAlign.center,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: isDark
                                      ? AppColors.darkTextSecondary
                                      : AppColors.lightTextSecondary,
                                ),
                              ),
                            ],
                          )
                        : ListView.separated(
                            physics: AppTheme.platformScrollPhysics,
                            padding: const EdgeInsets.fromLTRB(20, 4, 20, 104),
                            itemCount: detection.history.length,
                            separatorBuilder: (_, _) => const SizedBox(height: 10),
                            itemBuilder: (context, index) {
                              final item = detection.history[index];
                              return Dismissible(
                                key: ValueKey(item.id),
                                direction: DismissDirection.endToStart,
                                confirmDismiss: (_) => _confirmAndDelete(item),
                                background: Container(
                                  alignment: Alignment.centerRight,
                                  padding: const EdgeInsets.only(right: 20),
                                  decoration: BoxDecoration(
                                    color: AppColors.violation,
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: const Icon(
                                    LucideIcons.trash2,
                                    color: Colors.white,
                                  ),
                                ),
                                child: TweenAnimationBuilder<double>(
                                  tween: Tween(begin: 0, end: 1),
                                  duration: Duration(
                                    milliseconds: 280 + (index.clamp(0, 5) * 45),
                                  ),
                                  curve: Curves.easeOutCubic,
                                  builder: (context, value, child) => Opacity(
                                    opacity: value,
                                    child: Transform.translate(
                                      offset: Offset(0, 12 * (1 - value)),
                                      child: child,
                                    ),
                                  ),
                                  child: _HistoryCard(
                                    record: item,
                                    onTap: () => _openDetailSheet(item),
                                    onDelete: () => _confirmAndDelete(item),
                                  ),
                                ),
                              );
                            },
                          ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilterChipItem extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _FilterChipItem({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      selectedColor: theme.colorScheme.primary,
      labelStyle: TextStyle(
        color: selected ? Colors.white : theme.colorScheme.onSurface,
        fontWeight: FontWeight.w600,
      ),
      showCheckmark: false,
    );
  }
}

class _HistoryCard extends StatelessWidget {
  final DetectionRecord record;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  const _HistoryCard({
    required this.record,
    required this.onTap,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final token = context.watch<AuthProvider>().accessToken;
    final imgUrl = ApiConfig.resolveMediaUrl(record.imageUrl);
    final imgHeaders = (token != null && token.isNotEmpty)
        ? {'Authorization': 'Bearer $token'}
        : null;
    final statusColor = record.isViolation
        ? AppColors.violation
        : (record.isCompliant ? AppColors.compliant : AppColors.warning);
    final statusBg = record.isViolation
        ? (isDark ? AppColors.violationSoftDark : AppColors.violationSoftLight)
        : (record.isCompliant
            ? (isDark ? AppColors.compliantSoftDark : AppColors.compliantSoftLight)
            : AppColors.warning.withValues(alpha: 0.14));
    final statusLabel = record.isViolation
        ? 'Pelanggaran'
        : (record.isCompliant ? 'Patuh' : 'Belum Jelas');
    final timeStr = record.createdAt != null
        ? DateFormat('d MMM, HH:mm').format(record.createdAt!.toLocal())
        : '-';

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 64,
                  height: 64,
                  child: imgUrl.isNotEmpty
                      ? Image.network(
                          imgUrl,
                          headers: imgHeaders,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => Container(
                            color: isDark
                                ? AppColors.darkBackground
                                : AppColors.lightBackground,
                            child: const Icon(LucideIcons.image, size: 26),
                          ),
                        )
                      : Container(
                          color: isDark
                              ? AppColors.darkBackground
                              : AppColors.lightBackground,
                          child: const Icon(LucideIcons.image, size: 26),
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            record.plateNumber.isNotEmpty
                                ? record.plateNumber
                                : 'Plat Tidak Terbaca',
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: statusBg,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            statusLabel,
                            style: TextStyle(
                              color: statusColor,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      record.resolvedPlateRegion,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: isDark
                            ? AppColors.darkTextSecondary
                            : AppColors.lightTextSecondary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '$timeStr${record.location.isNotEmpty ? ' • ${record.location}' : ''}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: isDark
                            ? AppColors.darkTextSecondary
                            : AppColors.lightTextSecondary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: onDelete,
                icon: Icon(
                  LucideIcons.trash2,
                  size: 20,
                  color: isDark
                      ? AppColors.darkTextSecondary
                      : AppColors.lightTextSecondary,
                ),
                tooltip: 'Hapus',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;

  const _DetailRow({
    required this.label,
    required this.value,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 116,
          child: Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: isDark
                      ? AppColors.darkTextSecondary
                      : AppColors.lightTextSecondary,
                ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: valueColor,
                ),
          ),
        ),
      ],
    );
  }
}

class _HistoryDetailPhotoSection extends StatefulWidget {
  final DetectionRecord record;
  final String imageUrl;
  final Map<String, String>? imageHeaders;
  final Uint8List? recentBeforeBytes;

  const _HistoryDetailPhotoSection({
    required this.record,
    required this.imageUrl,
    required this.imageHeaders,
    this.recentBeforeBytes,
  });

  @override
  State<_HistoryDetailPhotoSection> createState() =>
      _HistoryDetailPhotoSectionState();
}

class _HistoryDetailPhotoSectionState extends State<_HistoryDetailPhotoSection> {
  File? _localBeforeFile;
  File? _localAfterFile;
  late bool _showAfter;
  bool _isSaving = false;

  bool get _hasAfterCapability =>
      _localAfterFile != null || widget.record.boxes.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _showAfter = widget.record.boxes.isNotEmpty;
    _loadLocalFiles();
  }

  Future<void> _loadLocalFiles() async {
    final beforeF = await DetectionImageService.getLocalBeforeFile(widget.record.id);
    final afterF = await DetectionImageService.getLocalAfterFile(widget.record.id);
    if (!mounted) return;
    setState(() {
      _localBeforeFile = beforeF;
      _localAfterFile = afterF;
      if (afterF != null) {
        _showAfter = true;
      }
    });
  }

  Future<Uint8List?> _resolveBeforeBytes() async {
    if (widget.recentBeforeBytes != null && widget.recentBeforeBytes!.isNotEmpty) {
      return widget.recentBeforeBytes;
    }
    if (!kIsWeb && _localBeforeFile != null && await _localBeforeFile!.exists()) {
      try {
        final b = await _localBeforeFile!.readAsBytes();
        if (b.isNotEmpty) return b;
      } catch (_) {}
    }
    if (widget.imageUrl.isNotEmpty) {
      return DetectionImageService.downloadNetworkImageBytes(
        widget.imageUrl,
        headers: widget.imageHeaders,
      );
    }
    return null;
  }

  Future<void> _savePhoto({required bool saveAfter}) async {
    if (_isSaving || !mounted) return;
    final isEn = AppStrings.of(context, listen: false).isEn;
    setState(() => _isSaving = true);

    try {
      Uint8List? bytesToSave;
      bool isPng = false;

      if (saveAfter && _hasAfterCapability) {
        if (!kIsWeb && _localAfterFile != null && await _localAfterFile!.exists()) {
          try {
            bytesToSave = await _localAfterFile!.readAsBytes();
            isPng = true;
          } catch (_) {}
        }
        if (bytesToSave == null || bytesToSave.isEmpty) {
          final beforeBytes = await _resolveBeforeBytes();
          if (beforeBytes != null && beforeBytes.isNotEmpty) {
            bytesToSave = await DetectionImageService.renderAnnotatedImageBytes(
              rawImageBytes: beforeBytes,
              record: widget.record,
            );
            isPng = true;
            // Cache lokal agar kunjungan berikutnya instan
            DetectionImageService.saveLocalInspectionMedia(
              recordId: widget.record.id,
              beforeBytes: beforeBytes,
              record: widget.record,
            );
          }
        }
      } else {
        bytesToSave = await _resolveBeforeBytes();
        isPng = false;
      }

      if (!mounted) return;
      if (bytesToSave == null || bytesToSave.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isEn
                  ? 'Photo is unavailable or could not be downloaded.'
                  : 'Foto tidak tersedia atau gagal diunduh dari server.',
            ),
            backgroundColor: AppColors.violation,
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }

      final res = await DetectionImageService.saveToGallery(
        bytes: bytesToSave,
        isAfter: saveAfter && _hasAfterCapability,
        plateNumber: widget.record.plateNumber,
        recordId: widget.record.id,
        isPng: isPng,
        isEnglish: isEn,
      );

      if (!mounted) return;
      if (res.success) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(res.message),
            backgroundColor: AppColors.compliant,
            behavior: SnackBarBehavior.floating,
          ),
        );
      } else if (res.permissionDenied) {
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(isEn ? 'Gallery Permission Required' : 'Izin Galeri Diperlukan'),
            content: Text(
              isEn
                  ? 'Storage permission is required to save photos to your gallery.'
                  : 'Aplikasi memerlukan izin penyimpanan untuk menyimpan foto ke galeri.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(isEn ? 'Close' : 'Tutup'),
              ),
              FilledButton(
                onPressed: () async {
                  Navigator.of(ctx).pop();
                  await openAppSettings();
                },
                child: Text(isEn ? 'Open Settings' : 'Buka Pengaturan'),
              ),
            ],
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(res.message),
            backgroundColor: AppColors.violation,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isEn ? 'Failed to save photo: $e' : 'Gagal menyimpan foto: $e',
            ),
            backgroundColor: AppColors.violation,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  Widget _buildBaseImage({required BoxFit fit}) {
    if (widget.recentBeforeBytes != null && widget.recentBeforeBytes!.isNotEmpty) {
      return Image.memory(widget.recentBeforeBytes!, fit: fit);
    }
    if (!kIsWeb && _localBeforeFile != null) {
      return Image.file(
        _localBeforeFile!,
        fit: fit,
        errorBuilder: (_, _, _) => _buildNetworkFallback(fit: fit),
      );
    }
    return _buildNetworkFallback(fit: fit);
  }

  Widget _buildNetworkFallback({required BoxFit fit}) {
    if (widget.imageUrl.isEmpty) {
      return Container(
        color: Colors.grey.shade200,
        child: const Center(child: Icon(LucideIcons.imageOff, size: 36)),
      );
    }
    return Image.network(
      widget.imageUrl,
      headers: widget.imageHeaders,
      fit: fit,
      errorBuilder: (_, _, _) => Container(
        color: Colors.grey.shade200,
        child: const Center(child: Icon(LucideIcons.imageOff, size: 36)),
      ),
    );
  }

  Widget _buildPhotoContent({required bool showAfter}) {
    if (showAfter && _hasAfterCapability) {
      if (!kIsWeb && _localAfterFile != null) {
        return Image.file(
          _localAfterFile!,
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) => _buildLiveAnnotatedOverlay(),
        );
      }
      return _buildLiveAnnotatedOverlay();
    }
    return _buildBaseImage(fit: BoxFit.contain);
  }

  Widget _buildLiveAnnotatedOverlay() {
    final rec = widget.record;
    if (rec.boxes.isNotEmpty && rec.imageWidth > 0 && rec.imageHeight > 0) {
      return Center(
        child: AspectRatio(
          aspectRatio: rec.imageWidth / rec.imageHeight,
          child: Stack(
            fit: StackFit.expand,
            children: [
              _buildBaseImage(fit: BoxFit.fill),
              CustomPaint(
                painter: BoundingBoxPainter(
                  detections: rec.boxes,
                  imageWidth: rec.imageWidth,
                  imageHeight: rec.imageHeight,
                ),
              ),
            ],
          ),
        ),
      );
    }
    return _buildBaseImage(fit: BoxFit.contain);
  }

  void _openFullScreen() {
    final activeAfter = _showAfter && _hasAfterCapability;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
            title: Text(
              activeAfter ? 'Hasil Deteksi (After)' : 'Foto Asli (Before)',
              style: const TextStyle(color: Colors.white),
            ),
            actions: [
              IconButton(
                onPressed: () => _savePhoto(saveAfter: activeAfter),
                icon: const Icon(LucideIcons.download, color: Colors.white),
                tooltip: 'Simpan Foto',
              ),
            ],
          ),
          body: Center(
            child: InteractiveViewer(
              minScale: 1.0,
              maxScale: 4.0,
              child: _buildPhotoContent(showAfter: activeAfter),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasAnyPhoto = widget.imageUrl.isNotEmpty ||
        widget.recentBeforeBytes != null ||
        _localBeforeFile != null ||
        _localAfterFile != null;
    if (!hasAnyPhoto) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isEn = AppStrings.of(context).isEn;
    final activeAfter = _showAfter && _hasAfterCapability;
    final mutedBg = isDark
        ? Colors.white.withValues(alpha: 0.065)
        : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.55);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Switcher Before / After serasi dengan tema aktif
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: mutedBg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: theme.colorScheme.outline),
          ),
          child: Row(
            children: [
              Expanded(
                child: _BeforeAfterPill(
                  label: isEn ? 'After (Detected)' : 'After (Deteksi)',
                  icon: LucideIcons.scan,
                  selected: activeAfter,
                  enabled: _hasAfterCapability,
                  onTap: _hasAfterCapability
                      ? () => setState(() => _showAfter = true)
                      : null,
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: _BeforeAfterPill(
                  label: isEn ? 'Before (Original)' : 'Before (Asli)',
                  icon: LucideIcons.image,
                  selected: !activeAfter,
                  enabled: true,
                  onTap: () => setState(() => _showAfter = false),
                ),
              ),
            ],
          ),
        ),
        if (!_hasAfterCapability) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              Icon(
                LucideIcons.info,
                size: 14,
                color: isDark
                    ? AppColors.darkTextSecondary
                    : AppColors.lightTextSecondary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  isEn
                      ? 'Annotated (After) image is not available for this legacy record.'
                      : 'Foto hasil deteksi (After) belum tersedia untuk riwayat lama ini.',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: isDark
                        ? AppColors.darkTextSecondary
                        : AppColors.lightTextSecondary,
                  ),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: Container(
            decoration: BoxDecoration(
              color: isDark ? AppColors.darkBackground : AppColors.lightBackground,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: theme.colorScheme.outline),
            ),
            child: AspectRatio(
              aspectRatio: 4 / 3,
              child: GestureDetector(
                onTap: _openFullScreen,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    InteractiveViewer(
                      minScale: 1,
                      maxScale: 3.5,
                      child: _buildPhotoContent(showAfter: activeAfter),
                    ),
                    // Tombol Simpan Foto (After / Before)
                    Positioned(
                      left: 10,
                      bottom: 10,
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: _isSaving
                              ? null
                              : () => _savePhoto(saveAfter: activeAfter),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.66),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (_isSaving)
                                  const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                else
                                  const Icon(
                                    LucideIcons.download,
                                    size: 15,
                                    color: Colors.white,
                                  ),
                                const SizedBox(width: 5),
                                Text(
                                  _isSaving
                                      ? (isEn ? 'Saving...' : 'Menyimpan...')
                                      : (activeAfter
                                          ? (isEn ? 'Save After' : 'Simpan After')
                                          : (isEn
                                              ? 'Save Before'
                                              : 'Simpan Before')),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    // Tombol Perbesar
                    Positioned(
                      right: 10,
                      bottom: 10,
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: _openFullScreen,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.62),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  LucideIcons.zoomIn,
                                  size: 15,
                                  color: Colors.white,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  isEn ? 'Zoom' : 'Perbesar',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _BeforeAfterPill extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final bool enabled;
  final VoidCallback? onTap;

  const _BeforeAfterPill({
    required this.label,
    required this.icon,
    required this.selected,
    required this.enabled,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final textColor = !enabled
        ? (isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary)
            .withValues(alpha: 0.5)
        : (selected
            ? theme.colorScheme.primary
            : (isDark
                ? AppColors.darkTextSecondary
                : AppColors.lightTextSecondary));

    return InkWell(
      borderRadius: BorderRadius.circular(9),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
        decoration: BoxDecoration(
          color: selected ? theme.colorScheme.surface : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
          border: selected ? Border.all(color: theme.colorScheme.outline) : null,
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.08),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 14, color: textColor),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  color: textColor,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
