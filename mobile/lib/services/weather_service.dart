import 'dart:convert';
import 'package:http/http.dart' as http;
import '../data/app_db.dart';
import '../models/delta_models.dart';

class WeatherCityOption {
  final String name;
  final String subtitle;
  final double latitude;
  final double longitude;

  const WeatherCityOption({
    required this.name,
    this.subtitle = '',
    required this.latitude,
    required this.longitude,
  });
}

const List<WeatherCityOption> kPresetWeatherCities = [
  WeatherCityOption(name: '北京', subtitle: '北京市', latitude: 39.9042, longitude: 116.4074),
  WeatherCityOption(name: '上海', subtitle: '上海市', latitude: 31.2304, longitude: 121.4737),
  WeatherCityOption(name: '广州', subtitle: '广东', latitude: 23.1291, longitude: 113.2644),
  WeatherCityOption(name: '深圳', subtitle: '广东', latitude: 22.5431, longitude: 114.0579),
  WeatherCityOption(name: '杭州', subtitle: '浙江', latitude: 30.2741, longitude: 120.1551),
  WeatherCityOption(name: '成都', subtitle: '四川', latitude: 30.5728, longitude: 104.0668),
  WeatherCityOption(name: '南京', subtitle: '江苏', latitude: 32.0603, longitude: 118.7969),
  WeatherCityOption(name: '武汉', subtitle: '湖北', latitude: 30.5928, longitude: 114.3055),
  WeatherCityOption(name: '西安', subtitle: '陕西', latitude: 34.3416, longitude: 108.9398),
  WeatherCityOption(name: '重庆', subtitle: '重庆市', latitude: 29.4316, longitude: 106.9123),
];

class WeatherService {
  WeatherService._();

  static final http.Client _defaultClient = http.Client();
  static const Duration _refreshInterval = Duration(hours: 3);

  static Future<List<WeatherCityOption>> searchCities(
    String query, {
    http.Client? client,
  }) async {
    final clean = query.trim();
    if (clean.isEmpty) return const [];
    final httpClient = client ?? _defaultClient;

    // Prefer OpenStreetMap Nominatim for accurate Chinese district/county lookup
    // (e.g. searching "白云" resolves "白云区 · 广州市 · 广东省", which GeoNames misses).
    try {
      final osmResults = await _searchCitiesNominatim(clean, httpClient);
      if (osmResults.isNotEmpty) return osmResults;
    } catch (_) {
      // Fall back to Open-Meteo geocoding if Nominatim is unreachable or rate-limited.
    }

    return _searchCitiesOpenMeteo(clean, httpClient);
  }

