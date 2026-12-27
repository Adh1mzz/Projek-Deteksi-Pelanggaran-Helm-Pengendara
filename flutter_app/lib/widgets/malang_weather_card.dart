import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show MethodChannel;
import 'package:http/http.dart' as http;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';

import '../core/theme/app_theme.dart';
import '../providers/locale_provider.dart';
import '../providers/theme_provider.dart';

class _CityWeatherPreset {
  final String name;
  final double lat;
  final double lon;
  final int temp;
  final int hum;
  final int wind;
  final int feels;
  final String descId;
  final String descEn;
  final String kind; // 'cloudy' | 'rain' | 'clear'

  const _CityWeatherPreset({
    required this.name,
    required this.lat,
    required this.lon,
    required this.temp,
    required this.hum,
    required this.wind,
    required this.feels,
    required this.descId,
    required this.descEn,
    required this.kind,
  });
}

class _HourlyForecastItem {
  final String hourLabel;
  final int tempC;

  const _HourlyForecastItem({
    required this.hourLabel,
    required this.tempC,
  });
}

/// Widget Cuaca Beranda MotoCheck Real-Time GPS + Open-Meteo Live API.
///
/// - Meminta izin lokasi Android (`Permission.locationWhenInUse`) dan membaca koordinat GPS
///   asli perangkat via `MethodChannel('id.motocheck.mobile/location')` + reverse geocoding.
/// - Mengambil data cuaca saat ini & prakiraan 5 jam ke depan asli dari Open-Meteo API
///   (`https://api.open-meteo.com/v1/forecast`).
/// - Tetap menyediakan tombol `Kota ↻` sebagai fallback bila izin lokasi ditolak / GPS mati.
class MalangWeatherCard extends StatefulWidget {
  const MalangWeatherCard({super.key});

  @override
  State<MalangWeatherCard> createState() => _MalangWeatherCardState();
}

class _MalangWeatherCardState extends State<MalangWeatherCard> {
  static const MethodChannel _locationChannel =
      MethodChannel('id.motocheck.mobile/location');

  static const List<_CityWeatherPreset> _cities = [
    _CityWeatherPreset(
      name: 'Malang',
      lat: -7.98,
      lon: 112.63,
      temp: 24,
      hum: 90,
      wind: 3,
      feels: 25,
      descId: 'Berawan',
      descEn: 'Cloudy',
      kind: 'cloudy',
    ),
    _CityWeatherPreset(
      name: 'Ngawi',
      lat: -7.40,
      lon: 111.45,
      temp: 28,
      hum: 76,
      wind: 9,
      feels: 30,
      descId: 'Cerah Berawan',
      descEn: 'Partly Cloudy',
      kind: 'cloudy',
    ),
    _CityWeatherPreset(
      name: 'Yogyakarta',
      lat: -7.80,
      lon: 110.36,
      temp: 26,
      hum: 84,
      wind: 6,
      feels: 28,
      descId: 'Hujan Ringan',
      descEn: 'Light Rain',
      kind: 'rain',
    ),
    _CityWeatherPreset(
      name: 'Surabaya',
      lat: -7.25,
      lon: 112.75,
      temp: 30,
      hum: 72,
      wind: 11,
      feels: 33,
      descId: 'Cerah',
      descEn: 'Clear',
      kind: 'clear',
    ),
    _CityWeatherPreset(
      name: 'Jakarta',
      lat: -6.20,
      lon: 106.85,
      temp: 29,
      hum: 78,
      wind: 8,
      feels: 32,
      descId: 'Berawan',
      descEn: 'Cloudy',
      kind: 'cloudy',
    ),
  ];

  int _cityIndex = 0;
  bool _usingGps = false;
  bool _locating = false;
  bool _expanded = false;
  bool _refreshing = false;

  late String _locationName;
  late double _lat;
  late double _lon;
  late int _tempC;
  late int _humidity;
  late int _windKmh;
  late int _feelsLike;
  late String _descId;
  late String _descEn;
  late String _kind;
  List<_HourlyForecastItem> _hourlyItems = const [];

  bool get _isFlutterTest =>
      !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

