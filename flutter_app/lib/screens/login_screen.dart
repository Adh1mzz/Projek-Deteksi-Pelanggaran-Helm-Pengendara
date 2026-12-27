import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart'
    show Clipboard, ClipboardData, SystemUiOverlayStyle;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

import '../core/theme/app_theme.dart';
import '../providers/auth_provider.dart';
import '../providers/theme_provider.dart';
import '../widgets/animated_rider_illustration.dart';
import 'main_navigation_screen.dart';
import 'register_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen>
    with SingleTickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;
  bool _isEmailSubmitting = false;
  bool _isGoogleSubmitting = false;
  late final AnimationController _entryController;
  late final Animation<double> _riderFade;
  late final Animation<Offset> _riderSlide;
  late final Animation<double> _formFade;

  @override
  void initState() {
    super.initState();
    _entryController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1350),
    );
    _riderFade = CurvedAnimation(
      parent: _entryController,
      curve: const Interval(0.22, 0.58, curve: Curves.easeOut),
    );
    _riderSlide = Tween<Offset>(
      begin: const Offset(0.32, 0),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(
        parent: _entryController,
        curve: const Interval(0.24, 1.0, curve: Curves.easeOutQuart),
      ),
    );
    _formFade = CurvedAnimation(
      parent: _entryController,
      curve: const Interval(0.08, 0.55, curve: Curves.easeOutCubic),
    );
    _entryController.forward();
  }

  @override
  void dispose() {
    _entryController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _goToDashboard() {
    Navigator.of(context).pushAndRemoveUntil(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 520),
        pageBuilder: (_, _, _) => const MainNavigationScreen(),
        transitionsBuilder: (_, animation, _, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeInOutCubic,
          );
          return FadeTransition(
            opacity: curved,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.035),
                end: Offset.zero,
              ).animate(curved),
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.985, end: 1.0).animate(curved),
                child: child,
              ),
            ),
          );
        },
      ),
      (_) => false,
    );
  }

  Future<void> _handleEmailLogin() async {
    if (_isEmailSubmitting || _isGoogleSubmitting) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();

    setState(() => _isEmailSubmitting = true);
    final auth = context.read<AuthProvider>();
    bool ok = false;
    try {
      ok = await auth.login(
        email: _emailController.text,
        password: _passwordController.text,
      );
    } finally {
      if (mounted) {
        setState(() => _isEmailSubmitting = false);
      }
    }

    if (!mounted) return;
    if (ok) {
      _goToDashboard();
    } else if (auth.errorMessage != null) {
      final msg = auth.errorMessage!;
      if (msg.toLowerCase().contains('terhubung dengan google/apple') ||
          msg.toLowerCase().contains('belum memiliki kata sandi')) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(msg),
            backgroundColor: AppColors.violation,
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 7),
            action: SnackBarAction(
              label: 'Atur Sandi',
              textColor: Colors.white,
              onPressed: () => _showForgotPasswordSheet(),
            ),
          ),
        );
      } else {
        _showSnack(msg, isError: true);
      }
    }
  }

  Future<void> _handleGoogleLogin() async {
    if (_isGoogleSubmitting || _isEmailSubmitting) return;
    FocusScope.of(context).unfocus();
    setState(() => _isGoogleSubmitting = true);
    final auth = context.read<AuthProvider>();
    bool ok = false;
    try {
      ok = await auth.loginWithGoogle();
    } finally {
      if (mounted) {
        setState(() => _isGoogleSubmitting = false);
      }
    }
    if (!mounted) return;
    if (ok) {
      _goToDashboard();
    } else if (auth.lastAuthCancelled) {
      // Pengguna menutup dialog pilih akun Google secara normal: jangan tampilkan snackbar error
      return;
    } else if (auth.lastGoogleConfigError != null) {
      // Tampilkan diagnostik konfigurasi Google Sign-In Native (TANPA melempar ke browser Chrome)
      final cfgErr = auth.lastGoogleConfigError!;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Konfigurasi Google Sign-In Diperlukan'),
          content: SelectableText(cfgErr.message),
          actions: [
            if (cfgErr.sha1.isNotEmpty)
              TextButton(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: cfgErr.sha1));
                  if (!ctx.mounted) return;
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    const SnackBar(
                      content: Text('SHA-1 APK berhasil disalin.'),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                },
                child: const Text('Salin SHA-1'),
              ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Mengerti'),
            ),
          ],
        ),
      );
    } else if (auth.errorMessage != null) {
      _showSnack(auth.errorMessage!, isError: true);
    }
  }

  Future<void> _handleAppleLogin() async {
    FocusScope.of(context).unfocus();
    final auth = context.read<AuthProvider>();
    final ok = await auth.loginWithApple();
    if (!mounted) return;
    if (ok) {
      _goToDashboard();
    } else if (auth.errorMessage != null) {
      _showSnack(auth.errorMessage!, isError: true);
    }
  }

  void _showForgotPasswordSheet() {
    final initialText = _emailController.text.trim();
    final resetEmailCtrl = TextEditingController(
      text: initialText.contains('@') ? initialText : '',
    );
    final codeCtrl = TextEditingController();
    final newPassCtrl = TextEditingController();
    final resetFormKey = GlobalKey<FormState>();
    bool submitting = false;
    int step = 1; // 1 = minta kode, 2 = masukkan kode + sandi baru
    String? infoMessage;
    String? sheetError;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return SingleChildScrollView(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 20,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
              ),
              child: Form(
                key: resetFormKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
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
                    Text(
                      step == 1
                          ? 'Reset Kata Sandi'
                          : 'Masukkan Kode & Sandi Baru',
                      style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      step == 1
                          ? 'Masukkan email akun terdaftar Anda (termasuk akun Google) untuk menerima kode 6 karakter.'
                          : 'Masukkan kode reset 6 karakter dari Kotak Masuk / Spam email Anda beserta kata sandi baru (minimal 8 karakter). Berlaku 15 menit.',
                      style: Theme.of(ctx).textTheme.bodyMedium?.copyWith(
                            color: Theme.of(ctx).brightness == Brightness.dark
                                ? AppColors.darkTextSecondary
                                : AppColors.lightTextSecondary,
                          ),
                    ),
                    if (infoMessage != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        infoMessage!,
                        style: const TextStyle(
                          color: AppColors.compliant,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    if (sheetError != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        sheetError!,
                        style: const TextStyle(
                          color: AppColors.violation,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: resetEmailCtrl,
                      readOnly: step == 2,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(
                        labelText: 'Email',
                        hintText: 'petugas@instansi.id',
                        prefixIcon: Icon(LucideIcons.mail),
                      ),
                      validator: (v) {
                        final val = (v ?? '').trim();
                        if (val.isEmpty || !val.contains('@')) {
                          return 'Masukkan alamat email yang valid';
                        }
                        return null;
                      },
                    ),
                    if (step == 2) ...[
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: codeCtrl,
                        textCapitalization: TextCapitalization.characters,
                        decoration: const InputDecoration(
                          labelText: 'Kode Reset',
                          hintText: 'Contoh: A7K9M2',
                          prefixIcon: Icon(LucideIcons.keyRound),
                        ),
                        validator: (v) {
                          if ((v ?? '').trim().length < 6) {
                            return 'Masukkan kode reset minimal 6 karakter';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: newPassCtrl,
                        obscureText: true,
                        decoration: const InputDecoration(
                          labelText: 'Kata Sandi Baru',
                          hintText: 'Minimal 8 karakter',
                          prefixIcon: Icon(LucideIcons.lock),
                        ),
                        validator: (v) {
                          if ((v ?? '').length < 8) {
                            return 'Kata sandi baru minimal 8 karakter';
                          }
                          return null;
                        },
                      ),
                    ],
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: submitting
                            ? null
                            : () async {
                                if (!(resetFormKey.currentState?.validate() ?? false)) {
                                  return;
                                }
                                setSheetState(() {
                                  submitting = true;
                                  sheetError = null;
                                });
                                try {
                                  final auth = context.read<AuthProvider>();
                                  if (step == 1) {
                                    final msg = await auth
                                        .requestPasswordReset(resetEmailCtrl.text);
                                    setSheetState(() {
                                      submitting = false;
                                      step = 2;
                                      infoMessage = msg;
                                    });
                                  } else {
                                    final msg = await auth.resetPassword(
                                      email: resetEmailCtrl.text,
                                      code: codeCtrl.text,
                                      newPassword: newPassCtrl.text,
                                    );
                                    if (ctx.mounted) Navigator.of(ctx).pop();
                                    if (mounted) _showSnack(msg);
                                  }
                                } catch (e) {
                                  setSheetState(() {
                                    submitting = false;
                                    sheetError = e.toString();
                                  });
                                }
                              },
                        child: submitting
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.2,
                                  color: Colors.white,
                                ),
                              )
                            : Text(step == 1 ? 'Kirim Kode Reset' : 'Simpan Sandi Baru'),
                      ),
                    ),
                    if (step == 1)
                      Center(
                        child: TextButton(
                          onPressed: submitting
                              ? null
                              : () => setSheetState(() {
                                    step = 2;
                                    sheetError = null;
                                  }),
                          child: const Text('Sudah punya kode reset?'),
                        ),
                      )
                    else
                      Center(
                        child: TextButton(
                          onPressed: submitting
                              ? null
                              : () => setSheetState(() {
                                    step = 1;
                                    codeCtrl.clear();
                                    infoMessage = null;
                                    sheetError = null;
                                  }),
                          child: const Text('Minta ulang kode / ganti email'),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showSnack(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? AppColors.violation : AppColors.compliant,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    AppPresetPalette palette;
    try {
      palette = context.watch<ThemeProvider>().palette;
    } catch (_) {
      palette = AppTheme.paletteOf(AppThemePreset.emeraldPorcelain);
    }
    final showAppleButton = !kIsWeb && Platform.isIOS;
    final headerHeight = (MediaQuery.sizeOf(context).height * 0.30).clamp(190.0, 260.0);
    final topPad = MediaQuery.paddingOf(context).top;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        resizeToAvoidBottomInset: true,
        body: SingleChildScrollView(
          physics: AppTheme.platformScrollPhysics,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header gradien sinkron palet tema aktif + wordmark PNG MotoCheck + ilustrasi WebP
              Container(
                height: headerHeight + topPad,
                padding: EdgeInsets.fromLTRB(20, topPad + 12, 12, 16),
                decoration: BoxDecoration(
                  gradient: isDark
                      ? palette.heroDarkGradient
                      : palette.heroLightGradient,
                  borderRadius: const BorderRadius.vertical(
                    bottom: Radius.circular(28),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      flex: 5,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FadeTransition(
                          opacity: _formFade,
                          child: Image.asset(
                            'assets/icons/MotoCheck-Text.png',
                            width: 176,
                            fit: BoxFit.contain,
                            filterQuality: FilterQuality.medium,
                            semanticLabel: 'MotoCheck Traffic Safety & Enforcement',
                            errorBuilder: (_, _, _) => const Text(
                              'MotoCheck',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 26,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 6,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: FadeTransition(
                          opacity: _riderFade,
                          child: SlideTransition(
                            position: _riderSlide,
                            child: const AnimatedRiderIllustration(
                              width: 224,
                              height: 168,
                              onDarkGradient: true,
                              idleCycles: 3,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
                child: FadeTransition(
                  opacity: _formFade,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Masuk ke Akun',
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Silakan masuk untuk mulai mencatat pemeriksaan.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: isDark
                              ? AppColors.darkTextSecondary
                              : AppColors.lightTextSecondary,
                        ),
                      ),
                      const SizedBox(height: 24),
                      Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TextFormField(
                              controller: _emailController,
                              keyboardType: TextInputType.emailAddress,
                              textInputAction: TextInputAction.next,
                              autofillHints: const [
                                AutofillHints.username,
                                AutofillHints.email,
                              ],
                              decoration: const InputDecoration(
                                labelText: 'Email atau Username',
                                hintText: 'admin atau nama@instansi.id',
                                prefixIcon: Icon(LucideIcons.user),
                              ),
                              validator: (v) {
                                final value = (v ?? '').trim();
                                if (value.isEmpty) {
                                  return 'Email atau username wajib diisi';
                                }
                                final isAdminUsername =
                                    value.toLowerCase() == 'admin';
                                final validEmail = RegExp(
                                  r'^[^@\s]+@[^@\s]+\.[^@\s]+$',
                                ).hasMatch(value);
                                if (!isAdminUsername && !validEmail) {
                                  return 'Masukkan email yang valid atau username admin';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: 16),
                            TextFormField(
                              controller: _passwordController,
                              obscureText: _obscurePassword,
                              textInputAction: TextInputAction.done,
                              autofillHints: const [AutofillHints.password],
                              onFieldSubmitted: (_) => _handleEmailLogin(),
                              decoration: InputDecoration(
                                labelText: 'Kata Sandi',
                                hintText: 'Masukkan kata sandi',
                                prefixIcon: const Icon(LucideIcons.lock),
                                suffixIcon: IconButton(
                                  onPressed: () {
                                    setState(() => _obscurePassword = !_obscurePassword);
                                  },
                                  icon: Icon(
                                    _obscurePassword
                                        ? LucideIcons.eye
                                        : LucideIcons.eyeOff,
                                  ),
                                ),
                              ),
                              validator: (v) {
                                if ((v ?? '').isEmpty) {
                                  return 'Kata sandi wajib diisi';
                                }
                                return null;
                              },
                            ),
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton(
                                onPressed: auth.isLoading ? null : _showForgotPasswordSheet,
                                child: const Text('Lupa kata sandi?'),
                              ),
                            ),
                            const SizedBox(height: 8),
                            FilledButton(
                              onPressed: (auth.isLoading || _isEmailSubmitting || _isGoogleSubmitting)
                                  ? null
                                  : _handleEmailLogin,
                              child: AnimatedSwitcher(
                                duration: const Duration(milliseconds: 200),
                                child: (_isEmailSubmitting || (auth.isLoading && !_isGoogleSubmitting))
                                    ? const SizedBox(
                                        key: ValueKey('loading'),
                                        width: 22,
                                        height: 22,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.4,
                                          color: Colors.white,
                                        ),
                                      )
                                    : const Text(
                                        'Masuk',
                                        key: ValueKey('label'),
                                      ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 22),
                      Row(
                        children: [
                          const Expanded(child: Divider()),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            child: Text(
                              'atau',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: isDark
                                    ? AppColors.darkTextSecondary
                                    : AppColors.lightTextSecondary,
                              ),
                            ),
                          ),
                          const Expanded(child: Divider()),
                        ],
                      ),
                      const SizedBox(height: 20),
                      SizedBox(
                        height: 52,
                        child: OutlinedButton(
                          onPressed: (auth.isLoading || _isEmailSubmitting || _isGoogleSubmitting)
                              ? null
                              : _handleGoogleLogin,
                          style: OutlinedButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: const Color(0xFF0F172A),
                            side: const BorderSide(color: Color(0xFFCBD5E1), width: 1.2),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 180),
                            child: _isGoogleSubmitting
                                ? const Row(
                                    key: ValueKey('google_loading'),
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.2,
                                          color: Color(0xFF0F172A),
                                        ),
                                      ),
                                      SizedBox(width: 12),
                                      Text(
                                        'Menghubungkan Google...',
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w600,
                                          color: Color(0xFF0F172A),
                                        ),
                                      ),
                                    ],
                                  )
                                : const Row(
                                    key: ValueKey('google_idle'),
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      _GoogleLogoMark(),
                                      SizedBox(width: 12),
                                      Text(
                                        'Masuk dengan Google',
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w600,
                                          color: Color(0xFF0F172A),
                                        ),
                                      ),
                                    ],
                                  ),
                          ),
                        ),
                      ),
                      if (showAppleButton) ...[
                        const SizedBox(height: 12),
                        SizedBox(
                          height: 52,
                          child: FilledButton.icon(
                            onPressed: auth.isLoading ? null : _handleAppleLogin,
                            style: FilledButton.styleFrom(
                              backgroundColor:
                                  isDark ? Colors.white : const Color(0xFF0F172A),
                              foregroundColor:
                                  isDark ? const Color(0xFF0F172A) : Colors.white,
                            ),
                            icon: const Icon(Icons.apple, size: 22),
                            label: const Text('Masuk dengan Apple'),
                          ),
                        ),
                      ],
                      const SizedBox(height: 24),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            'Belum punya akun? ',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: isDark
                                  ? AppColors.darkTextSecondary
                                  : AppColors.lightTextSecondary,
                            ),
                          ),
                          GestureDetector(
                            onTap: auth.isLoading
                                ? null
                                : () {
                                    Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => const RegisterScreen(),
                                      ),
                                    );
                                  },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
                              child: Text(
                                'Daftar',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: theme.colorScheme.primary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GoogleLogoMark extends StatelessWidget {
  const _GoogleLogoMark();

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: const Size(20, 20),
      painter: _GoogleLogoPainter(),
    );
  }
}

class _GoogleLogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;
    final stroke = size.width * 0.2;
    final rect = Rect.fromCircle(center: center, radius: radius - stroke / 2);

    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.butt;

    paint.color = const Color(0xFFEA4335);
    canvas.drawArc(rect, -2.55, 1.85, false, paint);

    paint.color = const Color(0xFFFBBC05);
    canvas.drawArc(rect, 2.55, 1.18, false, paint);

    paint.color = const Color(0xFF34A853);
    canvas.drawArc(rect, 0.72, 1.83, false, paint);

    paint.color = const Color(0xFF4285F4);
    canvas.drawArc(rect, -0.15, 0.88, false, paint);

    final barPaint = Paint()
      ..color = const Color(0xFF4285F4)
      ..strokeWidth = stroke
      ..style = PaintingStyle.stroke;
    canvas.drawLine(
      Offset(center.dx, center.dy),
      Offset(size.width - stroke * 0.35, center.dy),
      barPaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
