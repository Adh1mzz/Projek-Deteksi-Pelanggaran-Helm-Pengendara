import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

class ReleaseUpdateInfo {
  final String currentVersion;
  final String latestVersion;
  final String tagName;
  final String downloadUrl;
  final String releaseNotes;

  const ReleaseUpdateInfo({
    required this.currentVersion,
    required this.latestVersion,
    required this.tagName,
    required this.downloadUrl,
    this.releaseNotes = '',
  });
}

class UpdateCheckerService {
  static const String latestReleaseApiUrl =
      'https://api.github.com/repos/Adh1mzz/Projek-Deteksi-Pelanggaran-Helm-Pengendara/releases/latest';
  static const String fallbackReleasesPageUrl =
      'https://github.com/Adh1mzz/Projek-Deteksi-Pelanggaran-Helm-Pengendara/releases/latest';
  static const MethodChannel _nativeChannel = MethodChannel('id.motocheck.mobile/oauth');

  static bool _checkedThisSession = false;

  @visibleForTesting
  static void resetSessionCheck() {
    _checkedThisSession = false;
  }

  static String normalizeVersion(String raw) {
    var clean = raw.trim();
    if (clean.startsWith('v') || clean.startsWith('V')) {
      clean = clean.substring(1);
    }
    return clean.split('+').first.split('-').first.trim();
  }

  static bool isNewerVersion(String installed, String latest) {
    final curParts = _parseSegments(installed);
    final newParts = _parseSegments(latest);
    if (curParts.isEmpty || newParts.isEmpty) return false;
    final len = curParts.length > newParts.length ? curParts.length : newParts.length;
    for (var i = 0; i < len; i++) {
      final cur = i < curParts.length ? curParts[i] : 0;
      final nxt = i < newParts.length ? newParts[i] : 0;
      if (nxt > cur) return true;
      if (nxt < cur) return false;
    }
    return false;
  }

  static List<int> _parseSegments(String raw) {
    final norm = normalizeVersion(raw);
    if (norm.isEmpty) return const [];
    final out = <int>[];
    for (final part in norm.split('.')) {
      final parsed = int.tryParse(part.trim());
      if (parsed == null) return const [];
      out.add(parsed);
    }
    return out;
  }

  static ReleaseUpdateInfo? parseLatestRelease(
    Map<String, dynamic> json, {
    required String installedVersion,
  }) {
    if (json['draft'] == true || json['prerelease'] == true) return null;
    final tagName = (json['tag_name'] ?? '').toString().trim();
    if (tagName.isEmpty || !isNewerVersion(installedVersion, tagName)) {
      return null;
    }

    String? apkUrl;
    final assets = json['assets'];
    if (assets is List) {
      for (final item in assets) {
        if (item is Map) {
          final name = (item['name'] ?? '').toString().trim().toLowerCase();
          final url = (item['browser_download_url'] ?? '').toString().trim();
          if (name.endsWith('.apk') && url.startsWith('https://')) {
            apkUrl = url;
            break;
          }
        }
      }
    }

    final htmlUrl = (json['html_url'] ?? '').toString().trim();
    final downloadUrl = apkUrl ??
        (htmlUrl.startsWith('https://') ? htmlUrl : fallbackReleasesPageUrl);

    var notes = (json['body'] ?? '').toString().trim();
    if (notes.length > 280) {
      notes = '${notes.substring(0, 280).trimRight()}...';
    }

    return ReleaseUpdateInfo(
      currentVersion: normalizeVersion(installedVersion),
      latestVersion: normalizeVersion(tagName),
      tagName: tagName,
      downloadUrl: downloadUrl,
      releaseNotes: notes,
    );
  }

  static Future<ReleaseUpdateInfo?> fetchAvailableUpdate({
    http.Client? client,
    Future<String> Function()? installedVersionLoader,
  }) async {
    String installedVersion;
    try {
      installedVersion = installedVersionLoader != null
          ? (await installedVersionLoader()).trim()
          : (await PackageInfo.fromPlatform()).version.trim();
    } catch (_) {
      return null;
    }
    if (installedVersion.isEmpty) return null;

    final httpClient = client ?? http.Client();
    final shouldClose = client == null;
    try {
      final resp = await httpClient
          .get(
            Uri.parse(latestReleaseApiUrl),
            headers: const {'Accept': 'application/vnd.github+json'},
          )
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200) return null;
      final decoded = jsonDecode(resp.body);
      if (decoded is! Map<String, dynamic>) return null;
      return parseLatestRelease(decoded, installedVersion: installedVersion);
    } catch (_) {
      return null;
    } finally {
      if (shouldClose) httpClient.close();
    }
  }

  static Future<void> checkAndPrompt(
    BuildContext context, {
    http.Client? client,
    Future<String> Function()? installedVersionLoader,
    Future<bool> Function(String url)? urlLauncher,
    bool forceCheck = false,
  }) async {
    if (!forceCheck && _checkedThisSession) return;
    _checkedThisSession = true;

    final info = await fetchAvailableUpdate(
      client: client,
      installedVersionLoader: installedVersionLoader,
    );
    if (info == null || !context.mounted) return;

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Update Tersedia'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Versi baru MotoCheck (${info.tagName}) sudah tersedia. '
              'Versi terpasang saat ini: v${info.currentVersion}.',
            ),
            if (info.releaseNotes.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                info.releaseNotes,
                style: Theme.of(dialogCtx).textTheme.bodySmall,
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: const Text('Nanti'),
          ),
          FilledButton(
            onPressed: () async {
              Navigator.of(dialogCtx).pop();
              await _openDownloadUrl(
                context,
                info.downloadUrl,
                urlLauncher: urlLauncher,
              );
            },
            child: const Text('Unduh APK'),
          ),
        ],
      ),
    );
  }

  static Future<void> _openDownloadUrl(
    BuildContext context,
    String url, {
    Future<bool> Function(String url)? urlLauncher,
  }) async {
    var launched = false;
    try {
      if (urlLauncher != null) {
        launched = await urlLauncher(url);
      } else {
        final ok = await _nativeChannel.invokeMethod<bool>(
          'openExternalUrl',
          {'url': url},
        );
        launched = ok == true;
      }
    } catch (_) {
      launched = false;
    }

    if (!launched) {
      await Clipboard.setData(ClipboardData(text: url));
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Tautan unduhan APK disalin: $url'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }
}
