import 'package:curved_labeled_navigation_bar/curved_navigation_bar.dart';
import 'package:curved_labeled_navigation_bar/curved_navigation_bar_item.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

import '../core/theme/app_theme.dart';
import '../providers/auth_provider.dart';
import '../providers/detection_provider.dart';
import '../services/update_checker_service.dart';
import 'detect_screen.dart';
import 'history_screen.dart';
import 'home_screen.dart';
import 'profile_screen.dart';

class MainNavigationScreen extends StatefulWidget {
  final bool enableUpdateCheck;

  const MainNavigationScreen({
    super.key,
    this.enableUpdateCheck = true,
  });

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> {
  int _currentIndex = 0;
  int _previousIndex = 0;
  ImageSource? _pendingQuickSource;
  int _quickTriggerNonce = 0;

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
    });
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

  void _selectTab(int idx) {
    if (idx == _currentIndex) return;
    HapticFeedback.selectionClick();
    setState(() {
      _previousIndex = _currentIndex;
      _currentIndex = idx;
    });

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

  Widget _buildActiveScreen() {
    switch (_currentIndex) {
      case 0:
        return KeyedSubtree(
          key: const ValueKey<int>(0),
          child: HomeScreen(
            onQuickCapture: () => _openDetectWithSource(ImageSource.camera),
            onQuickGallery: () => _openDetectWithSource(ImageSource.gallery),
            onViewAllHistory: _openHistoryTab,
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
        return const KeyedSubtree(
          key: ValueKey<int>(3),
          child: ProfileScreen(),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final movingForward = _currentIndex >= _previousIndex;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final barColor = isDark ? AppColors.darkSurfaceElevated : AppColors.lightSurface;
    final buttonBg = isDark ? AppColors.primaryBlue : AppColors.navy;
    final inactiveColor =
        isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;
    final activeLabelColor = isDark ? AppColors.primaryBlueDark : AppColors.navy;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    TextStyle labelStyle(bool selected) => TextStyle(
          fontSize: 11,
          fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
          color: selected ? activeLabelColor : inactiveColor,
        );

    return Scaffold(
      extendBody: true,
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 300),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, animation) {
          final isIncoming = child.key == ValueKey<int>(_currentIndex);
          final beginOffset = isIncoming
              ? Offset(movingForward ? 0.05 : -0.05, 0)
              : Offset(movingForward ? -0.03 : 0.03, 0);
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
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CurvedNavigationBar(
            index: _currentIndex,
            height: 62,
            color: barColor,
            buttonBackgroundColor: buttonBg,
            backgroundColor: Colors.transparent,
            animationCurve: Curves.easeInOutCubic,
            animationDuration: const Duration(milliseconds: 350),
            onTap: _selectTab,
            items: [
              CurvedNavigationBarItem(
                child: Icon(
                  LucideIcons.house,
                  size: 22,
                  color: _currentIndex == 0 ? Colors.white : inactiveColor,
                ),
                label: 'Beranda',
                labelStyle: labelStyle(_currentIndex == 0),
              ),
              CurvedNavigationBarItem(
                child: Icon(
                  LucideIcons.scanLine,
                  size: 22,
                  color: _currentIndex == 1 ? Colors.white : inactiveColor,
                ),
                label: 'Deteksi',
                labelStyle: labelStyle(_currentIndex == 1),
              ),
              CurvedNavigationBarItem(
                child: Icon(
                  LucideIcons.receiptText,
                  size: 22,
                  color: _currentIndex == 2 ? Colors.white : inactiveColor,
                ),
                label: 'Riwayat',
                labelStyle: labelStyle(_currentIndex == 2),
              ),
              CurvedNavigationBarItem(
                child: Icon(
                  LucideIcons.userRound,
                  size: 22,
                  color: _currentIndex == 3 ? Colors.white : inactiveColor,
                ),
                label: 'Profil',
                labelStyle: labelStyle(_currentIndex == 3),
              ),
            ],
          ),
          if (bottomInset > 0)
            Container(height: bottomInset, color: barColor),
        ],
      ),
    );
  }
}
