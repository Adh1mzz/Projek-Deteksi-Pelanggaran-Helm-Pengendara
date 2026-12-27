import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/constants/api_config.dart';
import '../core/theme/app_theme.dart';
import '../providers/auth_provider.dart';
import '../providers/theme_provider.dart';
import '../widgets/animated_rider_illustration.dart';
import '../widgets/helmet_icon.dart';
import 'login_screen.dart';
import 'main_navigation_screen.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  // Total durasi intro: 10 detik (masuk -> berhenti tengah -> maju keluar).
  static const Duration _entryHoldDuration = Duration(milliseconds: 7800);
  static const Duration _exitDuration = Duration(milliseconds: 2200);

  late final AnimationController _entryController;
  late final AnimationController _exitController;
  late final Animation<double> _riderEnter;
  late final Animation<double> _brandBounceX;
  late final Animation<double> _brandOpacity;
  late final Animation<double> _checkDraw;
  late final Animation<double> _manifestProgress;
  late final Animation<double> _exitSlide;
  late final Animation<double> _exitFade;

  AudioPlayer? _audioPlayer;
  Timer? _fadeTimer;
  double _currentVolume = 0.0;
  bool _audioStarted = false;

  @override
  void initState() {
    super.initState();
    _entryController = AnimationController(
      vsync: this,
      duration: _entryHoldDuration,
    );
    _exitController = AnimationController(
      vsync: this,
      duration: _exitDuration,
    );

    // 0.0 – 2.2 dtk: motor meluncur masuk dari kiri lalu berhenti di tengah.
    _riderEnter = Tween<double>(begin: -1.25, end: 0.0).animate(
      CurvedAnimation(
        parent: _entryController,
        curve: const Interval(0.0, 0.28, curve: Curves.easeOutCubic),
      ),
    );

    // 2.2 – 3.5 dtk: "MotoCheck" bounce left (memantul halus dari kiri).
    _brandBounceX = Tween<double>(begin: -72.0, end: 0.0).animate(
      CurvedAnimation(
        parent: _entryController,
        curve: const Interval(0.28, 0.45, curve: Curves.easeOutBack),
      ),
    );
    _brandOpacity = CurvedAnimation(
      parent: _entryController,
      curve: const Interval(0.28, 0.39, curve: Curves.easeOut),
    );

    // 3.5 – 4.3 dtk: centang hijau menggambar dirinya sendiri di akhir kata.
    _checkDraw = CurvedAnimation(
      parent: _entryController,
      curve: const Interval(0.44, 0.56, curve: Curves.easeOutCubic),
    );

    // 4.3 – 5.8 dtk: efek manifest pada "TRAFFIC SAFETY & ENFORCEMENT".
    _manifestProgress = CurvedAnimation(
      parent: _entryController,
      curve: const Interval(0.55, 0.74, curve: Curves.easeOutCubic),
    );

    // 7.8 – 10.0 dtk: motor melaju maju keluar ke kanan layar.
    _exitSlide = Tween<double>(begin: 0.0, end: 1.4).animate(
      CurvedAnimation(
        parent: _exitController,
        curve: Curves.easeInCubic,
      ),
    );
    _exitFade = Tween<double>(begin: 1.0, end: 0.0).animate(
      CurvedAnimation(
        parent: _exitController,
        curve: const Interval(0.25, 1.0, curve: Curves.easeIn),
      ),
    );

    WidgetsBinding.instance.addPostFrameCallback((_) => _bootstrap());
  }

  @override
  void dispose() {
    _fadeTimer?.cancel();
    _fadeTimer = null;
    try {
      _audioPlayer?.stop();
      _audioPlayer?.dispose();
    } catch (_) {}
    _entryController.dispose();
    _exitController.dispose();
    super.dispose();
  }

  Future<void> _fadeVolume({
    required double from,
    required double to,
    required Duration duration,
    VoidCallback? onComplete,
  }) async {
    _fadeTimer?.cancel();
    final player = _audioPlayer;
    if (player == null) {
      onComplete?.call();
      return;
    }
    const steps = 14;
    final stepMs = (duration.inMilliseconds / steps).round().clamp(16, 120);
    var tick = 0;
    final completer = Completer<void>();

    _fadeTimer = Timer.periodic(Duration(milliseconds: stepMs), (timer) {
      if (!mounted) {
        timer.cancel();
        if (!completer.isCompleted) completer.complete();
        return;
      }
      tick++;
      final progress = (tick / steps).clamp(0.0, 1.0);
      final vol = from + (to - from) * progress;
      _currentVolume = vol.clamp(0.0, 1.0);
      try {
        player.setVolume(_currentVolume);
      } catch (_) {}
      if (progress >= 1.0) {
        timer.cancel();
        onComplete?.call();
        if (!completer.isCompleted) completer.complete();
      }
    });

    await completer.future;
  }

  Future<void> _startSirenFadeIn() async {
    if (_audioStarted || !mounted) return;
    _audioStarted = true;
    try {
      final player = AudioPlayer();
      _audioPlayer = player;
      await player.setReleaseMode(ReleaseMode.loop);
      await player.setVolume(0.0);
      await player.play(AssetSource('audio/siren-intro.mp3'));
      _currentVolume = 0.0;
      unawaited(
        _fadeVolume(
          from: 0.0,
          to: 0.70,
          duration: const Duration(milliseconds: 700),
        ),
      );
    } catch (_) {
      // Aman di flutter test atau perangkat tanpa layanan audio.
    }
  }

  Future<void> _stopSirenWithFadeOut() async {
    final player = _audioPlayer;
    if (player == null) return;
    try {
      await _fadeVolume(
        from: _currentVolume,
        to: 0.0,
        duration: const Duration(milliseconds: 700),
      );
      await player.stop();
    } catch (_) {}
  }

  Future<void> _bootstrap() async {
    if (ApiConfig.isReleaseBaseUrlMissing) {
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => const ReleaseConfigMissingScreen(),
        ),
      );
      return;
    }

    final auth = context.read<AuthProvider>();
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (!disableAnimations) {
      // Evict + precache agar frame pertama aset bersih dan decode selesai
      // sebelum timeline visual berjalan.
      const riderAsset = AssetImage('assets/animations/motocheck_rider.webp');
      await riderAsset.evict();
      if (!mounted) return;
      await precacheImage(riderAsset, context);
      if (!mounted) return;
      unawaited(_startSirenFadeIn());
      unawaited(_entryController.forward().orCancel.catchError((_) {}));
    }

    final results = await Future.wait<dynamic>([
      auth.checkSavedSession(),
      Future<void>.delayed(
        disableAnimations ? Duration.zero : _entryHoldDuration,
      ),
    ]);
    final hasSession = results.first as bool;
    if (!mounted) return;

    if (!disableAnimations) {
      await Future.wait<void>([
        _exitController.forward().orCancel.catchError((_) {}),
        Future<void>.delayed(const Duration(milliseconds: 1400))
            .then((_) => _stopSirenWithFadeOut()),
      ]);
      if (!mounted) return;
    }

    Navigator.of(context).pushReplacement(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 450),
        pageBuilder: (_, _, _) =>
            hasSession ? const MainNavigationScreen() : const LoginScreen(),
        transitionsBuilder: (_, animation, _, child) => FadeTransition(
          opacity: CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
          ),
          child: child,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    AppPresetPalette palette;
    try {
      palette = context.watch<ThemeProvider>().palette;
    } catch (_) {
      palette = AppTheme.paletteOf(AppThemePreset.emeraldPorcelain);
    }
    final screenW = MediaQuery.sizeOf(context).width;

    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: isDark
              ? palette.heroDarkGradient
              : palette.heroLightGradient,
        ),
        child: SafeArea(
          child: Center(
            child: AnimatedBuilder(
              animation: Listenable.merge([_entryController, _exitController]),
              builder: (context, _) {
                final riderOffsetX =
                    (_riderEnter.value + _exitSlide.value) * screenW * 0.65;
                final outro = _exitFade.value.clamp(0.0, 1.0);
                final brandAlpha = (_brandOpacity.value * outro).clamp(0.0, 1.0);
                final mProg = _manifestProgress.value.clamp(0.0, 1.0);
                final manifestAlpha = (mProg * outro).clamp(0.0, 1.0);

                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Transform.translate(
                      offset: Offset(riderOffsetX, 0),
                      child: const AnimatedRiderIllustration(
                        width: 248,
                        height: 170,
                        onDarkGradient: true,
                      ),
                    ),
                    const SizedBox(height: 14),
                    // "MotoCheck" bounce left + centang hijau bergerak menggambar dirinya.
                    Opacity(
                      opacity: brandAlpha,
                      child: Transform.translate(
                        offset: Offset(_brandBounceX.value, 0),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Text(
                              'MotoCheck',
                              style: Theme.of(context)
                                  .textTheme
                                  .headlineLarge
                                  ?.copyWith(
                                    color: const Color(0xFFF8FAFC),
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.6,
                                  ),
                            ),
                            const SizedBox(width: 6),
                            CustomPaint(
                              size: const Size(26, 22),
                              painter: _AnimatedCheckPainter(
                                progress: _checkDraw.value,
                                color: const Color(0xFF10B981),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    // "TRAFFIC SAFETY & ENFORCEMENT" efek manifest (tracking rapat + fade + scale).
                    Opacity(
                      opacity: manifestAlpha,
                      child: Transform.scale(
                        scale: 0.94 + 0.06 * mProg,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              'TRAFFIC SAFETY & ENFORCEMENT',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: const Color(0xFFF8FAFC)
                                    .withValues(alpha: 0.88),
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 4.8 - 3.2 * mProg,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _AnimatedCheckPainter extends CustomPainter {
  final double progress;
  final Color color;

  const _AnimatedCheckPainter({
    required this.progress,
    required this.color,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final p = progress.clamp(0.0, 1.0);
    if (p <= 0.01) return;

    final path = Path()
      ..moveTo(size.width * 0.08, size.height * 0.54)
      ..lineTo(size.width * 0.38, size.height * 0.86)
      ..lineTo(size.width * 0.94, size.height * 0.14);

    final metric = path.computeMetrics().first;
    final drawPath = metric.extractPath(0, metric.length * p);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    canvas.drawPath(drawPath, paint);
  }

  @override
  bool shouldRepaint(covariant _AnimatedCheckPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}

class ReleaseConfigMissingScreen extends StatelessWidget {
  const ReleaseConfigMissingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    color: AppColors.violation,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: const HelmetIcon(size: 38, color: Colors.white),
                ),
                const SizedBox(height: 20),
                Text(
                  'Konfigurasi Server Belum Diatur',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Build rilis MotoCheck memerlukan API_BASE_URL server HTTPS yang valid melalui --dart-define-from-file=dart_defines.release.json dan tidak boleh mengarah ke localhost.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: isDark
                            ? AppColors.darkTextSecondary
                            : AppColors.lightTextSecondary,
                      ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
