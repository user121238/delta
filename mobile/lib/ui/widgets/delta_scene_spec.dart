import 'package:flutter/foundation.dart';
import '../../models/delta_models.dart';

/// Calendar season resolved purely from the selected date (not current clock).
enum DeltaSceneSeason {
  spring, // 3-5
  summer, // 6-8
  autumn, // 9-11
  winter, // 12-2
}

/// Natural light phase resolved purely from local clock time.
enum DeltaSceneLight {
  morning, // 06:00 - 10:59
  day, // 11:00 - 16:59
  dusk, // 17:00 - 19:59
  night, // 20:00 - 05:59
}

/// Atmospheric weather condition rendered by scenic painters.
/// Note: cold temperatures do NOT imply snow, and winter ground snow does NOT
/// imply active falling snow.
enum DeltaSceneWeather {
  clear,
  cloudy,
  rain,
  snow,
}

/// Xiao Li (小栗) character pose resolved strictly in priority order:
/// 1. sleep (22:00 - 05:59)
/// 2. breakfast (06:00 - 09:59)
/// 3. cycling (other hours when confirmed workout exists on selectedDate)
/// 4. tea (14:00 - 17:59 when no workout)
/// 5. companion (default resting companion pose)
enum XiaoLiPose {
  sleep,
  breakfast,
  cycling,
  tea,
  companion,
}

/// WMO weather codes representing explicit snowfall.
const Set<int> kExplicitSnowWmoCodes = {71, 73, 75, 77, 85, 86};

@immutable
class DeltaSceneSpec {
  final String selectedDate;
  final DeltaSceneSeason season;
  final DeltaSceneLight light;
  final DeltaSceneWeather weather;
  final XiaoLiPose pose;
  final bool isDark;
  final bool hasConfirmedWorkout;

  const DeltaSceneSpec({
    required this.selectedDate,
    required this.season,
    required this.light,
    required this.weather,
    required this.pose,
    required this.isDark,
    this.hasConfirmedWorkout = false,
  });

  /// Semantic key governing one-shot micro-animation replays (ignores scroll,
  /// keyboard, and unrelated widget rebuilds).
  String get animationKey =>
      '${season.name}|${light.name}|${weather.name}|${pose.name}|$isDark';

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is DeltaSceneSpec &&
        other.selectedDate == selectedDate &&
        other.season == season &&
        other.light == light &&
        other.weather == weather &&
        other.pose == pose &&
        other.isDark == isDark &&
        other.hasConfirmedWorkout == hasConfirmedWorkout;
  }

  @override
  int get hashCode => Object.hash(
        selectedDate,
        season,
        light,
        weather,
        pose,
        isDark,
        hasConfirmedWorkout,
      );

  @override
  String toString() =>
      'DeltaSceneSpec(date=$selectedDate, season=${season.name}, light=${light.name}, weather=${weather.name}, pose=${pose.name}, isDark=$isDark, workout=$hasConfirmedWorkout)';
}

/// Resolves season strictly from [isoDate] (`YYYY-MM-DD`).
DeltaSceneSeason resolveDeltaSeason(String isoDate) {
  final parsed = DateTime.tryParse(isoDate);
  final month = parsed?.month ?? 6;
  return switch (month) {
    3 || 4 || 5 => DeltaSceneSeason.spring,
    6 || 7 || 8 => DeltaSceneSeason.summer,
    9 || 10 || 11 => DeltaSceneSeason.autumn,
    _ => DeltaSceneSeason.winter,
  };
}

/// Resolves ambient sky lighting phase strictly from local [now].
DeltaSceneLight resolveDeltaLight(DateTime now) {
  final hour = now.hour;
  if (hour >= 6 && hour < 11) return DeltaSceneLight.morning;
  if (hour >= 11 && hour < 17) return DeltaSceneLight.day;
  if (hour >= 17 && hour < 20) return DeltaSceneLight.dusk;
  return DeltaSceneLight.night;
}

/// Resolves scenic weather strictly from the selected date's [DailyWeather].
/// - Missing weather -> [DeltaSceneWeather.clear] (never draws precipitation).
/// - Manual weather -> honors user-selected `condition` directly.
/// - Automatic weather -> checks explicit snow WMO codes first, then `condition`.
/// - `cold` never triggers snow.
DeltaSceneWeather resolveDeltaWeather(DailyWeather? weather) {
  if (weather == null) return DeltaSceneWeather.clear;
  if (!weather.isManual &&
      weather.wmoCode != null &&
      kExplicitSnowWmoCodes.contains(weather.wmoCode)) {
    return DeltaSceneWeather.snow;
  }
  return switch (weather.condition) {
    WeatherConditions.rain => DeltaSceneWeather.rain,
    WeatherConditions.cloudy => DeltaSceneWeather.cloudy,
    _ => DeltaSceneWeather.clear,
  };
}

/// Resolves Xiao Li's action pose strictly following U6-A priority order.
XiaoLiPose resolveXiaoLiPose({
  required DateTime now,
  required bool hasConfirmedWorkout,
}) {
  final hour = now.hour;
  if (hour >= 22 || hour < 6) return XiaoLiPose.sleep;
  if (hour >= 6 && hour < 10) return XiaoLiPose.breakfast;
  if (hasConfirmedWorkout) return XiaoLiPose.cycling;
  if (hour >= 14 && hour < 18) return XiaoLiPose.tea;
  return XiaoLiPose.companion;
}

/// Unified pure resolver shared by Full `HeroBand` and Lite `LiteTodayPage`.
/// - [selectedDate] determines season, weather, and confirmed workout.
/// - [now] (injectable local clock) determines light phase and Xiao Li schedule.
/// - [isDark] controls UI appearance styling only.
DeltaSceneSpec resolveDeltaSceneSpec({
  required String selectedDate,
  required DateTime now,
  required bool isDark,
  DailyWeather? weather,
  bool hasConfirmedWorkout = false,
}) {
  final scopedWeather =
      (weather != null && weather.date == selectedDate) ? weather : null;
  return DeltaSceneSpec(
    selectedDate: selectedDate,
    season: resolveDeltaSeason(selectedDate),
    light: resolveDeltaLight(now),
    weather: resolveDeltaWeather(scopedWeather),
    pose: resolveXiaoLiPose(
      now: now,
      hasConfirmedWorkout: hasConfirmedWorkout,
    ),
    isDark: isDark,
    hasConfirmedWorkout: hasConfirmedWorkout,
  );
}
