import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/theme/app_theme.dart';
import '../providers/locale_provider.dart';

class _GuideStepSpec {
  final int tabIndex;
  final IconData icon;
  final String titleId;
  final String titleEn;
  final String? introId;
  final String? introEn;
  final String bodyId;
  final String bodyEn;
  final List<String> bulletsId;
  final List<String> bulletsEn;

  const _GuideStepSpec({
    required this.tabIndex,
    required this.icon,
    required this.titleId,
    required this.titleEn,
    this.introId,
    this.introEn,
    required this.bodyId,
    required this.bodyEn,
    required this.bulletsId,
    required this.bulletsEn,
  });
}

/// Overlay tur interaktif "Lihat Panduan" untuk MotoCheck.
///
/// Urutan tab WAJIB (bukan kiri-ke-kanan):
/// 1. Deteksi (index 1) -> 2. Riwayat (index 2) -> 3. Beranda (index 0) -> 4. Profil (index 3)
///
/// Efek visual:
/// - Latar belakang + tab lain diblur lembut (`BackdropFilter` sigma 5.5 + scrim adaptif tema)
/// - Area tab target pada Bottom Navigation Bar dipotong tajam (`PathFillType.evenOdd`)
///   mencakup lingkaran convex/FAB + label tanpa terpotong, disertai glow aksen tema aktif
/// - Kartu penjelasan tajam berada di lapisan teratas dengan auto-advance + kontrol lengkap
class InteractiveGuideOverlay extends StatefulWidget {
  final List<GlobalKey> navTabKeys;
  final ValueChanged<int> onSwitchTab;
  final VoidCallback onClose;
  final AppPresetPalette palette;
  final Duration stepDuration;

  const InteractiveGuideOverlay({
    super.key,
    required this.navTabKeys,
    required this.onSwitchTab,
    required this.onClose,
    required this.palette,
    this.stepDuration = const Duration(milliseconds: 6500),
  });

  /// Urutan langkah resmi tur MotoCheck (publik agar dapat diverifikasi di unit/widget test).
  static const List<int> stepTabOrder = [1, 2, 0, 3];

  static const double blurSigma = 5.5;

  @override
  State<InteractiveGuideOverlay> createState() =>
      _InteractiveGuideOverlayState();
}