  @override
  void initState() {
    super.initState();
    _applyPreset(_cities[0]);
    if (!_isFlutterTest) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _bootstrapLiveWeather();
        }
      });
    }
  }

  void _applyPreset(_CityWeatherPreset c) {
    _usingGps = false;
    _locationName = c.name;
    _lat = c.lat;
    _lon = c.lon;
    _tempC = c.temp;
    _humidity = c.hum;
    _windKmh = c.wind;
    _feelsLike = c.feels;
    _descId = c.descId;
    _descEn = c.descEn;
    _kind = c.kind;
    _hourlyItems = const [];
  }

  Future<void> _bootstrapLiveWeather() async {
    if (!kIsWeb && Platform.isAndroid) {
      final ok = await _detectGpsAndFetchWeather(requestPermission: true);
      if (ok) return;
    }
    await _fetchLiveWeather();
  }

  Future<bool> _detectGpsAndFetchWeather({
    required bool requestPermission,
    bool showFeedback = false,
  }) async {
    if (_locating || kIsWeb || !Platform.isAndroid) return false;
    setState(() => _locating = true);
    try {
      var status = await Permission.locationWhenInUse.status;
      if (!status.isGranted && requestPermission) {
        status = await Permission.locationWhenInUse.request();
      }

      if (status.isPermanentlyDenied) {
        if (showFeedback && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text(
                'Izin lokasi ditolak permanen. Aktifkan di Pengaturan untuk cuaca GPS real-time.',
              ),
              action: SnackBarAction(
                label: 'Pengaturan',
                onPressed: openAppSettings,
              ),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
        return false;
      }

      if (!status.isGranted) {
        if (showFeedback && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Izin lokasi belum diaktifkan. Menampilkan cuaca kota pilihan.',
              ),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
        return false;
      }

      final raw = await _locationChannel
          .invokeMapMethod<String, dynamic>('getCurrentLocation');
      if (raw == null) return false;

      final lat = (raw['lat'] as num?)?.toDouble();
      final lon = (raw['lon'] as num?)?.toDouble();
      if (lat == null || lon == null) return false;

      var city = (raw['city'] ?? '').toString().trim();
      if (city.isEmpty) {
        city = await _reverseGeocodeFallback(lat, lon);
      }
      if (city.isEmpty) {
        city = '${lat.toStringAsFixed(2)}, ${lon.toStringAsFixed(2)}';
      }

      if (!mounted) return false;
      setState(() {
        _usingGps = true;
        _lat = lat;
        _lon = lon;
        _locationName = city;
      });

      await _fetchLiveWeather();
      return true;
    } catch (_) {
      if (showFeedback && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'GPS perangkat belum aktif. Pastikan Lokasi (GPS) menyala lalu coba lagi.',
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return false;
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<String> _reverseGeocodeFallback(double lat, double lon) async {
    try {
      final uri = Uri.parse(
        'https://api.bigdatacloud.net/data/reverse-geocode-client'
        '?latitude=$lat&longitude=$lon&localityLanguage=id',
      );
      final resp = await http.get(uri).timeout(const Duration(seconds: 5));
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        final rawCity = (data['city'] ??
                data['locality'] ??
                data['principalSubdivision'] ??
                '')
            .toString()
            .trim();
        return rawCity
            .replaceFirst(RegExp(r'^Kota\s+', caseSensitive: false), '')
            .replaceFirst(RegExp(r'^Kabupaten\s+', caseSensitive: false), '')
            .trim();
      }
    } catch (_) {}
    return '';
  }

  void _cycleCity() {
    setState(() {
      _cityIndex = (_cityIndex + 1) % _cities.length;
      _applyPreset(_cities[_cityIndex]);
    });
    if (!_isFlutterTest) {
      _fetchLiveWeather();
    }
  }

  void _applyWmoCode(int code) {
    if (code >= 95) {
      _descId = 'Badai Petir';
      _descEn = 'Thunderstorm';
      _kind = 'rain';
    } else if (code >= 80) {
      _descId = 'Hujan Deras';
      _descEn = 'Rain Showers';
      _kind = 'rain';
    } else if (code >= 61) {
      _descId = 'Hujan';
      _descEn = 'Rain';
      _kind = 'rain';
    } else if (code >= 51) {
      _descId = 'Gerimis';
      _descEn = 'Drizzle';
      _kind = 'rain';
    } else if (code >= 45) {
      _descId = 'Berkabut';
      _descEn = 'Foggy';
      _kind = 'cloudy';
    } else if (code >= 2) {
      _descId = 'Berawan';
      _descEn = 'Cloudy';
      _kind = 'cloudy';
    } else if (code == 1) {
      _descId = 'Cerah Berawan';
      _descEn = 'Mostly Clear';
      _kind = 'cloudy';
    } else {
      _descId = 'Cerah';
      _descEn = 'Clear';
      _kind = 'clear';
    }
  }

  Future<void> _fetchLiveWeather() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    try {
      final uri = Uri.parse(
        'https://api.open-meteo.com/v1/forecast'
        '?latitude=${_lat.toStringAsFixed(4)}&longitude=${_lon.toStringAsFixed(4)}'
        '&current=temperature_2m,relative_humidity_2m,apparent_temperature,wind_speed_10m,weather_code'
        '&hourly=temperature_2m,weather_code'
        '&timezone=auto&forecast_days=2',
      );
      final resp = await http.get(uri).timeout(const Duration(seconds: 7));
      if (resp.statusCode == 200 && mounted) {
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        final cur = data['current'] as Map<String, dynamic>?;
        final hourly = data['hourly'] as Map<String, dynamic>?;

        final parsedHourly = <_HourlyForecastItem>[];
        if (hourly != null) {
          final times = hourly['time'] as List<dynamic>?;
          final temps = hourly['temperature_2m'] as List<dynamic>?;
          if (times != null && temps != null) {
            final now = DateTime.now();
            for (var i = 0; i < times.length && i < temps.length; i++) {
              final dt = DateTime.tryParse(times[i].toString());
              final tVal = (temps[i] as num?)?.round();
              if (dt == null || tVal == null) continue;
              if (dt.isAfter(now)) {
                parsedHourly.add(
                  _HourlyForecastItem(
                    hourLabel: '${dt.hour.toString().padLeft(2, '0')}:00',
                    tempC: tVal,
                  ),
                );
                if (parsedHourly.length >= 5) break;
              }
            }
          }
        }

        if (cur != null) {
          final code = (cur['weather_code'] as num?)?.toInt() ?? 2;
          setState(() {
            _tempC = (cur['temperature_2m'] as num?)?.round() ?? _tempC;
            _humidity =
                (cur['relative_humidity_2m'] as num?)?.round() ?? _humidity;
            _windKmh = (cur['wind_speed_10m'] as num?)?.round() ?? _windKmh;
            _feelsLike =
                (cur['apparent_temperature'] as num?)?.round() ?? _feelsLike;
            _applyWmoCode(code);
            if (parsedHourly.isNotEmpty) {
              _hourlyItems = parsedHourly;
            }
          });
        }
      }
    } catch (_) {
      // Offline fallback tetap terjaga.
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final strings = AppStrings.of(context);
    AppPresetPalette palette;
    try {
      palette = context.watch<ThemeProvider>().palette;
    } catch (_) {
      palette = AppTheme.paletteOf(AppThemePreset.emeraldPorcelain);
    }
    final desc = strings.isEn ? _descEn : _descId;
    final baseHour = DateTime.now().hour;
    const fallbackOffsets = [0, -1, -1, -2, -2];
    final displayHourly = _hourlyItems.length >= 5
        ? _hourlyItems
        : [
            for (var i = 0; i < 5; i++)
              _HourlyForecastItem(
                hourLabel:
                    '${((baseHour + i + 1) % 24).toString().padLeft(2, '0')}:00',
                tempC: _tempC + fallbackOffsets[i],
              ),
          ];

    return Container(
      decoration: BoxDecoration(
        gradient: palette.weatherGradient(isDark),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.42 : 0.22),
            blurRadius: 24,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned(
            top: -45,
            right: -35,
            child: IgnorePointer(
              child: Container(
                width: 140,
                height: 140,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      Colors.white.withValues(alpha: 0.18),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () => setState(() => _expanded = !_expanded),
              child: Padding(
                padding: const EdgeInsets.all(15),
                child: Column(
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 7,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color:
                                          Colors.white.withValues(alpha: 0.16),
                                      borderRadius: BorderRadius.circular(99),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          _usingGps
                                              ? LucideIcons.navigation
                                              : LucideIcons.mapPin,
                                          size: 11,
                                          color: _usingGps
                                              ? const Color(0xFF6EE7B7)
                                              : Colors.white,
                                        ),
                                        const SizedBox(width: 4),
                                        ConstrainedBox(
                                          constraints: const BoxConstraints(
                                            maxWidth: 115,
                                          ),
                                          child: Text(
                                            _locationName,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Text(
                                    _expanded
                                        ? (strings.isEn
                                            ? 'Hide'
                                            : 'Sembunyikan')
                                        : (strings.isEn
                                            ? 'Tap details'
                                            : 'Ketuk detail'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color:
                                          Colors.white.withValues(alpha: 0.78),
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.baseline,
                                textBaseline: TextBaseline.alphabetic,
                                children: [
                                  Text(
                                    '$_tempC°',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 32,
                                      fontWeight: FontWeight.w800,
                                      height: 1.0,
                                      letterSpacing: -0.8,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      desc,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: Colors.white
                                            .withValues(alpha: 0.84),
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 10,
                                runSpacing: 4,
                                children: [
                                  _MetricPill(
                                    icon: LucideIcons.droplets,
                                    text: '$_humidity%',
                                  ),
                                  _MetricPill(
                                    icon: LucideIcons.wind,
                                    text: '$_windKmh km/j',
                                  ),
                                  _MetricPill(
                                    icon: LucideIcons.thermometer,
                                    text: '$_feelsLike°C',
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            _WeatherGlyph(kind: _kind, isDark: isDark),
                            const SizedBox(height: 6),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Tooltip(
                                  message: strings.isEn
                                      ? 'Use Live GPS Location'
                                      : 'Lokasi GPS Live',
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(8),
                                    onTap: _locating
                                        ? null
                                        : () => _detectGpsAndFetchWeather(
                                              requestPermission: true,
                                              showFeedback: true,
                                            ),
                                    child: Container(
                                      width: 24,
                                      height: 24,
                                      decoration: BoxDecoration(
                                        color: _usingGps
                                            ? const Color(0xFF10B981)
                                                .withValues(alpha: 0.35)
                                            : Colors.white
                                                .withValues(alpha: 0.16),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: _locating
                                          ? const Padding(
                                              padding: EdgeInsets.all(5),
                                              child: CircularProgressIndicator(
                                                strokeWidth: 1.8,
                                                color: Colors.white,
                                              ),
                                            )
                                          : const Icon(
                                              LucideIcons.locateFixed,
                                              size: 12,
                                              color: Colors.white,
                                            ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                InkWell(
                                  borderRadius: BorderRadius.circular(8),
                                  onTap: _cycleCity,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color:
                                          Colors.white.withValues(alpha: 0.16),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      strings.isEn ? 'City ↻' : 'Kota ↻',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                InkWell(
                                  borderRadius: BorderRadius.circular(8),
                                  onTap: _fetchLiveWeather,
                                  child: Container(
                                    width: 24,
                                    height: 24,
                                    decoration: BoxDecoration(
                                      color:
                                          Colors.white.withValues(alpha: 0.16),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: _refreshing
                                        ? const Padding(
                                            padding: EdgeInsets.all(5),
                                            child: CircularProgressIndicator(
                                              strokeWidth: 1.8,
                                              color: Colors.white,
                                            ),
                                          )
                                        : const Icon(
                                            LucideIcons.refreshCw,
                                            size: 12,
                                            color: Colors.white,
                                          ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ],
                    ),
                    AnimatedCrossFade(
                      firstChild: const SizedBox.shrink(),
                      secondChild: Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Column(
                          children: [
                            Container(
                              height: 1,
                              color: Colors.white.withValues(alpha: 0.15),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                for (var i = 0; i < displayHourly.length; i++)
                                  Expanded(
                                    child: Container(
                                      margin: EdgeInsets.only(
                                        right: i < displayHourly.length - 1
                                            ? 6
                                            : 0,
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 7,
                                        horizontal: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.white
                                            .withValues(alpha: 0.12),
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Column(
                                        children: [
                                          Text(
                                            displayHourly[i].hourLabel,
                                            style: TextStyle(
                                              color: Colors.white
                                                  .withValues(alpha: 0.8),
                                              fontSize: 9.5,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          const SizedBox(height: 3),
                                          Text(
                                            '${displayHourly[i].tempC}°',
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      crossFadeState: _expanded
                          ? CrossFadeState.showSecond
                          : CrossFadeState.showFirst,
                      duration: const Duration(milliseconds: 240),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MetricPill extends StatelessWidget {
  final IconData icon;
  final String text;

  const _MetricPill({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 12, color: Colors.white.withValues(alpha: 0.82)),
        const SizedBox(width: 3),
        Text(
          text,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _WeatherGlyph extends StatelessWidget {
  final String kind;
  final bool isDark;

  const _WeatherGlyph({required this.kind, required this.isDark});

  @override
  Widget build(BuildContext context) {
    if (kind == 'rain') {
      return const SizedBox(
        width: 48,
        height: 44,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Icon(LucideIcons.cloudRain, size: 38, color: Color(0xFF93C5FD)),
          ],
        ),
      );
    }
    if (kind == 'clear') {
      return SizedBox(
        width: 48,
        height: 44,
        child: Icon(
          isDark ? LucideIcons.moonStar : LucideIcons.sun,
          size: 36,
          color: const Color(0xFFFDE68A),
        ),
      );
    }
    return SizedBox(
      width: 48,
      height: 44,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned(
            right: 4,
            top: 2,
            child: Icon(
              isDark ? LucideIcons.moon : LucideIcons.sun,
              size: 20,
              color: const Color(0xFFFBBF24),
            ),
          ),
          const Positioned(
            left: 4,
            bottom: 2,
            child: Icon(
              LucideIcons.cloud,
              size: 32,
              color: Color(0xFFF1F5F9),
            ),
          ),
        ],
      ),
    );
  }
}
