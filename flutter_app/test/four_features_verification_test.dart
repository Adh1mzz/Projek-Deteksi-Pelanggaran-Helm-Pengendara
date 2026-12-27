import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:helmet_plate_detector/core/theme/app_theme.dart';
import 'package:helmet_plate_detector/models/detection_model.dart';
import 'package:helmet_plate_detector/models/user_model.dart';
import 'package:helmet_plate_detector/providers/auth_provider.dart';
import 'package:helmet_plate_detector/providers/detection_provider.dart';
import 'package:helmet_plate_detector/providers/locale_provider.dart';
import 'package:helmet_plate_detector/providers/theme_provider.dart';
import 'package:helmet_plate_detector/screens/history_screen.dart';
import 'package:helmet_plate_detector/screens/login_screen.dart';
import 'package:helmet_plate_detector/screens/main_navigation_screen.dart';
import 'package:helmet_plate_detector/services/auth_service.dart';
import 'package:helmet_plate_detector/services/detection_image_service.dart';
import 'package:helmet_plate_detector/services/storage_service.dart';
import 'package:helmet_plate_detector/widgets/interactive_guide_overlay.dart';
import 'package:helmet_plate_detector/widgets/theme_transition_overlay.dart';
import 'package:provider/provider.dart';

class _MemStorage extends StorageService {
  ThemeMode mode = ThemeMode.light;
  String? preset;
  String? transition;
  String locale = 'id';

  @override
  Future<void> saveThemeMode(ThemeMode m) async => mode = m;

  @override
  Future<ThemeMode> getThemeMode() async => mode;

  @override
  Future<void> saveThemePreset(String p) async => preset = p;

  @override
  Future<String?> getThemePreset() async => preset;

  @override
  Future<void> saveThemeTransitionStyle(String s) async => transition = s;

  @override
  Future<String?> getThemeTransitionStyle() async => transition;

  @override
  Future<void> saveLocaleCode(String c) async => locale = c;

  @override
  Future<String> getLocaleCode() async => locale;
}

class _GoogleErrorAuthProvider extends AuthProvider {
  @override
  GoogleConfigMismatchException? get lastGoogleConfigError =>
      const GoogleConfigMismatchException(
        packageName: 'id.motocheck.mobile',
        sha1: '30:6D:AC:78:B9:17:A5:2A:9C:BB:FD:6D:78:03:D6:70:61:26:B4:26',
        webClientId: '818965264025-test.apps.googleusercontent.com',
        message:
            'Login Google native gagal diverifikasi (ApiException: 10 / DEVELOPER_ERROR).\n\n'
            'Package Name: id.motocheck.mobile\n'
            'SHA-1 APK: 30:6D:AC:78:B9:17:A5:2A:9C:BB:FD:6D:78:03:D6:70:61:26:B4:26',
      );

  @override
  Future<bool> loginWithGoogle() async {
    notifyListeners();
    return false;
  }
}

class _StubAuth extends AuthProvider {
  final UserModel _user = UserModel.fromJson({
    'id': 'u-guide',
    'name': 'Administrator',
    'email': 'admin@motocheck.id',
    'role': 'Administrator',
    'location': 'Pusat Kontrol MotoCheck',
    'auth_provider': 'email',
    'has_password': true,
    'telegram_linked': false,
  });

  @override
  String? get accessToken => 'stub-token';

  @override
  UserModel? get user => _user;

  @override
  Future<void> refreshProfile() async {}
}

class _StubDetection extends DetectionProvider {
  final List<DetectionRecord> _records;

  _StubDetection(this._records);

  @override
  List<DetectionRecord> get history => _records;

  @override
  DashboardSummary get summary => DashboardSummary(
        totalInspections: _records.length,
        compliantCount: _records.where((r) => r.isCompliant).length,
        violationCount: _records.where((r) => r.isViolation).length,
        recentItems: _records,
      );

  @override
  Future<void> loadSummary(String token) async {}

  @override
  Future<void> loadHistory(String token, {String? status, String? search}) async {}
}

