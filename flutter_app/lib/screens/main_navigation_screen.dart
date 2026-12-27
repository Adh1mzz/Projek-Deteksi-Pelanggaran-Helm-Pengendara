import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

import '../core/theme/app_theme.dart';
import '../providers/auth_provider.dart';
import '../providers/detection_provider.dart';
import '../providers/locale_provider.dart';
import '../providers/theme_provider.dart';
import '../services/storage_service.dart';
import '../services/update_checker_service.dart';
import '../widgets/curved_sliding_notch_nav.dart';
import '../widgets/interactive_guide_overlay.dart';
import 'detect_screen.dart';
import 'history_screen.dart';
import 'home_screen.dart';
import 'profile_screen.dart';

class MainNavigationScreen extends StatefulWidget {
  final bool enableUpdateCheck;
  final bool enableAutoGuide;
  final StorageService? storageService;

  const MainNavigationScreen({
    super.key,
    this.enableUpdateCheck = true,
    this.enableAutoGuide = true,
    this.storageService,
  });

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> {
  late final StorageService _storage =
      widget.storageService ?? StorageService();
  int _currentIndex = 0;
  int _previousIndex = 0;
  ImageSource? _pendingQuickSource;
  int _quickTriggerNonce = 0;
  bool _isGuideActive = false;
  bool _isAutoGuideChecking = false;
  bool _autoGuideEvaluated = false;
  bool _guideStartedManually = false;
  int _guideSessionId = 0;
  final List<GlobalKey> _navTabKeys = List<GlobalKey>.generate(
    4,
    (_) => GlobalKey(),
    growable: false,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadInitialData();
      if (widget.enableUpdateCheck &&
          !const bool.fromEnvironment('FLUTTER_TEST') &&
          mounted) {
        UpdateCheckerService.checkAndPrompt(context);
      }
      if (widget.enableAutoGuide && mounted) {
        _maybeShowFirstInstallGuide();
      }
    });
  }

  /// Menampilkan panduan otomatis tepat 1x pada fresh install atau setelah Hapus Data.
  Future<void> _maybeShowFirstInstallGuide() async {
    if (!widget.enableAutoGuide ||
        _isAutoGuideChecking ||
        _autoGuideEvaluated ||
        _isGuideActive ||
        !mounted) {
      return;
    }
    _isAutoGuideChecking = true;
    try {
      final hasSeen = await _storage.hasSeenInteractiveGuide();
      if (!mounted || _isGuideActive) return;
      if (hasSeen) {
        _autoGuideEvaluated = true;
        return;
      }

      // Pastikan target BottomNavigationBar sudah ter-mount & RenderBox memiliki ukuran
      final firstTab = InteractiveGuideOverlay.stepTabOrder.first;
      bool targetReady = false;
      for (var attempt = 0; attempt < 4; attempt++) {
        if (!mounted || _isGuideActive) return;
        final ro = _navTabKeys[firstTab].currentContext?.findRenderObject();
        if (ro is RenderBox && ro.attached && ro.hasSize) {
          targetReady = true;
          break;
        }
        await WidgetsBinding.instance.endOfFrame;
      }
      if (!targetReady || !mounted || _isGuideActive) {
        // Jangan hanguskan flag bila layout belum siap
        return;
      }

      _autoGuideEvaluated = true;
      _guideStartedManually = false;
      setState(() {
        _guideSessionId++;
        _isGuideActive = true;
        if (_currentIndex != firstTab) {
          _previousIndex = _currentIndex;
          _currentIndex = firstTab;
        }
      });

      // Simpan flag secara atomik segera setelah overlay berhasil ditampilkan
      await _storage.markInteractiveGuideSeen();
    } catch (_) {
      // Jangan pernah memblokir pengguna bila storage lokal error
    } finally {
      _isAutoGuideChecking = false;
    }
  }

  Future<void> _loadInitialData() async {
    final token = context.read<AuthProvider>().accessToken;
    if (token == null || token.isEmpty) return;
    final detProvider = context.read<DetectionProvider>();
    await Future.wait([
      detProvider.loadSummary(token),
      detProvider.loadHistory(token),
    ]);
  }

  void _selectTab(int idx, {bool skipRefresh = false}) {
    if (idx == _currentIndex) return;
    HapticFeedback.selectionClick();
    setState(() {
      _previousIndex = _currentIndex;
      _currentIndex = idx;
    });

    if (skipRefresh) return;
    final token = context.read<AuthProvider>().accessToken;
    if (token == null || token.isEmpty) return;
    if (idx == 0) {
      context.read<DetectionProvider>().loadSummary(token);
    } else if (idx == 2) {
      context.read<DetectionProvider>().loadHistory(token);
    } else if (idx == 3) {
      context.read<AuthProvider>().refreshProfile();
    }
  }

  void _startInteractiveGuide() {
    if (!mounted || _isGuideActive) return;
    _guideStartedManually = true;
    setState(() {
      _guideSessionId++;
      _isGuideActive = true;
      final firstTab = InteractiveGuideOverlay.stepTabOrder.first;
      if (_currentIndex != firstTab) {
        _previousIndex = _currentIndex;
        _currentIndex = firstTab;
      }
    });
  }

  void _closeInteractiveGuide() {
    if (!mounted) return;
    final targetTab = _guideStartedManually ? 3 : 0;
    setState(() {
      _isGuideActive = false;
      if (_currentIndex != targetTab) {
        _previousIndex = _currentIndex;
        _currentIndex = targetTab;
      }
    });
  }

  void _openDetectWithSource(ImageSource source) {
    HapticFeedback.selectionClick();
    setState(() {
      _previousIndex = _currentIndex;
      _currentIndex = 1;
      _pendingQuickSource = source;
      _quickTriggerNonce++;
    });
  }

  void _openHistoryTab() => _selectTab(2);

  void _openProfileTab() => _selectTab(3);

  Widget _buildActiveScreen() {
    switch (_currentIndex) {
      case 0:
        return KeyedSubtree(
          key: const ValueKey<int>(0),
          child: HomeScreen(
            onQuickCapture: () => _openDetectWithSource(ImageSource.camera),
            onQuickGallery: () => _openDetectWithSource(ImageSource.gallery),
            onViewAllHistory: _openHistoryTab,
            onOpenProfile: _openProfileTab,
          ),
        );
      case 1:
        return KeyedSubtree(
          key: const ValueKey<int>(1),
          child: DetectScreen(
            pendingSource: _pendingQuickSource,
            triggerNonce: _quickTriggerNonce,
            onSourceHandled: () {
              _pendingQuickSource = null;
            },
          ),
        );
      case 2:
        return const KeyedSubtree(
          key: ValueKey<int>(2),
          child: HistoryScreen(),
        );
      case 3:
      default:
        return KeyedSubtree(
          key: const ValueKey<int>(3),
          child: ProfileScreen(
            onStartGuide: _startInteractiveGuide,
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final movingForward = _currentIndex >= _previousIndex;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final strings = AppStrings.of(context);

    AppPresetPalette palette;
    try {
      palette = context.watch<ThemeProvider>().palette;
    } catch (_) {
      palette = AppTheme.paletteOf(AppThemePreset.emeraldPorcelain);
    }

    final barColor = isDark
        ? palette.surfaceDark.withValues(alpha: 0.97)
        : Colors.white.withValues(alpha: 0.96);
    final inactiveColor =
        isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;
    final borderColor = theme.colorScheme.outline;

    return PopScope(
      canPop: !_isGuideActive,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _isGuideActive) {
          _closeInteractiveGuide();
        }
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          Scaffold(
            extendBody: true,
            body: AnimatedSwitcher(
              duration: const Duration(milliseconds: 280),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, animation) {
                final isIncoming = child.key == ValueKey<int>(_currentIndex);
                final beginOffset = isIncoming
                    ? Offset(movingForward ? 0.045 : -0.045, 0)
                    : Offset(movingForward ? -0.025 : 0.025, 0);
                return FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: beginOffset,
                      end: Offset.zero,
                    ).animate(animation),
                    child: child,
                  ),
                );
              },
              child: _buildActiveScreen(),
            ),
            bottomNavigationBar: CurvedSlidingNotchNavBar(
              currentIndex: _currentIndex,
              onTap: _selectTab,
              palette: palette,
              barColor: barColor,
              inactiveColor: inactiveColor,
              borderColor: borderColor,
              itemKeys: _navTabKeys,
              items: [
                CurvedNavTabItem(
                  icon: LucideIcons.house,
                  label: strings.tabHome,
                ),
                CurvedNavTabItem(
                  icon: LucideIcons.scanLine,
                  label: strings.tabDetect,
                ),
                CurvedNavTabItem(
                  icon: LucideIcons.receiptText,
                  label: strings.tabHistory,
                ),
                CurvedNavTabItem(
                  icon: LucideIcons.userRound,
                  label: strings.tabProfile,
                ),
              ],
            ),
          ),
          if (_isGuideActive)
            InteractiveGuideOverlay(
              key: ValueKey<int>(_guideSessionId),
              navTabKeys: _navTabKeys,
              palette: palette,
              onSwitchTab: (tabIdx) => _selectTab(tabIdx, skipRefresh: true),
              onClose: _closeInteractiveGuide,
            ),
        ],
      ),
    );
  }
}