  static Future<List<WeatherCityOption>> _searchCitiesNominatim(
    String query,
    http.Client client,
  ) async {
    final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
      'q': query,
      'format': 'jsonv2',
      'addressdetails': '1',
      'accept-language': 'zh-CN',
      'limit': '10',
    });
    final resp = await client.get(
      uri,
      headers: const {
        'User-Agent': 'DeltaLightTrack/1.2 (local-first weather city search)',
      },
    ).timeout(const Duration(seconds: 8));
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('城市搜索失败 (${resp.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
    if (decoded is! List) return const [];

    final out = <WeatherCityOption>[];
    final seen = <String>{};
    for (final item in decoded) {
      if (item is! Map) continue;
      final name = (item['name'] ?? '').toString().trim();
      final lat = double.tryParse((item['lat'] ?? '').toString());
      final lon = double.tryParse((item['lon'] ?? '').toString());
      if (name.isEmpty || lat == null || lon == null) continue;

      final displayName = (item['display_name'] ?? '').toString();
      final parts = <String>[];
      for (final rawSeg in displayName.split(',')) {
        final seg = rawSeg.trim();
        if (seg.isEmpty || seg == name || seg == '中国') continue;
        if (RegExp(r'^\d+$').hasMatch(seg)) continue;
        if (!parts.contains(seg)) {
          parts.add(seg);
        }
        if (parts.length >= 3) break;
      }
      final subtitle = parts.join(' · ');
      final dedupeKey = '$name|$subtitle';
      if (!seen.add(dedupeKey)) continue;

      out.add(WeatherCityOption(
        name: name,
        subtitle: subtitle,
        latitude: lat,
        longitude: lon,
      ));
    }
    return out;
  }

  static Future<List<WeatherCityOption>> _searchCitiesOpenMeteo(
    String query,
    http.Client client,
  ) async {
    final uri = Uri.https('geocoding-api.open-meteo.com', '/v1/search', {
      'name': query,
      'count': '10',
      'language': 'zh',
      'format': 'json',
    });
    final resp = await client.get(uri).timeout(const Duration(seconds: 8));
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('城市搜索失败 (${resp.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
    if (decoded is! Map) return const [];
    final rawResults = decoded['results'];
    if (rawResults is! List) return const [];
    final out = <WeatherCityOption>[];
    final seen = <String>{};
    for (final item in rawResults) {
      if (item is! Map) continue;
      final name = (item['name'] ?? '').toString().trim();
      final lat = (item['latitude'] as num?)?.toDouble();
      final lon = (item['longitude'] as num?)?.toDouble();
      if (name.isEmpty || lat == null || lon == null) continue;
      final admin2 = (item['admin2'] ?? '').toString().trim();
      final admin1 = (item['admin1'] ?? '').toString().trim();
      final country = (item['country'] ?? '').toString().trim();
      final parts = <String>[];
      for (final seg in [admin2, admin1, if (country != '中国') country]) {
        if (seg.isNotEmpty && seg != name && !parts.contains(seg)) {
          parts.add(seg);
        }
      }
      final subtitle = parts.join(' · ');
      final dedupeKey = '$name|$subtitle';
      if (!seen.add(dedupeKey)) continue;
      out.add(WeatherCityOption(
        name: name,
        subtitle: subtitle,
        latitude: lat,
        longitude: lon,
      ));
    }
    return out;
  }

  static Future<DailyWeather?> fetchTodayWeather(
    WeatherSettings settings, {
    String? dateKey,
    http.Client? client,
  }) async {
    if (!settings.hasCity) return null;
    final uri = Uri.https('api.open-meteo.com', '/v1/forecast', {
      'latitude': settings.latitude!.toString(),
      'longitude': settings.longitude!.toString(),
      'current': 'temperature_2m,weather_code',
      'daily': 'weather_code,temperature_2m_max,temperature_2m_min',
      'timezone': 'auto',
      'forecast_days': '1',
    });
    final resp = await (client ?? _defaultClient)
        .get(uri)
        .timeout(const Duration(seconds: 8));
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      return null;
    }
    final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
    if (decoded is! Map) return null;

    final current = decoded['current'] is Map
        ? Map<String, dynamic>.from(decoded['current'] as Map)
        : const <String, dynamic>{};
    final daily = decoded['daily'] is Map
        ? Map<String, dynamic>.from(decoded['daily'] as Map)
        : const <String, dynamic>{};

    final curTemp = (current['temperature_2m'] as num?)?.toDouble();
    final curWmo = (current['weather_code'] as num?)?.round();
    final dailyTimes = daily['time'] is List ? daily['time'] as List : const [];
    final dailyMaxList = daily['temperature_2m_max'] is List
        ? daily['temperature_2m_max'] as List
        : const [];
    final dailyMinList = daily['temperature_2m_min'] is List
        ? daily['temperature_2m_min'] as List
        : const [];
    final dailyWmoList = daily['weather_code'] is List
        ? daily['weather_code'] as List
        : const [];

    final tempMax = dailyMaxList.isNotEmpty ? (dailyMaxList.first as num?)?.toDouble() : null;
    final tempMin = dailyMinList.isNotEmpty ? (dailyMinList.first as num?)?.toDouble() : null;
    final dailyWmo = dailyWmoList.isNotEmpty ? (dailyWmoList.first as num?)?.round() : null;
    final effectiveWmo = curWmo ?? dailyWmo;
    final resolvedDate = (dateKey != null && dateKey.trim().isNotEmpty)
        ? dateKey.trim()
        : (dailyTimes.isNotEmpty ? dailyTimes.first.toString().trim() : AppDb.todayIso());

    if (effectiveWmo == null && curTemp == null && tempMin == null && tempMax == null) {
      return null;
    }

    return DailyWeather(
      date: resolvedDate,
      wmoCode: effectiveWmo,
      condition: classifyWeatherCondition(
        wmoCode: effectiveWmo,
        tempMin: tempMin,
        tempMax: tempMax,
      ),
      label: wmoWeatherLabel(effectiveWmo),
      tempMin: tempMin,
      tempMax: tempMax,
      tempCurrent: curTemp,
      isManual: false,
      updatedAt: DateTime.now().toIso8601String(),
    );
  }

  /// Silently refreshes today's weather if enabled, city configured, not manual,
  /// and stale (>3h). Never throws or surfaces network errors.
  static Future<DailyWeather?> maybeRefreshTodayWeather(
    AppDb db, {
    bool force = false,
    String? todayOverride,
    http.Client? client,
  }) async {
    try {
      final settings = await db.getWeatherSettings();
      if (!settings.enabled || !settings.hasCity) return null;

      final today = todayOverride ?? AppDb.todayIso();
      final existing = await db.getDailyWeather(today);
      if (!force && existing != null) {
        if (existing.isManual) return null;
        final updated = DateTime.tryParse(existing.updatedAt);
        if (updated != null) {
          final age = DateTime.now().difference(updated);
          if (!age.isNegative && age < _refreshInterval) {
            return null;
          }
        }
      }

      final fetched = await fetchTodayWeather(
        settings,
        dateKey: today,
        client: client,
      );
      if (fetched == null) return null;
      await db.upsertDailyWeather(fetched, respectManual: !force);
      return await db.getDailyWeather(today);
    } catch (_) {
      return null;
    }
  }
}
