import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme/app_theme.dart';
import '../providers/theme_provider.dart';

/// Pembungkus root dengan RepaintBoundary untuk animasi transisi tema 60fps (750ms).
///
/// Perbaikan akar masalah:
/// - Menggunakan `WidgetsBindingObserver` agar state transisi tidak pernah terkunci setelah
///   keluar-masuk Recent Apps / background.
/// - Tidak lagi memblokir `toImage()` saat `debugNeedsPaint == true` (yang selalu terjadi saat
///   animasi Switch/ripple sedang berjalan), sehingga animasi sapuan bekerja konsisten pada
///   perubahan tema ke-1, ke-2, ke-N, maupun setelah resume dari Recent Apps.
/// - Menyediakan fallback tirai gradien halus bila GPU surface baru bangun sehingga sapuan
///   tema selalu tampil mulus 100%.
class ThemeTransitionScope extends StatefulWidget {
  final ThemeProvider themeProvider;
  final Widget child;

  const ThemeTransitionScope({
    super.key,
    required this.themeProvider,
    required this.child,
  });

  @override
  State<ThemeTransitionScope> createState() => _ThemeTransitionScopeState();
}

class _ThemeTransitionScopeState extends State<ThemeTransitionScope>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final GlobalKey _boundaryKey = GlobalKey();
  late final AnimationController _controller;

  ui.Image? _snapshot;
  Color _fallbackCurtainColor = const Color(0xFFF4F7F6);
  bool _useFallbackCurtain = false;
  bool _toDark = true;
  ThemeTransitionStyle _activeStyle = ThemeTransitionStyle.diagonalSlash;
  bool _isTransitioning = false;
  int _transitionEpoch = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 750),
    );

    widget.themeProvider.attachTransitionRunner(_runTransition);
  }

  @override
  void didUpdateWidget(covariant ThemeTransitionScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.themeProvider != widget.themeProvider) {
      oldWidget.themeProvider.attachTransitionRunner(null);
      widget.themeProvider.attachTransitionRunner(_runTransition);
    } else {
      widget.themeProvider.attachTransitionRunner(_runTransition);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Pastikan state transisi & controller selalu bersih saat keluar-masuk Recent Apps
    if (state == AppLifecycleState.resumed ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      if (_isTransitioning || _controller.isAnimating || _controller.value != 0.0) {
        _transitionEpoch++;
        _controller.stop();
        _controller.reset();
        _disposeSnapshot();
        if (mounted) {
          setState(() {
            _isTransitioning = false;
            _useFallbackCurtain = false;
          });
        } else {
          _isTransitioning = false;
          _useFallbackCurtain = false;
        }
      }
      if (state == AppLifecycleState.resumed && mounted) {
        widget.themeProvider.attachTransitionRunner(_runTransition);
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.themeProvider.attachTransitionRunner(null);
    _controller.dispose();
    _disposeSnapshot();
    super.dispose();
  }

  void _disposeSnapshot() {
    _snapshot?.dispose();
    _snapshot = null;
  }

  Future<ui.Image?> _captureSnapshotSafely() async {
    final viewDpr = View.maybeOf(context)?.devicePixelRatio ??
        MediaQuery.maybeDevicePixelRatioOf(context) ??
        1.0;
    final dpr = viewDpr.clamp(1.0, 1.75);
    for (var attempt = 0; attempt < 2; attempt++) {
      if (!mounted) return null;
      final renderObj = _boundaryKey.currentContext?.findRenderObject();
      if (renderObj is RenderRepaintBoundary && renderObj.hasSize) {
        // Jika sedang kotor di debug/transisi widget, tunggu frame aktif selesai digambar dulu
        if (renderObj.debugNeedsPaint) {
          await WidgetsBinding.instance.endOfFrame;
          if (!mounted) return null;
        }
        try {
          return await renderObj.toImage(pixelRatio: dpr);
        } catch (_) {
          await WidgetsBinding.instance.endOfFrame;
        }
      } else {
        await WidgetsBinding.instance.endOfFrame;
      }
    }
    return null;
  }

  Future<void> _runTransition({
    required bool toDark,
    required ThemeTransitionStyle style,
    required VoidCallback applyTheme,
  }) async {
    if (!mounted) {
      applyTheme();
      return;
    }

    final disableAnimations =
        WidgetsBinding.instance.platformDispatcher.accessibilityFeatures
                .disableAnimations ||
            (MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    if (disableAnimations) {
      applyTheme();
      return;
    }

    // Jika transisi sebelumnya masih berjalan, hentikan bersih dan reset sebelum menangkap snapshot baru
    final myEpoch = ++_transitionEpoch;
    if (_isTransitioning || _controller.isAnimating || _controller.value != 0.0) {
      _controller.stop();
      _controller.reset();
      _disposeSnapshot();
      if (_isTransitioning && mounted) {
        setState(() {
          _isTransitioning = false;
          _useFallbackCurtain = false;
        });
        await WidgetsBinding.instance.endOfFrame;
      } else {
        _isTransitioning = false;
        _useFallbackCurtain = false;
      }
      if (!mounted || myEpoch != _transitionEpoch) {
        if (mounted && myEpoch == _transitionEpoch) applyTheme();
        return;
      }
    }

    final prevPalette = widget.themeProvider.palette;
    final prevIsDark = widget.themeProvider.isDarkMode;
    final prevBg = prevIsDark ? prevPalette.bgDark : prevPalette.bgLight;

    final captured = await _captureSnapshotSafely();
    if (!mounted || myEpoch != _transitionEpoch) {
      captured?.dispose();
      if (mounted && myEpoch == _transitionEpoch) applyTheme();
      return;
    }

    // Pastikan controller selalu mulai dari 0.0 (dismissed) SEBELUM memasang snapshot,
    // sehingga tidak ada listener status `dismissed` yang membatalkan animasi pada klik ke-2 dst.
    _controller.reset();
    _disposeSnapshot();
    _snapshot = captured;
    _fallbackCurtainColor = prevBg;
    _useFallbackCurtain = captured == null;
    _toDark = toDark;
    _activeStyle = style;
    _isTransitioning = true;

    // Terapkan tema baru di lapisan bawah sementara snapshot tema lama menutupi di atasnya.
    applyTheme();
    if (!mounted) return;

    setState(() {});
    try {
      await _controller.forward(from: 0.0).orCancel;
    } catch (_) {
      // Dibatalkan secara aman oleh transisi baru atau perubahan lifecycle
    } finally {
      if (myEpoch == _transitionEpoch) {
        _disposeSnapshot();
        _controller.reset();
        if (mounted) {
          setState(() {
            _isTransitioning = false;
            _useFallbackCurtain = false;
          });
        } else {
          _isTransitioning = false;
          _useFallbackCurtain = false;
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      textDirection: TextDirection.ltr,
      children: [
        RepaintBoundary(
          key: _boundaryKey,
          child: widget.child,
        ),
        if (_isTransitioning && (_snapshot != null || _useFallbackCurtain))
          IgnorePointer(
            key: ValueKey<String>('theme_transition_overlay_${_activeStyle.name}'),
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, _) {
                final raw = _controller.value.clamp(0.0, 1.0);
                final Widget overlayLayer = _snapshot != null
                    ? RawImage(
                        image: _snapshot,
                        fit: BoxFit.cover,
                      )
                    : ColoredBox(color: _fallbackCurtainColor);

                switch (_activeStyle) {
                  case ThemeTransitionStyle.diagonalSlash:
                    final t = Curves.easeInOutCubic.transform(raw);
                    return Stack(
                      fit: StackFit.expand,
                      textDirection: TextDirection.ltr,
                      children: [
                        ClipPath(
                          clipper: _DiagonalSlashClipper(
                            progress: t,
                            toDark: _toDark,
                          ),
                          child: overlayLayer,
                        ),
                        CustomPaint(
                          painter: _DiagonalLightEdgePainter(
                            progress: t,
                            toDark: _toDark,
                            accent: widget.themeProvider.isDarkMode
                                ? widget.themeProvider.palette.accentDark
                                : widget.themeProvider.palette.accentLight,
                          ),
                        ),
                      ],
                    );

                  case ThemeTransitionStyle.radialWave:
                    final t = Curves.easeOutQuart.transform(raw);
                    return ClipPath(
                      clipper: _RadialWaveClipper(
                        progress: t,
                        toDark: _toDark,
                      ),
                      child: overlayLayer,
                    );

                  case ThemeTransitionStyle.silkAurora:
                    final t = Curves.easeInOutCubic.transform(raw);
                    final sweepBegin =
                        _toDark ? Alignment.topRight : Alignment.bottomLeft;
                    final sweepEnd =
                        _toDark ? Alignment.bottomLeft : Alignment.topRight;
                    final edge = (t * 1.35) - 0.175;
                    final stopA = (edge - 0.16).clamp(0.0, 1.0);
                    final stopB = (edge + 0.16).clamp(0.0, 1.0);
                    return ShaderMask(
                      blendMode: BlendMode.dstIn,
                      shaderCallback: (bounds) => LinearGradient(
                        begin: sweepBegin,
                        end: sweepEnd,
                        colors: const [
                          Colors.transparent,
                          Colors.white,
                        ],
                        stops: [stopA, stopB],
                      ).createShader(bounds),
                      child: overlayLayer,
                    );
                }
              },
            ),
          ),
      ],
    );
  }
}

/// Memotong snapshot lama dengan garis diagonal.
class _DiagonalSlashClipper extends CustomClipper<Path> {
  final double progress;
  final double _p;
  final bool toDark;

  _DiagonalSlashClipper({required this.progress, required this.toDark})
      : _p = progress.clamp(0.0, 1.0);

  @override
  Path getClip(Size size) {
    final w = size.width;
    final h = size.height;
    final path = Path();
    if (_p >= 1.0) return path;

    if (toDark) {
      final span = 2.0 * _p;
      final xTop = w * (1.0 - span);
      final yRight = h * span;
      path
        ..moveTo(0, 0)
        ..lineTo(xTop.clamp(0.0, w), 0)
        ..lineTo(w, yRight.clamp(0.0, h))
        ..lineTo(w, h)
        ..lineTo(0, h)
        ..close();

      if (span > 1.0) {
        final yLeft = h * (span - 1.0);
        final xBottom = w * (2.0 - span);
        return Path()
          ..moveTo(0, yLeft.clamp(0.0, h))
          ..lineTo(xBottom.clamp(0.0, w), h)
          ..lineTo(0, h)
          ..close();
      }
      return path;
    } else {
      final span = 2.0 * _p;
      if (span <= 1.0) {
        final yLeft = h * (1.0 - span);
        final xBottom = w * span;
        return Path()
          ..moveTo(0, 0)
          ..lineTo(w, 0)
          ..lineTo(w, h)
          ..lineTo(xBottom.clamp(0.0, w), h)
          ..lineTo(0, yLeft.clamp(0.0, h))
          ..close();
      } else {
        final xTop = w * (span - 1.0);
        final yRight = h * (2.0 - span);
        return Path()
          ..moveTo(xTop.clamp(0.0, w), 0)
          ..lineTo(w, 0)
          ..lineTo(w, yRight.clamp(0.0, h))
          ..close();
      }
    }
  }

  @override
  bool shouldReclip(covariant _DiagonalSlashClipper oldClipper) {
    return oldClipper.progress != progress || oldClipper.toDark != toDark;
  }
}

class _DiagonalLightEdgePainter extends CustomPainter {
  final double progress;
  final bool toDark;
  final Color accent;

  _DiagonalLightEdgePainter({
    required this.progress,
    required this.toDark,
    required this.accent,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0.01 || progress >= 0.99) return;
    final w = size.width;
    final h = size.height;
    final span = 2.0 * progress;

    late Offset p1;
    late Offset p2;

    if (toDark) {
      if (span <= 1.0) {
        p1 = Offset(w * (1.0 - span), 0);
        p2 = Offset(w, h * span);
      } else {
        p1 = Offset(0, h * (span - 1.0));
        p2 = Offset(w * (2.0 - span), h);
      }
    } else {
      if (span <= 1.0) {
        p1 = Offset(0, h * (1.0 - span));
        p2 = Offset(w * span, h);
      } else {
        p1 = Offset(w * (span - 1.0), 0);
        p2 = Offset(w, h * (2.0 - span));
      }
    }

    final glowPaint = Paint()
      ..color = accent.withValues(alpha: 0.42 * (1.0 - (progress - 0.5).abs()))
      ..strokeWidth = 10
      ..strokeCap = StrokeCap.round
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8);
    canvas.drawLine(p1, p2, glowPaint);

    final corePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.72)
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(p1, p2, corePaint);
  }

  @override
  bool shouldRepaint(covariant _DiagonalLightEdgePainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.toDark != toDark ||
        oldDelegate.accent != accent;
  }
}

class _RadialWaveClipper extends CustomClipper<Path> {
  final double progress;
  final bool toDark;

  _RadialWaveClipper({required this.progress, required this.toDark});

  @override
  Path getClip(Size size) {
    final fullRect = Offset.zero & size;
    final origin = toDark ? Offset(size.width, 0) : Offset(0, size.height);
    final maxRadius =
        math.sqrt(size.width * size.width + size.height * size.height) * 1.08;
    final currentRadius = maxRadius * progress.clamp(0.0, 1.0);

    return Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(fullRect)
      ..addOval(Rect.fromCircle(center: origin, radius: currentRadius));
  }

  @override
  bool shouldReclip(covariant _RadialWaveClipper oldClipper) {
    return oldClipper.progress != progress || oldClipper.toDark != toDark;
  }
}
