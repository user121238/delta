import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:delta_mobile/data/china_regions.dart';
import 'package:delta_mobile/data/daily_poems.dart';
import 'package:delta_mobile/models/delta_models.dart';
import 'package:delta_mobile/services/weather_service.dart';

void main() {
  test('classifyWeatherCondition handles WMO codes and temperature thresholds', () {
    // Rain / snow / thunderstorm (WMO 51-99) always takes precedence
    expect(classifyWeatherCondition(wmoCode: 61, tempMin: 5, tempMax: 10), WeatherConditions.rain);
    expect(classifyWeatherCondition(wmoCode: 73, tempMin: -2, tempMax: 1), WeatherConditions.rain);
    expect(classifyWeatherCondition(wmoCode: 95, tempMin: 24, tempMax: 32), WeatherConditions.rain);

    // Cold threshold when non-rain (<= 13°C)
    expect(classifyWeatherCondition(wmoCode: 0, tempMin: 13, tempMax: 20), WeatherConditions.cold);
    expect(classifyWeatherCondition(wmoCode: 3, tempMin: 8, tempMax: 15), WeatherConditions.cold);

    // Warm threshold when non-rain and not cold (>= 29°C)
    expect(classifyWeatherCondition(wmoCode: 2, tempMin: 22, tempMax: 29), WeatherConditions.warm);
    expect(classifyWeatherCondition(wmoCode: 0, tempMin: 25, tempMax: 34), WeatherConditions.warm);

    // Sunny (WMO 0-1) within mild temp range
    expect(classifyWeatherCondition(wmoCode: 0, tempMin: 16, tempMax: 25), WeatherConditions.sunny);
    expect(classifyWeatherCondition(wmoCode: 1, tempMin: 18, tempMax: 26), WeatherConditions.sunny);

    // Cloudy / overcast / fog (WMO 2-48) within mild temp range
    expect(classifyWeatherCondition(wmoCode: 2, tempMin: 16, tempMax: 25), WeatherConditions.cloudy);
    expect(classifyWeatherCondition(wmoCode: 3, tempMin: 15, tempMax: 24), WeatherConditions.cloudy);
    expect(classifyWeatherCondition(wmoCode: 45, tempMin: 14, tempMax: 22), WeatherConditions.cloudy);
  });

  test('offline poem library has 60 poems, deterministic picks, and weather linkage', () {
    expect(kDailyPoems.length, 60);

    // Deterministic for the same date
    final a = pickDailyPoem('2026-12-21');
    final b = pickDailyPoem('2026-12-21');
    expect(a.text, b.text);
    expect(a.author, b.author);

    // Weather-linked pool contains only matching condition + any
    for (final cond in WeatherConditions.all) {
      final pool = poemPoolForCondition(cond);
      expect(pool.isNotEmpty, isTrue);
      expect(pool.every((p) => p.tag == cond || p.tag == 'any'), isTrue);
      final picked = pickDailyPoem('2026-12-21', weatherCondition: cond);
      expect(picked.tag == cond || picked.tag == 'any', isTrue);
    }

    // Without weather condition, full 60-poem pool is used
    expect(poemPoolForCondition(null).length, 60);
    expect(poemPoolForCondition('unknown').length, 60);
  });

  test('DailyPoem parses Jinrishici online payload and roundtrips cache JSON', () async {
    const samplePayload = '''
    {
      "status": "success",
      "data": {
        "content": "明月松间照，清泉石上流。",
        "origin": {
          "title": "山居秋暝",
          "dynasty": "唐代",
          "author": "王维",
          "content": [
            "空山新雨后，天气晚来秋。",
            "明月松间照，清泉石上流。",
            "竹喧归浣女，莲动下渔舟。",
            "随意春芳歇，王孙自可留。"
          ]
        }
      }
    }
    ''';

    final mockClient = MockClient(
      (_) async => http.Response.bytes(utf8.encode(samplePayload), 200),
    );
    final poem = await fetchOnlineDailyPoem(client: mockClient);
    expect(poem, isNotNull);
    expect(poem!.text, '明月松间照，清泉石上流。');
    expect(poem.author, '王维');
    expect(poem.title, '山居秋暝');
    expect(poem.dynasty, '唐代');
    expect(poem.hasFullText, isTrue);
    expect(poem.fullLines.length, 4);

    final restored = DailyPoem.fromJson(poem.toJson());
    expect(restored.title, '山居秋暝');
    expect(restored.fullLines, poem.fullLines);
  });

  test('WeatherService parses Open-Meteo geocoding and forecast payloads', () async {
    final mockClient = MockClient((req) async {
      if (req.url.host == 'geocoding-api.open-meteo.com') {
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'results': [
              {
                'name': '深圳',
                'admin1': '广东',
                'country': '中国',
                'latitude': 22.5431,
                'longitude': 114.0579,
              },
            ],
          })),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      return http.Response.bytes(
        utf8.encode(jsonEncode({
          'current': {'temperature_2m': 12.4, 'weather_code': 3},
          'daily': {
            'time': ['2026-12-21'],
            'weather_code': [3],
            'temperature_2m_min': [11.0],
            'temperature_2m_max': [18.0],
          },
        })),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });

    final cities = await WeatherService.searchCities('深圳', client: mockClient);
    expect(cities.length, 1);
    expect(cities.first.name, '深圳');
    expect(cities.first.subtitle, '广东');

    final w = await WeatherService.fetchTodayWeather(
      const WeatherSettings(
        enabled: true,
        cityName: '深圳',
        latitude: 22.5431,
        longitude: 114.0579,
      ),
      client: mockClient,
    );
    expect(w, isNotNull);
    expect(w!.date, '2026-12-21');
    expect(w.label, '阴');
    expect(w.condition, WeatherConditions.cold); // tempMin 11 <= 13
    expect(w.displayText, '12° 阴');
  });

  test('WeatherService prefers Nominatim for Chinese districts and deduplicates results',
      () async {
    final mockClient = MockClient((req) async {
      if (req.url.host == 'nominatim.openstreetmap.org') {
        return http.Response.bytes(
          utf8.encode(jsonEncode([
            {
              'name': '白云区',
              'display_name': '白云区, 广州市, 广东省, 中国',
              'lat': '23.1606324',
              'lon': '113.2678950',
            },
            {
              'name': '白云区',
              'display_name': '白云区, 贵阳市, 贵州省, 中国',
              'lat': '26.7383299',
              'lon': '106.6756083',
            },
            {
              'name': '白云区',
              'display_name': '白云区, 贵阳市, 贵州省, 中国',
              'lat': '26.6817444',
              'lon': '106.6192162',
            },
          ])),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      fail('Should not fall back when Nominatim returns results');
    });

    final cities = await WeatherService.searchCities('白云', client: mockClient);
    expect(cities.length, 2);
    expect(cities[0].name, '白云区');
    expect(cities[0].subtitle, '广州市 · 广东省');
    expect(cities[0].latitude, closeTo(23.1606, 0.001));
    expect(cities[1].name, '白云区');
    expect(cities[1].subtitle, '贵阳市 · 贵州省');
  });

  test('offline china_regions.json loads all 34 provinces and matches 白云/广州白云区 instantly',
      () {
    final raw = File('assets/data/china_regions.json').readAsStringSync();
    final provinces = ChinaRegions.parseJson(raw);
    expect(provinces.length, 34);

    final gd = provinces.firstWhere((p) => p.name == '广东省');
    final gz = gd.cities.firstWhere((c) => c.name == '广州市');
    final baiyun = gz.districts.firstWhere((d) => d.name == '白云区');
    expect(baiyun.latitude, closeTo(23.1643, 0.01));
    expect(baiyun.longitude, closeTo(113.2794, 0.01));

    // Confirm no bogus zero coordinates exist anywhere in the bundled dataset.
    for (final p in provinces) {
      for (final c in p.cities) {
        for (final d in c.districts) {
          expect(d.latitude, inInclusiveRange(15.0, 55.0));
          expect(d.longitude, inInclusiveRange(70.0, 140.0));
        }
      }
    }
  });
}
