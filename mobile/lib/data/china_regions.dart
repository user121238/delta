import 'dart:convert';
import 'package:flutter/services.dart';
import '../services/weather_service.dart';

class ChinaDistrict {
  final String name;
  final double latitude;
  final double longitude;

  const ChinaDistrict({
    required this.name,
    required this.latitude,
    required this.longitude,
  });
}

class ChinaCity {
  final String name;
  final List<ChinaDistrict> districts;

  const ChinaCity({
    required this.name,
    required this.districts,
  });
}

class ChinaProvince {
  final String name;
  final List<ChinaCity> cities;

  const ChinaProvince({
    required this.name,
    required this.cities,
  });
}

class ChinaRegions {
  ChinaRegions._();

  static List<ChinaProvince>? _cache;

  static Future<List<ChinaProvince>> load({AssetBundle? bundle}) async {
    if (_cache != null && bundle == null) return _cache!;
    final raw = await (bundle ?? rootBundle).loadString('assets/data/china_regions.json');
    final parsed = parseJson(raw);
    if (bundle == null) _cache = parsed;
    return parsed;
  }

  static List<ChinaProvince> parseJson(String rawJson) {
    final decoded = jsonDecode(rawJson);
    if (decoded is! List) return const [];
    final provinces = <ChinaProvince>[];
    for (final pItem in decoded) {
      if (pItem is! List || pItem.length < 2) continue;
      final provName = pItem[0].toString().trim();
      final rawCities = pItem[1];
      if (provName.isEmpty || rawCities is! List) continue;

      final cities = <ChinaCity>[];
      for (final cItem in rawCities) {
        if (cItem is! List || cItem.length < 2) continue;
        final cityName = cItem[0].toString().trim();
        final rawAreas = cItem[1];
        if (cityName.isEmpty || rawAreas is! List) continue;

        final districts = <ChinaDistrict>[];
        for (final aItem in rawAreas) {
          if (aItem is! List || aItem.length < 3) continue;
          final areaName = aItem[0].toString().trim();
          final lat = (aItem[1] as num?)?.toDouble();
          final lng = (aItem[2] as num?)?.toDouble();
          if (areaName.isEmpty || lat == null || lng == null) continue;
          districts.add(ChinaDistrict(name: areaName, latitude: lat, longitude: lng));
        }
        if (districts.isNotEmpty) {
          cities.add(ChinaCity(name: cityName, districts: districts));
        }
      }
      if (cities.isNotEmpty) {
        provinces.add(ChinaProvince(name: provName, cities: cities));
      }
    }
    return provinces;
  }

  static String formatCityDisplayName({
    required String province,
    required String city,
    required String district,
  }) {
    final cleanCity = city.replaceFirst(RegExp(r'市$'), '');
    if (district == city || district == cleanCity) {
      return cleanCity;
    }
    // Keep concise district name in Hero/status badge while showing city · province in subtitle.
    return district;
  }

  static String formatSubtitle({
    required String province,
    required String city,
    required String district,
  }) {
    final parts = <String>[];
    if (city != district) parts.add(city);
    if (province != city && province != district) parts.add(province);
    return parts.join(' · ');
  }

  static Future<List<WeatherCityOption>> search(
    String query, {
    int limit = 20,
    AssetBundle? bundle,
  }) async {
    final clean = query.trim().replaceAll(RegExp(r'\s+'), '');
    if (clean.isEmpty) return const [];
    final provinces = await load(bundle: bundle);
    final scored = <({int score, WeatherCityOption option})>[];

    for (final p in provinces) {
      for (final c in p.cities) {
        for (final d in c.districts) {
          final full = '${p.name}${c.name}${d.name}';
          final cityDistrict = '${c.name}${d.name}';
          int score = -1;
          if (d.name == clean || c.name == clean) {
            score = 0;
          } else if (d.name.startsWith(clean)) {
            score = 1;
          } else if (c.name.startsWith(clean)) {
            score = 2;
          } else if (d.name.contains(clean)) {
            score = 3;
          } else if (cityDistrict.contains(clean)) {
            score = 4;
          } else if (full.contains(clean)) {
            score = 5;
          }
          if (score < 0) continue;

          // Slightly prioritize major municipalities/prefecture districts (ending in 区) over tiny banners/townships.
          final tieBreak = d.name.endsWith('区') ? 0 : (d.name.endsWith('市') ? 1 : 2);
          scored.add((
            score: score * 10 + tieBreak,
            option: WeatherCityOption(
              name: formatCityDisplayName(
                province: p.name,
                city: c.name,
                district: d.name,
              ),
              subtitle: formatSubtitle(
                province: p.name,
                city: c.name,
                district: d.name,
              ),
              latitude: d.latitude,
              longitude: d.longitude,
            ),
          ));
        }
      }
    }

    scored.sort((a, b) => a.score.compareTo(b.score));
    return scored.take(limit).map((e) => e.option).toList();
  }
}