void main() {
  group('1. Native Google Sign-In (Tanpa Redirect Browser)', () {
    testWidgets(
      'ApiException 10 menampilkan dialog diagnostik native tanpa fallback browser',
      (WidgetTester tester) async {
        final auth = _GoogleErrorAuthProvider();
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: auth),
              ChangeNotifierProvider<ThemeProvider>(
                create: (_) => ThemeProvider(storageService: _MemStorage()),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: const LoginScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final googleBtn = find.text('Masuk dengan Google');
        await tester.ensureVisible(googleBtn);
        await tester.tap(googleBtn);
        await tester.pumpAndSettle();

        expect(find.text('Konfigurasi Google Sign-In Diperlukan'), findsOneWidget);
        expect(find.textContaining('id.motocheck.mobile'), findsOneWidget);
        expect(find.text('Salin SHA-1'), findsOneWidget);
        // Pastikan tidak ada fallback browser maupun tombol "Masuk via Browser"
        expect(find.textContaining('lewat browser'), findsNothing);
        expect(find.text('Masuk via Browser'), findsNothing);
      },
    );
  });

  group('2. Animasi Sapuan Tema Berulang (10x berturut-turut, 3 mode)', () {
    testWidgets(
      'ThemeTransitionScope konsisten memicu overlay animasi pada 10 klik beruntun tanpa macet',
      (WidgetTester tester) async {
        final themeProvider = ThemeProvider(storageService: _MemStorage());

        await tester.pumpWidget(
          ChangeNotifierProvider<ThemeProvider>.value(
            value: themeProvider,
            child: ThemeTransitionScope(
              themeProvider: themeProvider,
              child: Consumer<ThemeProvider>(
                builder: (context, tp, _) {
                  return MaterialApp(
                    themeMode: tp.themeMode,
                    themeAnimationDuration: Duration.zero,
                    theme: tp.lightThemeData,
                    darkTheme: tp.darkThemeData,
                    home: const Scaffold(body: Center(child: Text('Theme Test'))),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final styles = [
          ThemeTransitionStyle.diagonalSlash,
          ThemeTransitionStyle.radialWave,
          ThemeTransitionStyle.silkAurora,
        ];

        for (var i = 0; i < 10; i++) {
          final style = styles[i % styles.length];
          await themeProvider.setTransitionStyle(style);
          final targetDark = !themeProvider.isDarkMode;

          // Picu perubahan tema (jangan await dulu agar kita cek mid-animation)
          final future = themeProvider.toggleDarkMode(targetDark);
          // Tunggu snapshot capture & awal animasi
          await tester.pump(const Duration(milliseconds: 50));
          await tester.pump(const Duration(milliseconds: 200));

          // Pastikan overlay animasi sapuan aktif pada SETIAP iterasi (ke-1 s.d. ke-10)
          expect(
            find.byKey(ValueKey<String>('theme_transition_overlay_${style.name}')),
            findsOneWidget,
            reason: 'Animasi sapuan tema gagal tampil pada klik ke-${i + 1} (${style.name})',
          );

          // Selesaikan animasi 750ms
          await tester.pumpAndSettle();
          await future;

          // Pastikan overlay & lock bersih total setelah selesai
          expect(
            find.byKey(ValueKey<String>('theme_transition_overlay_${style.name}')),
            findsNothing,
          );
          expect(themeProvider.isDarkMode, targetDark);
        }

        // Uji juga pergantian Pilihan Warna (preset) setelah toggle
        final presetFuture = themeProvider.setPreset(AppThemePreset.crimsonRuby);
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump(const Duration(milliseconds: 200));
        expect(
          find.byKey(
            ValueKey<String>(
              'theme_transition_overlay_${themeProvider.transitionStyle.name}',
            ),
          ),
          findsOneWidget,
        );
        await tester.pumpAndSettle();
        await presetFuture;
        expect(themeProvider.preset, AppThemePreset.crimsonRuby);
      },
    );
  });

  group('3. Export Penamaan Foto & Before/After di Detail Riwayat', () {
    test('buildExportFileName membuat nama file unik yang rapi untuk After & Before', () {
      final fixed = DateTime(2026, 12, 28, 1, 30, 45);
      final afterName = DetectionImageService.buildExportFileName(
        isAfter: true,
        plateNumber: 'A 1376 SB',
        isPng: true,
        now: fixed,
      );
      final beforeName = DetectionImageService.buildExportFileName(
        isAfter: false,
        plateNumber: 'A 1376 SB',
        isPng: false,
        now: fixed,
      );
      expect(afterName, 'MotoCheck_After_A_1376_SB_20261228_013045.png');
      expect(beforeName, 'MotoCheck_Before_A_1376_SB_20261228_013045.jpg');
    });

    testWidgets(
      'Detail Pemeriksaan menampilkan switcher After/Before + tombol Simpan & fallback riwayat lama',
      (WidgetTester tester) async {
        final withBoxes = DetectionRecord.fromJson({
          'id': 'rec-after',
          'helmet_status': 'with_helmet',
          'plate_number': 'A 1376 SB',
          'image_url': '/api/v1/history/rec-after/image',
          'image_width': 1280,
          'image_height': 720,
          'boxes': const [
            {
              'label': 'with_helmet',
              'confidence': 0.95,
              'bbox': {'x1': 100, 'y1': 80, 'x2': 220, 'y2': 200},
            },
          ],
          'created_at': '2026-12-28T00:42:00Z',
        });
        final legacyNoBoxes = DetectionRecord.fromJson({
          'id': 'rec-legacy',
          'helmet_status': 'without_helmet',
          'plate_number': 'N 9999 AA',
          'image_url': '/api/v1/history/rec-legacy/image',
          'boxes': const [],
          'created_at': '2026-12-20T09:00:00Z',
        });

        final det = _StubDetection([withBoxes, legacyNoBoxes]);
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>(create: (_) => _StubAuth()),
              ChangeNotifierProvider<DetectionProvider>.value(value: det),
              ChangeNotifierProvider<LocaleProvider>(
                create: (_) => LocaleProvider(storageService: _MemStorage()),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: const HistoryScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Buka detail item baru (memiliki boxes -> default After)
        await tester.tap(find.text('A 1376 SB'));
        await tester.pumpAndSettle();

        expect(find.text('After (Deteksi)'), findsOneWidget);
        expect(find.text('Before (Asli)'), findsOneWidget);
        expect(find.text('Simpan After'), findsOneWidget);

        // Pindah ke Before -> tombol simpan berubah jadi Simpan Before
        await tester.tap(find.text('Before (Asli)'));
        await tester.pumpAndSettle();
        expect(find.text('Simpan Before'), findsOneWidget);

        // Tutup sheet, buka item legacy (tanpa boxes -> fallback aman)
        Navigator.of(tester.element(find.text('Detail Pemeriksaan'))).pop();
        await tester.pumpAndSettle();

        await tester.tap(find.text('N 9999 AA'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('belum tersedia untuk riwayat lama ini'),
          findsOneWidget,
        );
        expect(find.text('Simpan Before'), findsOneWidget);
      },
    );
  });

  group('4. Tur Interaktif Lihat Panduan (Deteksi -> Riwayat -> Beranda -> Profil)', () {
    testWidgets(
      'Menu Lihat Panduan berjalan sesuai urutan 1->2->0->3, mendukung Jeda/Kembali/Lewati & ulang bersih',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final themeProvider = ThemeProvider(storageService: _MemStorage());
        final localeProvider = LocaleProvider(storageService: _MemStorage());

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<ThemeProvider>.value(value: themeProvider),
              ChangeNotifierProvider<LocaleProvider>.value(value: localeProvider),
              ChangeNotifierProvider<AuthProvider>(create: (_) => _StubAuth()),
              ChangeNotifierProvider<DetectionProvider>(
                create: (_) => _StubDetection(const []),
              ),
            ],
            child: MaterialApp(
              theme: themeProvider.lightThemeData,
              home: const MainNavigationScreen(enableUpdateCheck: false),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Pindah ke tab Profil lalu ketuk "Lihat Panduan"
        await tester.tap(find.text('Profil').last);
        await tester.pumpAndSettle();

        final guideMenu = find.text('Lihat Panduan');
        await tester.dragUntilVisible(
          guideMenu,
          find.byType(ListView).first,
          const Offset(0, -140),
        );
        await tester.pumpAndSettle();
        expect(guideMenu, findsOneWidget);
        await tester.tap(guideMenu);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        // Langkah 1: Deteksi (index 1) + BackdropFilter blur aktif
        expect(InteractiveGuideOverlay.stepTabOrder, [1, 2, 0, 3]);
        expect(find.byType(BackdropFilter), findsOneWidget);
        expect(find.text('1/4'), findsOneWidget);
        expect(find.text('Tab Deteksi (Pemeriksaan AI)'), findsOneWidget);
        expect(find.text('Pemeriksaan'), findsOneWidget);

        // Uji tombol Jeda -> berubah menjadi Lanjut
        await tester.tap(find.text('Jeda'));
        await tester.pump();
        expect(find.text('Lanjut'), findsOneWidget);

        // Langkah 2: Riwayat (index 2)
        await tester.tap(find.text('Berikutnya'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 420));
        expect(find.text('2/4'), findsOneWidget);
        expect(find.text('Tab Riwayat Pemeriksaan'), findsOneWidget);
        expect(find.text('Riwayat Pemeriksaan'), findsOneWidget);

        // Langkah 3: Beranda (index 0)
        await tester.tap(find.text('Berikutnya'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 420));
        expect(find.text('3/4'), findsOneWidget);
        expect(find.text('Tab Beranda (Ringkasan Lapangan)'), findsOneWidget);

        // Uji Kembali ke Langkah 2
        await tester.tap(find.text('Kembali'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 420));
        expect(find.text('2/4'), findsOneWidget);

        // Maju lagi 2 -> 3 -> 4 (Profil)
        await tester.tap(find.text('Berikutnya'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 420));
        await tester.tap(find.text('Berikutnya'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 420));

        expect(find.text('4/4'), findsOneWidget);
        expect(find.text('Tab Profil & Pengaturan'), findsOneWidget);
        expect(find.text('Selesai'), findsOneWidget);

        // Selesaikan tur -> blur & overlay bersih total
        await tester.tap(find.text('Selesai'));
        await tester.pumpAndSettle();
        expect(find.byType(InteractiveGuideOverlay), findsNothing);
        expect(find.byType(BackdropFilter), findsNothing);

        // Klik "Lihat Panduan" sekali lagi -> harus mulai bersih dari 1/4 (Deteksi)
        await tester.dragUntilVisible(
          find.text('Lihat Panduan'),
          find.byType(ListView).first,
          const Offset(0, -140),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Lihat Panduan'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('1/4'), findsOneWidget);
        expect(find.text('Tab Deteksi (Pemeriksaan AI)'), findsOneWidget);

        // Tutup lewat tombol Lewati -> kembali bersih ke Profil tanpa overlay tertinggal
        await tester.tap(find.text('Lewati'));
        await tester.pumpAndSettle();
        expect(find.byType(InteractiveGuideOverlay), findsNothing);
        expect(find.text('Lihat Panduan'), findsOneWidget);
      },
    );
  });
}
