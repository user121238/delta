import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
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
}