class _InteractiveGuideOverlayState extends State<InteractiveGuideOverlay>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  static const List<_GuideStepSpec> _steps = [
    // Langkah 1 — Deteksi (index 1)
    _GuideStepSpec(
      tabIndex: 1,
      icon: LucideIcons.scanLine,
      titleId: 'Tab Deteksi (Pemeriksaan AI)',
      titleEn: 'Detect Tab (AI Inspection)',
      introId:
          'Selamat datang di MotoCheck — aplikasi pemeriksaan keselamatan berkendara roda dua berbasis AI untuk mendeteksi kelengkapan helm, spion, boncengan, dan plat nomor TNKB secara cepat & akurat.',
      introEn:
          'Welcome to MotoCheck — an AI-powered motorcycle safety inspection app for detecting helmets, mirrors, pillion riders, and TNKB license plates quickly & accurately.',
      bodyId:
          'Gunakan halaman Pemeriksaan untuk memindai pengendara langsung di lapangan:',
      bodyEn:
          'Use the Inspection tab to scan motorcycle riders directly in the field:',
      bulletsId: [
        'Tekan Ambil Foto (kamera) atau Pilih Galeri untuk memulai deteksi AI.',
        'Lihat kotak & label helm, spion, boncengan, dan plat nomor TNKB secara detail.',
        'Gunakan Kotak Aktif, Perbesar, Simpan Foto ke galeri, serta Salin / Ubah Plat.',
      ],
      bulletsEn: [
        'Tap Take Photo (camera) or Gallery to run AI detection.',
        'Review boxes & labels for helmets, mirrors, pillion riders, and TNKB plates.',
        'Use Boxes On, Zoom, Save Photo to gallery, and Copy / Edit Plate.',
      ],
    ),
    // Langkah 2 — Riwayat (index 2)
    _GuideStepSpec(
      tabIndex: 2,
      icon: LucideIcons.receiptText,
      titleId: 'Tab Riwayat Pemeriksaan',
      titleEn: 'Inspection History Tab',
      bodyId:
          'Semua hasil pemeriksaan tersimpan rapi dan mudah ditelusuri kembali di sini:',
      bodyEn:
          'Every inspection record is neatly stored and searchable from this tab:',
      bulletsId: [
        'Cari catatan berdasarkan plat nomor atau lokasi, dan saring Semua / Patuh / Pelanggaran.',
        'Ketuk item untuk membuka Detail Pemeriksaan, bandingkan foto After (Deteksi) & Before (Asli), lalu tekan Simpan Foto.',
        'Koreksi plat nomor, ekspor laporan CSV, atau hapus riwayat dengan geser kiri / ikon sampah.',
      ],
      bulletsEn: [
        'Search by license plate or location, and filter by All / Compliant / Violations.',
        'Tap any item to open Details, switch between After (Detected) & Before (Original), and Save Photo.',
        'Edit plate numbers, export CSV reports, or delete records via swipe / trash icon.',
      ],
    ),
    // Langkah 3 — Beranda (index 0) — 100% sesuai audit kode home_screen.dart
    _GuideStepSpec(
      tabIndex: 0,
      icon: LucideIcons.house,
      titleId: 'Tab Beranda (Ringkasan Lapangan)',
      titleEn: 'Home Tab (Field Dashboard)',
      bodyId:
          'Pantau kondisi lapangan dan statistik kepatuhan secara real-time dalam satu layar:',
      bodyEn:
          'Monitor live field conditions and compliance metrics at a glance:',
      bulletsId: [
        'Header sapaan dinamis, notifikasi, pintasan profil, serta kartu Cuaca Real-Time berbasis GPS (termasuk ganti kota & prakiraan 5 jam).',
        'Grid ringkasan Patuh & Pelanggaran lengkap dengan grafik tren animasi.',
        'Strip cepat Bot Telegram (@DeteksiPelanggaran_bot), aksi cepat Ambil Foto / Pilih Galeri, dan timeline Pemeriksaan Terbaru.',
      ],
      bulletsEn: [
        'Dynamic greeting header, notifications, profile shortcut, and GPS Real-Time Weather card (with city switch & 5-hour forecast).',
        'Compliant & Violations summary cards paired with animated trend charts.',
        'Quick Telegram Bot strip (@DeteksiPelanggaran_bot), fast Take Photo / Gallery buttons, and Recent Inspections timeline.',
      ],
    ),
    // Langkah 4 — Profil (index 3) — 100% sesuai audit kode profile_screen.dart
    _GuideStepSpec(
      tabIndex: 3,
      icon: LucideIcons.userRound,
      titleId: 'Tab Profil & Pengaturan',
      titleEn: 'Profile & Settings Tab',
      bodyId:
          'Kelola akun petugas, tampilan aplikasi, bahasa, hingga integrasi Telegram di sini:',
      bodyEn:
          'Manage officer profile, app appearance, language, and Telegram integration here:',
      bulletsId: [
        'Atur akun lewat Lihat Profil, Ubah Profil, Ubah Kata Sandi, serta Hubungkan Telegram (@DeteksiPelanggaran_bot).',
        'Kustomisasi Ubah Tema (terang/gelap), 6 Pilihan Warna, 3 Animasi Sapuan Tema, dan Bahasa Aplikasi (ID/EN).',
        'Ulangi tur kapan saja via Lihat Panduan, cek Bantuan & Tentang Aplikasi (MotoCheck), atau Keluar Akun.',
      ],
      bulletsEn: [
        'Manage View Profile, Edit Profile, Change Password, and Connect Telegram (@DeteksiPelanggaran_bot).',
        'Customize Theme (light/dark), 6 Color Themes, 3 Theme Sweep Animations, and App Language (ID/EN).',
        'Replay this tour via View Guide, check Help & About App (MotoCheck), or Sign Out.',
      ],
    ),
  ];

  int _stepIndex = 0;
  int _stepGeneration = 0;
  bool _isPaused = false;
  bool _isClosed = false;

  late final AnimationController _fadeController;
  late final AnimationController _spotlightController;
  late final AnimationController _progressController;

  Rect? _fromRect;
  Rect? _toRect;
  Rect? _currentRect;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    _fadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    );
    _spotlightController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 360),
    )..addListener(_onSpotlightTick);

    _progressController = AnimationController(
      vsync: this,
      duration: widget.stepDuration,
    )..addStatusListener(_onProgressStatus);

    _fadeController.forward();
    _enterStep(0, animateSpotlight: false, notifyTabSwitch: false);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_isClosed) return;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      if (_progressController.isAnimating) {
        _progressController.stop();
      }
    } else if (state == AppLifecycleState.resumed) {
      if (!_isPaused && mounted && !_isClosed) {
        _progressController.forward();
      }
    }
  }

  @override
  void dispose() {
    _isClosed = true;
    WidgetsBinding.instance.removeObserver(this);
    _spotlightController.removeListener(_onSpotlightTick);
    _progressController.removeStatusListener(_onProgressStatus);
    _fadeController.dispose();
    _spotlightController.dispose();
    _progressController.dispose();
    super.dispose();
  }

  void _onSpotlightTick() {
    if (!mounted || _toRect == null) return;
    final t = Curves.easeOutCubic.transform(_spotlightController.value);
    final lerped = Rect.lerp(_fromRect ?? _toRect!, _toRect!, t);
    if (lerped != null) {
      setState(() => _currentRect = lerped);
    }
  }

  void _onProgressStatus(AnimationStatus status) {
    if (_isClosed || !mounted || _isPaused) return;
    if (status == AnimationStatus.completed) {
      if (_stepIndex < _steps.length - 1) {
        _goToStep(_stepIndex + 1);
      } else {
        _finishTour();
      }
    }
  }

  Rect? _measureTargetRect(int tabIndex) {
    if (tabIndex < 0 || tabIndex >= widget.navTabKeys.length) return null;
    final ctx = widget.navTabKeys[tabIndex].currentContext;
    if (ctx == null) return null;
    final ro = ctx.findRenderObject();
    if (ro is! RenderBox || !ro.hasSize || !ro.attached) return null;

    final topLeft = ro.localToGlobal(Offset.zero);
    final size = ro.size;
    final screenSize = MediaQuery.sizeOf(context);
    // Padding aman agar lingkaran convex + halo ring atas & label bawah tidak terpotong
    final left = (topLeft.dx + 4.0).clamp(4.0, screenSize.width - 20.0);
    final right = (topLeft.dx + size.width - 4.0).clamp(left + 20.0, screenSize.width - 4.0);
    final top = (topLeft.dy - 6.0).clamp(0.0, screenSize.height - 20.0);
    final bottom = (topLeft.dy + size.height + 4.0).clamp(top + 20.0, screenSize.height);
    return Rect.fromLTRB(left, top, right, bottom);
  }

  void _enterStep(
    int nextIndex, {
    bool animateSpotlight = true,
    bool notifyTabSwitch = true,
  }) {
    if (_isClosed || !mounted) return;
    final clamped = nextIndex.clamp(0, _steps.length - 1);
    final gen = ++_stepGeneration;
    final targetTab = _steps[clamped].tabIndex;

    _progressController.stop();
    _progressController.reset();

    if (notifyTabSwitch) {
      setState(() {
        _stepIndex = clamped;
      });
      // Pindahkan Bottom Navigation Bar asli secara nyata
      widget.onSwitchTab(targetTab);
    } else {
      _stepIndex = clamped;
    }

    // Tunggu frame selesai sebelum membaca RenderBox agar koordinat spotlight presisi
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _isClosed || gen != _stepGeneration) return;
      final measured = _measureTargetRect(targetTab);
      if (measured != null) {
        if (animateSpotlight && _currentRect != null) {
          _fromRect = _currentRect;
          _toRect = measured;
          _spotlightController.forward(from: 0.0);
        } else {
          setState(() {
            _fromRect = measured;
            _toRect = measured;
            _currentRect = measured;
          });
        }
      }
      if (!_isPaused && mounted && !_isClosed && gen == _stepGeneration) {
        _progressController.forward(from: 0.0);
      }
    });
  }

  void _goToStep(int idx) {
    if (_isClosed || !mounted) return;
    _enterStep(idx, animateSpotlight: true);
  }

  void _togglePause() {
    if (_isClosed || !mounted) return;
    setState(() => _isPaused = !_isPaused);
    if (_isPaused) {
      _progressController.stop();
    } else {
      _progressController.forward();
    }
  }

  void _finishTour() {
    if (_isClosed) return;
    _isClosed = true;
    _stepGeneration++;
    _progressController.stop();
    _spotlightController.stop();
    widget.onClose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isEn = AppStrings.of(context).isEn;
    final media = MediaQuery.of(context);
    final screenSize = media.size;
    final topPad = media.padding.top;
    final step = _steps[_stepIndex];
    final accentColor = isDark
        ? widget.palette.accentDark
        : widget.palette.accentLight;

    // Fallback rect yang aman bila RenderBox belum sempat terukur di frame pertama
    final fallbackSlotW = screenSize.width / 4;
    final fallbackTop = screenSize.height - media.padding.bottom - 90.0;
    final holeRect = _currentRect ??
        Rect.fromLTWH(
          step.tabIndex * fallbackSlotW + 4.0,
          fallbackTop.clamp(0.0, screenSize.height - 90.0),
          (fallbackSlotW - 8.0).clamp(40.0, screenSize.width),
          88.0,
        );

    final scrimColor = isDark
        ? Colors.black.withValues(alpha: 0.56)
        : const Color(0xFF0F172A).withValues(alpha: 0.44);

    final title = isEn ? step.titleEn : step.titleId;
    final intro = isEn ? step.introEn : step.introId;
    final body = isEn ? step.bodyEn : step.bodyId;
    final bullets = isEn ? step.bulletsEn : step.bulletsId;
    final isLast = _stepIndex == _steps.length - 1;

    final cardBottomOffset = (screenSize.height - holeRect.top + 16.0)
        .clamp(108.0, screenSize.height * 0.45);
    final maxCardHeight = (screenSize.height - cardBottomOffset - topPad - 20.0)
        .clamp(220.0, 440.0);

    return FadeTransition(
      opacity: _fadeController,
      child: Material(
        type: MaterialType.transparency,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // 1. Lapisan blur lembut + scrim gelap/terang adaptif, dipotong tajam di area tab target
            RepaintBoundary(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (details) {
                  // Ketuk area spotlight target untuk lanjut langkah & reset timer rapi
                  if (holeRect.contains(details.globalPosition)) {
                    if (isLast) {
                      _finishTour();
                    } else {
                      _goToStep(_stepIndex + 1);
                    }
                  }
                },
                child: ClipPath(
                  clipper: _GuideSpotlightClipper(
                    holeRect: holeRect,
                    borderRadius: 24.0,
                  ),
                  child: BackdropFilter(
                    filter: ui.ImageFilter.blur(
                      sigmaX: InteractiveGuideOverlay.blurSigma,
                      sigmaY: InteractiveGuideOverlay.blurSigma,
                    ),
                    child: ColoredBox(color: scrimColor),
                  ),
                ),
              ),
            ),

            // 2. Ring/glow tipis mengikuti warna tema aktif mengelilingi lubang spotlight tajam
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _SpotlightGlowPainter(
                    holeRect: holeRect,
                    borderRadius: 24.0,
                    accentColor: accentColor,
                  ),
                ),
              ),
            ),

            // 3. Kartu Penjelasan Coach-Mark tajam di lapisan paling atas (di luar layer blur)
            Positioned(
              left: 16,
              right: 16,
              bottom: cardBottomOffset,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: maxCardHeight),
                child: Container(
                  key: ValueKey<String>('guide_card_step_${_stepIndex + 1}'),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF0F1B1D) : Colors.white,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: accentColor.withValues(alpha: isDark ? 0.45 : 0.30),
                      width: 1.4,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.22),
                        blurRadius: 24,
                        offset: const Offset(0, 12),
                      ),
                    ],
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Progress bar timer auto-advance
                      AnimatedBuilder(
                        animation: _progressController,
                        builder: (context, _) {
                          return LinearProgressIndicator(
                            value: _progressController.value.clamp(0.0, 1.0),
                            minHeight: 3.5,
                            backgroundColor: accentColor.withValues(alpha: 0.14),
                            valueColor: AlwaysStoppedAnimation<Color>(accentColor),
                          );
                        },
                      ),

                      Flexible(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Header baris: badge progres + judul + tombol Lewati (X)
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 9,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: accentColor.withValues(alpha: 0.15),
                                      borderRadius: BorderRadius.circular(99),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          step.icon,
                                          size: 13,
                                          color: accentColor,
                                        ),
                                        const SizedBox(width: 5),
                                        Text(
                                          '${_stepIndex + 1}/${_steps.length}',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w800,
                                            color: accentColor,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.titleSmall?.copyWith(
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(
                                      minWidth: 32,
                                      minHeight: 32,
                                    ),
                                    onPressed: _finishTour,
                                    tooltip: isEn ? 'Skip' : 'Lewati',
                                    icon: Icon(
                                      LucideIcons.x,
                                      size: 18,
                                      color: isDark
                                          ? AppColors.darkTextSecondary
                                          : AppColors.lightTextSecondary,
                                    ),
                                  ),
                                ],
                              ),

                              if (intro != null && intro.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: accentColor.withValues(
                                      alpha: isDark ? 0.14 : 0.08,
                                    ),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: accentColor.withValues(alpha: 0.22),
                                    ),
                                  ),
                                  child: Text(
                                    intro,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      fontWeight: FontWeight.w600,
                                      height: 1.38,
                                    ),
                                  ),
                                ),
                              ],

                              const SizedBox(height: 8),
                              Text(
                                body,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: isDark
                                      ? AppColors.darkTextSecondary
                                      : AppColors.lightTextSecondary,
                                  fontWeight: FontWeight.w600,
                                  height: 1.35,
                                ),
                              ),
                              const SizedBox(height: 8),
                              for (final bullet in bullets) ...[
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 5),
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Padding(
                                        padding: const EdgeInsets.only(top: 5),
                                        child: Container(
                                          width: 5.5,
                                          height: 5.5,
                                          decoration: BoxDecoration(
                                            color: accentColor,
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          bullet,
                                          style: theme.textTheme.bodySmall?.copyWith(
                                            height: 1.35,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),

                      // Baris tombol kontrol: Kembali/Lewati | Jeda/Lanjut | Berikutnya/Selesai
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                        decoration: BoxDecoration(
                          border: Border(
                            top: BorderSide(color: theme.colorScheme.outline),
                          ),
                        ),
                        child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            if (_stepIndex > 0)
                              _GuideActionPill(
                                label: isEn ? 'Back' : 'Kembali',
                                icon: LucideIcons.chevronLeft,
                                textColor: theme.colorScheme.onSurface,
                                bgColor: Colors.transparent,
                                onTap: () => _goToStep(_stepIndex - 1),
                              )
                            else
                              _GuideActionPill(
                                label: isEn ? 'Skip' : 'Lewati',
                                textColor: isDark
                                    ? AppColors.darkTextSecondary
                                    : AppColors.lightTextSecondary,
                                bgColor: Colors.transparent,
                                onTap: _finishTour,
                              ),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                _GuideActionPill(
                                  label: _isPaused
                                      ? (isEn ? 'Resume' : 'Lanjut')
                                      : (isEn ? 'Pause' : 'Jeda'),
                                  icon: _isPaused
                                      ? LucideIcons.play
                                      : LucideIcons.pause,
                                  textColor: theme.colorScheme.onSurface,
                                  bgColor: isDark
                                      ? Colors.white.withValues(alpha: 0.07)
                                      : Colors.black.withValues(alpha: 0.04),
                                  borderColor: theme.colorScheme.outline,
                                  onTap: _togglePause,
                                ),
                                _GuideActionPill(
                                  label: isLast
                                      ? (isEn ? 'Done' : 'Selesai')
                                      : (isEn ? 'Next' : 'Berikutnya'),
                                  trailingIcon: isLast
                                      ? LucideIcons.check
                                      : LucideIcons.chevronRight,
                                  textColor: Colors.white,
                                  bgColor: accentColor,
                                  fontWeight: FontWeight.w800,
                                  onTap: isLast
                                      ? _finishTour
                                      : () => _goToStep(_stepIndex + 1),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GuideActionPill extends StatelessWidget {
  final String label;
  final IconData? icon;
  final IconData? trailingIcon;
  final Color textColor;
  final Color bgColor;
  final Color? borderColor;
  final FontWeight fontWeight;
  final VoidCallback onTap;

  const _GuideActionPill({
    required this.label,
    this.icon,
    this.trailingIcon,
    required this.textColor,
    required this.bgColor,
    this.borderColor,
    this.fontWeight = FontWeight.w700,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: bgColor,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: borderColor != null ? Border.all(color: borderColor!) : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 13.5, color: textColor),
                const SizedBox(width: 4),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: fontWeight,
                  color: textColor,
                ),
              ),
              if (trailingIcon != null) ...[
                const SizedBox(width: 4),
                Icon(trailingIcon, size: 13.5, color: textColor),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _GuideSpotlightClipper extends CustomClipper<Path> {
  final Rect holeRect;
  final double borderRadius;

  const _GuideSpotlightClipper({
    required this.holeRect,
    required this.borderRadius,
  });

  @override
  Path getClip(Size size) {
    return Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRRect(
        RRect.fromRectAndRadius(holeRect, Radius.circular(borderRadius)),
      );
  }

  @override
  bool shouldReclip(covariant _GuideSpotlightClipper oldClipper) {
    return oldClipper.holeRect != holeRect ||
        oldClipper.borderRadius != borderRadius;
  }
}

class _SpotlightGlowPainter extends CustomPainter {
  final Rect holeRect;
  final double borderRadius;
  final Color accentColor;

  const _SpotlightGlowPainter({
    required this.holeRect,
    required this.borderRadius,
    required this.accentColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius(
      holeRect,
      Radius.circular(borderRadius),
    );

    final glowPaint = Paint()
      ..color = accentColor.withValues(alpha: 0.45)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6.0
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7.0);
    canvas.drawRRect(rrect, glowPaint);

    final ringPaint = Paint()
      ..color = accentColor.withValues(alpha: 0.92)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;
    canvas.drawRRect(rrect, ringPaint);
  }

  @override
  bool shouldRepaint(covariant _SpotlightGlowPainter oldDelegate) {
    return oldDelegate.holeRect != holeRect ||
        oldDelegate.borderRadius != borderRadius ||
        oldDelegate.accentColor != accentColor;
  }
}
