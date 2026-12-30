import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../models/delta_models.dart';
import 'delta_scene_spec.dart';
import 'delta_theme.dart';

export 'delta_scene_spec.dart';

/// Deterministic PRNG matching `rng(seed)` in `docs/delta-2-dual.html`.
class _SceneRng {
  int _seed;
  _SceneRng(this._seed);

  double next() {
    _seed = (_seed * 16807) % 2147483647;
    return (_seed - 1) / 2147483646.0;
  }
}

/// High-contrast surface & ink tokens layered over the dual-theme hero scenes,
/// aligned with `docs/delta-2-dual.html` (`--heroInk`, `--heroSub`, `--glass`, `--edge`).
@immutable
class DeltaSceneTokens {
  final bool isDark;
  final Color heroInk;
  final Color heroSub;
  final Color heroDigitColor;
  final Color flameColor;
  final Color glassBg;
  final Color glassBorder;
  final Color glassDivider;
  final Color numberBubbleBg;
  final Color numberBubbleBorder;
  final Color numberBubbleShadow;
  final Color headerChipBg;
  final Color headerChipBorder;

  const DeltaSceneTokens({
    this.isDark = false,
    required this.heroInk,
    required this.heroSub,
    required this.heroDigitColor,
    required this.flameColor,
    required this.glassBg,
    required this.glassBorder,
    required this.glassDivider,
    required this.numberBubbleBg,
    required this.numberBubbleBorder,
    required this.numberBubbleShadow,
    required this.headerChipBg,
    required this.headerChipBorder,
  });

  static DeltaSceneTokens of(
    DeltaPalette palette, {
    bool isNightScene = false,
  }) {
    final isChestnut = palette.style == DeltaThemeStyle.chestnut;
    final useDark = palette.isDark || isNightScene;
    if (isChestnut) {
      if (useDark) {
        return const DeltaSceneTokens(
          isDark: true,
          heroInk: Color(0xFFFFF2D6),
          heroSub: Color(0xFFF7D9B6),
          heroDigitColor: Color(0xFFFFC487),
          flameColor: Color(0xFFFFAD65),
          glassBg: Color(0x8A402D35),
          glassBorder: Color(0x66F4D6BA),
          glassDivider: Color(0x47F7D9B6),
          numberBubbleBg: Color(0x8C3D2A2F),
          numberBubbleBorder: Color(0x5EF4D6BA),
          numberBubbleShadow: Color(0x2B000000),
          headerChipBg: Color(0x80402D35),
          headerChipBorder: Color(0x5CF4D6BA),
        );
      }
      return const DeltaSceneTokens(
        isDark: false,
        heroInk: Color(0xFF4D301F),
        heroSub: Color(0xFF795130),
        heroDigitColor: Color(0xFF98440D),
        flameColor: Color(0xFFEF8628),
        glassBg: Color(0x9EFFFDF4),
        glassBorder: Color(0xC2FFFFFF),
        glassDivider: Color(0x3D795130),
        numberBubbleBg: Color(0x9CFFFDF6),
        numberBubbleBorder: Color(0xBAFFFFFF),
        numberBubbleShadow: Color(0x14894416),
        headerChipBg: Color(0x94FFFDF4),
        headerChipBorder: Color(0xB8FFFFFF),
      );
    }

    // 山岚 · 浮光
    if (useDark) {
      return const DeltaSceneTokens(
        isDark: true,
        heroInk: Color(0xFFF0F6FF),
        heroSub: Color(0xFFC5DCF5),
        heroDigitColor: Color(0xFFF0F6FF),
        flameColor: Color(0xFF96D7FF),
        glassBg: Color(0x7D132E51),
        glassBorder: Color(0x5ED3E6FF),
        glassDivider: Color(0x42C5DCF5),
        numberBubbleBg: Colors.transparent,
        numberBubbleBorder: Colors.transparent,
        numberBubbleShadow: Colors.transparent,
        headerChipBg: Color(0x75132E51),
        headerChipBorder: Color(0x54D3E6FF),
      );
    }
    return const DeltaSceneTokens(
      isDark: false,
      heroInk: Color(0xFF103156),
      heroSub: Color(0xFF23466A),
      heroDigitColor: Color(0xFF103156),
      flameColor: Color(0xFF1277E5),
      glassBg: Color(0x8CFFFFFF),
      glassBorder: Color(0xB8FFFFFF),
      glassDivider: Color(0x3B23466A),
      numberBubbleBg: Colors.transparent,
      numberBubbleBorder: Colors.transparent,
      numberBubbleShadow: Colors.transparent,
      headerChipBg: Color(0x85FFFFFF),
      headerChipBorder: Color(0xB3FFFFFF),
    );
  }
}

/// Dual-theme scenic illustration layer (山岚四季湖光 / 暖坡小栗四动作).
/// - Backwards-compatible with `DeltaSceneBackdrop(style, isDark, compact, banner)`.
/// - Uses a static base `RepaintBoundary` plus a tiny finite one-shot micro-motion
///   overlay (950 ms, zero infinite loops, zero timers, zero DB/network/clock access
///   inside `paint`). Respects `disableAnimations`, `TickerMode`, `isVisible`, and
///   app lifecycle (never replays catch-up motion on resume).
class DeltaSceneBackdrop extends StatefulWidget {
  final DeltaThemeStyle style;
  final bool isDark;
  final bool compact;
  final bool banner;
  final DeltaSceneSpec? sceneSpec;
  final bool animate;
  final bool isVisible;
  final bool preferVector;

  const DeltaSceneBackdrop({
    super.key,
    required this.style,
    required this.isDark,
    this.compact = false,
    this.banner = false,
    this.sceneSpec,
    this.animate = false,
    this.isVisible = true,
    this.preferVector = false,
  });

  /// Single source of truth for whether the resolved scene image uses a dark
  /// sky (so HeroBand and LiteTodayPage always pick high-contrast light ink).
  static bool usesDarkSceneAsset(
    DeltaThemeStyle style,
    bool isDark,
    DeltaSceneSpec spec,
  ) {
    if (isDark) return true;
    if (style == DeltaThemeStyle.chestnut) {
      return spec.pose == XiaoLiPose.sleep;
    }
    return spec.light == DeltaSceneLight.night ||
        spec.weather == DeltaSceneWeather.snow;
  }

  @override
  State<DeltaSceneBackdrop> createState() => _DeltaSceneBackdropState();
}

class _DeltaSceneBackdropState extends State<DeltaSceneBackdrop>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const Duration _kMotionDuration = Duration(milliseconds: 950);

  late final AnimationController _controller;
  bool _appResumed = true;
  bool _hasTriggeredInitial = false;
  String? _lastAnimKey;
  bool _observingLifecycle = false;

  DeltaSceneSpec get _effectiveSpec =>
      widget.sceneSpec ??
      DeltaSceneSpec(
        selectedDate: '2026-06-15',
        season: DeltaSceneSeason.summer,
        light: widget.isDark ? DeltaSceneLight.night : DeltaSceneLight.day,
        weather: DeltaSceneWeather.clear,
        pose: widget.isDark ? XiaoLiPose.sleep : XiaoLiPose.companion,
        isDark: widget.isDark,
      );

  bool get _canAnimate {
    if (!widget.animate || widget.banner || !widget.isVisible || !_appResumed) {
      return false;
    }
    if (!mounted) return false;
    if (MediaQuery.disableAnimationsOf(context)) return false;
    if (!TickerMode.valuesOf(context).enabled) return false;
    return true;
  }

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: _kMotionDuration,
      value: 1.0,
    );
    _syncLifecycleObserver();
  }

  void _syncLifecycleObserver() {
    final shouldObserve = widget.animate && !widget.banner;
    if (shouldObserve && !_observingLifecycle) {
      WidgetsBinding.instance.addObserver(this);
      _observingLifecycle = true;
    } else if (!shouldObserve && _observingLifecycle) {
      WidgetsBinding.instance.removeObserver(this);
      _observingLifecycle = false;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _maybePlayForCurrentSpec();
  }

  @override
  void didUpdateWidget(covariant DeltaSceneBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncLifecycleObserver();
    if (!widget.isVisible && oldWidget.isVisible) {
      _controller.stop();
      _controller.value = 1.0;
      return;
    }
    if (!widget.animate || widget.banner) {
      _controller.stop();
      _controller.value = 1.0;
      return;
    }
    if (oldWidget.style != widget.style ||
        oldWidget.isDark != widget.isDark ||
        oldWidget.sceneSpec != widget.sceneSpec ||
        (widget.isVisible && !oldWidget.isVisible && !_hasTriggeredInitial)) {
      _maybePlayForCurrentSpec();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _appResumed = true;
      // Do NOT replay catch-up animation when returning from background.
      _controller.value = 1.0;
    } else {
      _appResumed = false;
      _controller.stop();
      _controller.value = 1.0;
    }
  }

  void _maybePlayForCurrentSpec() {
    final spec = _effectiveSpec;
    final key = '${widget.style.code}|${spec.animationKey}';
    if (!_canAnimate) {
      _controller.stop();
      _controller.value = 1.0;
      _lastAnimKey = key;
      return;
    }
    if (_hasTriggeredInitial && _lastAnimKey == key) return;
    _hasTriggeredInitial = true;
    _lastAnimKey = key;
    _controller.forward(from: 0.0);
  }

  @override
  void dispose() {
    if (_observingLifecycle) {
      WidgetsBinding.instance.removeObserver(this);
      _observingLifecycle = false;
    }
    _controller.dispose();
    super.dispose();
  }

  /// Data-driven asset table for all 14 high-craft raster hero scenes (Muse WebP).
  static const Map<String, String> _kSceneAssets = {
    'shanlan_day_light': 'assets/scenes/shanlan_day_light.webp',
    'shanlan_night_dark': 'assets/scenes/shanlan_night_dark.webp',
    'shanlan_morning_light': 'assets/scenes/shanlan_morning_light.webp',
    'shanlan_dusk_light': 'assets/scenes/shanlan_dusk_light.webp',
    'shanlan_spring_light': 'assets/scenes/shanlan_spring_light.webp',
    'shanlan_autumn_light': 'assets/scenes/shanlan_autumn_light.webp',
    'shanlan_winter_light': 'assets/scenes/shanlan_winter_light.webp',
    'shanlan_rain_light': 'assets/scenes/shanlan_rain_light.webp',
    'shanlan_snow_dark': 'assets/scenes/shanlan_snow_dark.webp',
    'chestnut_day_light': 'assets/scenes/chestnut_day_light.webp',
    'chestnut_night_dark': 'assets/scenes/chestnut_night_dark.webp',
    'chestnut_breakfast_light': 'assets/scenes/chestnut_breakfast_light.webp',
    'chestnut_cycling_light': 'assets/scenes/chestnut_cycling_light.webp',
    'chestnut_tea_light': 'assets/scenes/chestnut_tea_light.webp',
  };

  String? _resolveSceneAsset(DeltaSceneSpec spec) {
    if (widget.style == DeltaThemeStyle.chestnut) {
      if (widget.isDark || spec.pose == XiaoLiPose.sleep) {
        return _kSceneAssets['chestnut_night_dark'];
      }
      return _kSceneAssets['chestnut_${spec.pose.name}_light'] ??
          _kSceneAssets['chestnut_day_light'];
    }
    if (spec.weather == DeltaSceneWeather.snow) {
      return _kSceneAssets['shanlan_snow_dark'];
    }
    if (widget.isDark || spec.light == DeltaSceneLight.night) {
      return _kSceneAssets['shanlan_night_dark'];
    }
    if (spec.weather == DeltaSceneWeather.rain) {
      return _kSceneAssets['shanlan_rain_light'];
    }
    if (spec.light == DeltaSceneLight.dusk) {
      return _kSceneAssets['shanlan_dusk_light'];
    }
    if (spec.light == DeltaSceneLight.morning) {
      return _kSceneAssets['shanlan_morning_light'];
    }
    final seasonAsset = _kSceneAssets['shanlan_${spec.season.name}_light'];
    if (seasonAsset != null) return seasonAsset;
    return _kSceneAssets['shanlan_day_light'];
  }

  @override
  Widget build(BuildContext context) {
    final spec = _effectiveSpec;
    final assetPath = widget.preferVector ? null : _resolveSceneAsset(spec);
    final showVectorOverlay = assetPath == null && widget.animate && !widget.banner;
    final vectorFallback = CustomPaint(
      painter: widget.style == DeltaThemeStyle.chestnut
          ? _MeadowXiaoLiPainter(
              isDark: widget.isDark,
              compact: widget.compact,
              banner: widget.banner,
              spec: spec,
            )
          : _MountainLakePainter(
              isDark: widget.isDark,
              compact: widget.compact,
              banner: widget.banner,
              spec: spec,
            ),
      child: const SizedBox.expand(),
    );
    return IgnorePointer(
      child: ExcludeSemantics(
        child: RepaintBoundary(
          key: ValueKey('delta-scene-${widget.style.code}-${widget.isDark ? 'dark' : 'light'}'),
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Independent boundary keeps static landscape/character at 0 repaints during ticks.
              RepaintBoundary(
                child: assetPath != null
                    ? Image.asset(
                        assetPath,
                        fit: BoxFit.cover,
                        alignment: Alignment.centerRight,
                        gaplessPlayback: true,
                        filterQuality: FilterQuality.medium,
                        errorBuilder: (_, _, _) => vectorFallback,
                      )
                    : vectorFallback,
              ),
              if (showVectorOverlay)
                RepaintBoundary(
                  child: AnimatedBuilder(
                    animation: _controller,
                    builder: (_, _) => CustomPaint(
                      painter: _SceneMicroMotionPainter(
                        style: widget.style,
                        isDark: widget.isDark,
                        compact: widget.compact,
                        spec: spec,
                        progress: _controller.value,
                      ),
                      child: const SizedBox.expand(),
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

// ============================================================================
// 1. 山岚 · 浮光 — Layered peaks, true mirrored reflection, 4 seasons & light
// ============================================================================
class _MountainPalette {
  final Color skyTop;
  final Color skyMid;
  final Color skyHorizon;
  final Color farRidge;
  final Color midRidge;
  final Color nearRidge;
  final Color midShore;
  final Color fgShore;
  final Color lakeTop;
  final Color lakeBottom;
  final Color sunColor;
  final Color snowColor;
  final List<Color> foliageColors;

  const _MountainPalette({
    required this.skyTop,
    required this.skyMid,
    required this.skyHorizon,
    required this.farRidge,
    required this.midRidge,
    required this.nearRidge,
    required this.midShore,
    required this.fgShore,
    required this.lakeTop,
    required this.lakeBottom,
    required this.sunColor,
    required this.snowColor,
    required this.foliageColors,
  });

  static _MountainPalette _darkenForUi(
    _MountainPalette p, {
    required DeltaSceneLight light,
  }) {
    // Lower luminance & contrast for Dark UI while preserving distinct natural
    // morning / day / dusk hues (never forcing night sky or moonlight).
    final skyShade = switch (light) {
      DeltaSceneLight.morning => const Color(0xFF1D2C3D),
      DeltaSceneLight.day => const Color(0xFF1A293F),
      DeltaSceneLight.dusk => const Color(0xFF281C33),
      DeltaSceneLight.night => const Color(0xFF101D40),
    };
    Color dimSky(Color c, double t) => Color.lerp(c, skyShade, t)!;
    Color dimLand(Color c, double t) => Color.lerp(c, const Color(0xFF132234), t)!;
    return _MountainPalette(
      skyTop: dimSky(p.skyTop, 0.62),
      skyMid: dimSky(p.skyMid, 0.56),
      skyHorizon: dimSky(p.skyHorizon, 0.48),
      farRidge: dimLand(p.farRidge, 0.46),
      midRidge: dimLand(p.midRidge, 0.42),
      nearRidge: dimLand(p.nearRidge, 0.36),
      midShore: dimLand(p.midShore, 0.34),
      fgShore: dimLand(p.fgShore, 0.30),
      lakeTop: dimSky(p.lakeTop, 0.52),
      lakeBottom: dimLand(p.lakeBottom, 0.44),
      sunColor: Color.lerp(p.sunColor, const Color(0xFFFFD89B), 0.25)!,
      snowColor: Color.lerp(p.snowColor, const Color(0xFFB5CBE2), 0.32)!,
      foliageColors: [
        for (final c in p.foliageColors) Color.lerp(c, const Color(0xFF1C2B3A), 0.36)!,
      ],
    );
  }

  static _MountainPalette resolve({
    required DeltaSceneSeason season,
    required DeltaSceneLight light,
    required DeltaSceneWeather weather,
    required bool isDark,
  }) {
    // Strictly resolve natural palette from `light` (time of day), independent of UI `isDark`.
    if (light == DeltaSceneLight.night) {
      final baseSnow = weather == DeltaSceneWeather.snow
          ? const Color(0xFFEAF5FF)
          : const Color(0xFFB8D1EE);
      return _MountainPalette(
        skyTop: const Color(0xFF101D40),
        skyMid: weather == DeltaSceneWeather.rain
            ? const Color(0xFF233A5A)
            : const Color(0xFF274679),
        skyHorizon: const Color(0xFF6B6994),
        farRidge: const Color(0xFF476396),
        midRidge: const Color(0xFF34517E),
        nearRidge: const Color(0xFF273F66),
        midShore: const Color(0xFF1B3158),
        fgShore: const Color(0xFF10233F),
        lakeTop: const Color(0xFF4A7CA5),
        lakeBottom: const Color(0xFF1E3A61),
        sunColor: const Color(0xFFFFF4CC),
        snowColor: baseSnow,
        foliageColors: switch (season) {
          DeltaSceneSeason.spring => const [Color(0xFF2F5E5B), Color(0xFFB58EA4), Color(0xFF47786E)],
          DeltaSceneSeason.summer => const [Color(0xFF1B3F52), Color(0xFF122C41), Color(0xFF255066)],
          DeltaSceneSeason.autumn => const [Color(0xFF7D4C3B), Color(0xFF9E643C), Color(0xFF8C7242)],
          DeltaSceneSeason.winter => const [Color(0xFF253C5C), Color(0xFFD5E6FA), Color(0xFFBBD2EC)],
        },
      );
    }

    final _MountainPalette natural;
    if (light == DeltaSceneLight.dusk) {
      final isRain = weather == DeltaSceneWeather.rain;
      natural = _MountainPalette(
        skyTop: isRain ? const Color(0xFF7F93AE) : const Color(0xFFA5B4E9),
        skyMid: isRain ? const Color(0xFFA4AFBE) : const Color(0xFFFFC3AC),
        skyHorizon: isRain ? const Color(0xFFC2C8CE) : const Color(0xFFFFE2A8),
        farRidge: const Color(0xFFD39FA5),
        midRidge: const Color(0xFFAA83A3),
        nearRidge: const Color(0xFF7B7299),
        midShore: const Color(0xFF595F89),
        fgShore: const Color(0xFF363F6C),
        lakeTop: isRain ? const Color(0xFF97ABC1) : const Color(0xFFFFCD99),
        lakeBottom: isRain ? const Color(0xFF5A6F8B) : const Color(0xFF7E84B5),
        sunColor: const Color(0xFFFFF4AD),
        snowColor: const Color(0xFFFFF4EA),
        foliageColors: switch (season) {
          DeltaSceneSeason.spring => const [Color(0xFF5A6E7A), Color(0xFFE7B6C0), Color(0xFF7E968E)],
          DeltaSceneSeason.summer => const [Color(0xFF3F5678), Color(0xFF2C3B61), Color(0xFF4E6B8A)],
          DeltaSceneSeason.autumn => const [Color(0xFFC46D48), Color(0xFFE39C52), Color(0xFFA85A4B)],
          DeltaSceneSeason.winter => const [Color(0xFF47537A), Color(0xFFF3ECF2), Color(0xFFDCD5E8)],
        },
      );
    } else if (light == DeltaSceneLight.morning) {
      final isRain = weather == DeltaSceneWeather.rain;
      natural = _MountainPalette(
        skyTop: isRain ? const Color(0xFF96B5C8) : const Color(0xFFAED7FA),
        skyMid: isRain ? const Color(0xFFBFD4DB) : const Color(0xFFE6F0FA),
        skyHorizon: isRain ? const Color(0xFFD4E5E9) : const Color(0xFFFFEBD6),
        farRidge: const Color(0xFFA9CBE8),
        midRidge: const Color(0xFF7CAFD9),
        nearRidge: const Color(0xFF548EC2),
        midShore: const Color(0xFF316DA2),
        fgShore: const Color(0xFF1A4E82),
        lakeTop: const Color(0xFFB3E1F2),
        lakeBottom: const Color(0xFF5DA4D0),
        sunColor: const Color(0xFFFFF8D8),
        snowColor: const Color(0xFFFFFDF8),
        foliageColors: switch (season) {
          DeltaSceneSeason.spring => const [Color(0xFF6AA688), Color(0xFFF7C9D6), Color(0xFF9AC98F)],
          DeltaSceneSeason.summer => const [Color(0xFF266F7E), Color(0xFF144B66), Color(0xFF368A82)],
          DeltaSceneSeason.autumn => const [Color(0xFFD9873E), Color(0xFFEAB24D), Color(0xFFC25D3F)],
          DeltaSceneSeason.winter => const [Color(0xFF406788), Color(0xFFF2F8FF), Color(0xFFD5E5F5)],
        },
      );
    } else {
      // Clear Day / Noon — 4 unmistakable seasonal palettes
      final isRain = weather == DeltaSceneWeather.rain;
      final isSnow = weather == DeltaSceneWeather.snow;
      natural = switch (season) {
        DeltaSceneSeason.spring => _MountainPalette(
            skyTop: isRain ? const Color(0xFFA0BED1) : const Color(0xFFA8DAF3),
            skyMid: isRain ? const Color(0xFFC9DDE0) : const Color(0xFFD9F3F1),
            skyHorizon: isRain ? const Color(0xFFD5E9ED) : const Color(0xFFFFF8E6),
            farRidge: const Color(0xFFA2CFC9),
            midRidge: const Color(0xFF72B5AC),
            nearRidge: const Color(0xFF49918D),
            midShore: const Color(0xFF347A6C),
            fgShore: const Color(0xFF1F5A4F),
            lakeTop: const Color(0xFF9FE1E3),
            lakeBottom: const Color(0xFF45A1A6),
            sunColor: const Color(0xFFFFFBE3),
            snowColor: const Color(0xFFFDFEFE),
            foliageColors: const [
              Color(0xFF7CC083),
              Color(0xFFF8C6D6),
              Color(0xFFAAD892),
            ],
          ),
        DeltaSceneSeason.summer => _MountainPalette(
            skyTop: isRain
                ? const Color(0xFFA0BED1)
                : (isSnow ? const Color(0xFFB9D8F3) : const Color(0xFF91C9FB)),
            skyMid: isRain
                ? const Color(0xFFC9DDE0)
                : (isSnow ? const Color(0xFFDEEDFF) : const Color(0xFFCDE9FF)),
            skyHorizon: isRain
                ? const Color(0xFFD5E9ED)
                : (isSnow ? const Color(0xFFF7FBFF) : const Color(0xFFFFF5DF)),
            farRidge: const Color(0xFF9CCAEB),
            midRidge: const Color(0xFF69AEE5),
            nearRidge: const Color(0xFF3F87CA),
            midShore: const Color(0xFF1E678E),
            fgShore: const Color(0xFF0E456B),
            lakeTop: const Color(0xFF8CD5F0),
            lakeBottom: const Color(0xFF2D8AC4),
            sunColor: const Color(0xFFFFFBE3),
            snowColor: const Color(0xFFFFFDF7),
            foliageColors: const [
              Color(0xFF1E7B64),
              Color(0xFF145C58),
              Color(0xFF2B8D70),
            ],
          ),
        DeltaSceneSeason.autumn => _MountainPalette(
            skyTop: isRain ? const Color(0xFFA0BED1) : const Color(0xFF96C4EF),
            skyMid: isRain ? const Color(0xFFC9DDE0) : const Color(0xFFDCEBF7),
            skyHorizon: isRain ? const Color(0xFFD5E9ED) : const Color(0xFFFFEFC8),
            farRidge: const Color(0xFFADB9CF),
            midRidge: const Color(0xFF8599B8),
            nearRidge: const Color(0xFF607494),
            midShore: const Color(0xFF6E5342),
            fgShore: const Color(0xFF47332A),
            lakeTop: const Color(0xFFBBD7E6),
            lakeBottom: const Color(0xFF5D89AC),
            sunColor: const Color(0xFFFFF3C4),
            snowColor: const Color(0xFFFFFAF0),
            foliageColors: const [
              Color(0xFFE07A33),
              Color(0xFFC64E35),
              Color(0xFFEAB347),
            ],
          ),
        DeltaSceneSeason.winter => _MountainPalette(
            skyTop: isRain
                ? const Color(0xFF9AB4C7)
                : (isSnow ? const Color(0xFFB8D6F0) : const Color(0xFFB3D5F2)),
            skyMid: isRain
                ? const Color(0xFFC2D4DC)
                : (isSnow ? const Color(0xFFDFECFA) : const Color(0xFFE1EFFA)),
            skyHorizon: isRain
                ? const Color(0xFFD7E4E9)
                : (isSnow ? const Color(0xFFF7FBFF) : const Color(0xFFF7FAFF)),
            farRidge: const Color(0xFFB6CCE2),
            midRidge: const Color(0xFF92B2CE),
            nearRidge: const Color(0xFF6D90AE),
            midShore: const Color(0xFF5A7894),
            fgShore: const Color(0xFF39536C),
            lakeTop: const Color(0xFFCFE6F5),
            lakeBottom: const Color(0xFF7CA5C7),
            sunColor: const Color(0xFFFFFDEE),
            snowColor: const Color(0xFFFFFFFF),
            foliageColors: const [
              Color(0xFF4B647A),
              Color(0xFFEDF6FD),
              Color(0xFFD8EAF7),
            ],
          ),
      };
    }

    return isDark ? _darkenForUi(natural, light: light) : natural;
  }
}

class _MountainLakePainter extends CustomPainter {
  final bool isDark;
  final bool compact;
  final bool banner;
  final DeltaSceneSpec spec;

  _MountainLakePainter({
    required this.isDark,
    required this.compact,
    required this.banner,
    required this.spec,
  });

  static List<List<double>> _farPeaks(bool wide) => wide
      ? const [
          [0.0, 198],
          [0.16, 129],
          [0.29, 169],
          [0.38, 126],
          [0.423, 143],
          [0.52, 74],
          [0.567, 112],
          [0.60, 89],
          [0.665, 146],
          [0.70, 124],
          [0.765, 161],
          [0.82, 119],
          [0.857, 138],
          [0.92, 83],
          [1.0, 135],
        ]
      : const [
          [0.0, 162],
          [0.15, 190],
          [0.23, 173],
          [0.31, 182],
          [0.45, 150],
          [0.49, 155],
          [0.603, 102],
          [0.68, 128],
          [0.72, 122],
          [0.84, 158],
          [0.898, 139],
          [1.0, 106],
        ];

  static const _midPeaks = <List<double>>[
    [0.0, 145],
    [0.17, 173],
    [0.27, 164],
    [0.36, 184],
    [0.42, 166],
    [0.46, 179],
    [0.57, 139],
    [0.615, 155],
    [0.68, 151],
    [0.76, 185],
    [0.90, 139],
    [1.0, 121],
  ];

  static const _nearPeaks = <List<double>>[
    [0.0, 166],
    [0.18, 196],
    [0.31, 182],
    [0.43, 196],
    [0.49, 185],
    [0.61, 201],
    [0.68, 182],
    [0.79, 172],
    [0.85, 140],
    [0.91, 158],
    [1.0, 110],
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final p = _MountainPalette.resolve(
      season: spec.season,
      light: spec.light,
      weather: spec.weather,
      isDark: isDark,
    );
    final w = size.width;
    final h = size.height;
    final sy = h / 320.0;
    final wide = w >= 740;
    final r = _SceneRng(592);
    final isRain = spec.weather == DeltaSceneWeather.rain;
    final isSnow = spec.weather == DeltaSceneWeather.snow;
    final isNight = spec.light == DeltaSceneLight.night;
    final isWinter = spec.season == DeltaSceneSeason.winter;
    final lakeTop = 210 * sy;
    final fullRect = Rect.fromLTWH(0, 0, w, h);

    // 1. Sky gradient
    canvas.drawRect(
      fullRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [p.skyTop, p.skyMid, p.skyHorizon],
        ).createShader(fullRect),
    );

    // 2. Stars (night, not raining)
    if (isNight && !isRain && !banner) {
      final count = (w / 9).round().clamp(24, 130);
      final starPaint = Paint();
      for (var i = 0; i < count; i++) {
        final sx = r.next() * w;
        final starY = r.next() * 191 * sy;
        final sr = r.next() * 1.25 + 0.35;
        starPaint.color = Colors.white.withValues(alpha: 0.35 + 0.62 * r.next());
        canvas.drawCircle(Offset(sx, starY), sr, starPaint);
      }
    }

    // 3. Circular sun / crescent moon (hidden when raining)
    final sunX = w * (wide ? 0.72 : (banner ? 0.86 : 0.785));
    final sunY = switch (spec.light) {
          DeltaSceneLight.morning => 136.0,
          DeltaSceneLight.dusk => 152.0,
          DeltaSceneLight.night => 102.0,
          DeltaSceneLight.day => banner ? 82.0 : 112.0,
        } *
        sy;
    final sunR = banner
        ? (compact ? 14.0 : 16.5)
        : (wide ? 33.0 : (compact ? 21.0 : 27.0));
    if (!isRain) {
      if (isNight) {
        _drawMoon(canvas, Offset(sunX, sunY), sunR * 0.90, p.sunColor);
      } else {
        final glowRect =
            Rect.fromCircle(center: Offset(sunX, sunY), radius: sunR * 3.4);
        canvas.drawCircle(
          Offset(sunX, sunY),
          sunR * 3.4,
          Paint()
            ..shader = RadialGradient(
              colors: [
                p.sunColor.withValues(alpha: isSnow ? 0.45 : 0.82),
                p.sunColor.withValues(alpha: 0.0),
              ],
            ).createShader(glowRect),
        );
        canvas.drawCircle(Offset(sunX, sunY), sunR, Paint()..color = p.sunColor);
      }
    }

    // 4. Clouds (stormier in rain/snow/cloudy)
    final cloudCount = (isRain || isSnow || spec.weather == DeltaSceneWeather.cloudy)
        ? (banner ? 4 : 7)
        : (banner ? 2 : 4);
    final cloudColor = isRain
        ? const Color(0xFF6A88A0).withValues(alpha: isNight ? 0.25 : 0.30)
        : Colors.white.withValues(alpha: isNight ? 0.14 : 0.52);
    final cloudPaint = Paint()..color = cloudColor;
    for (var i = 0; i < cloudCount; i++) {
      final cx = w * (0.14 + ((i * 29) % 86) * 0.01);
      final cy = (58 + ((i * 37) % 82)) * sy;
      final s = (0.65 + r.next() * 0.65) * (isRain ? 1.2 : 1.0);
      final path = Path()
        ..moveTo(cx - 58 * s, cy)
        ..quadraticBezierTo(cx - 24 * s, cy - 8 * s, cx - 8 * s, cy - 5 * s)
        ..quadraticBezierTo(cx + 8 * s, cy - 13 * s, cx + 30 * s, cy - 7 * s)
        ..lineTo(cx + 68 * s, cy)
        ..close();
      canvas.drawPath(path, cloudPaint);
    }

    // 5. Far mountain ridge + snowcaps + shaded right facets
    final peaks = _farPeaks(wide);
    final farPath = _buildRidgePath(w, sy, lakeTop, peaks, 6.5, r);
    canvas.drawPath(farPath, Paint()..color = p.farRidge);

    final snowAlpha = (isWinter || isSnow) ? (isNight ? 0.88 : 1.0) : (isNight ? 0.66 : 0.86);
    for (var i = 1; i < peaks.length - 1; i++) {
      final px = peaks[i][0];
      final py = peaks[i][1];
      if (py > 143 || peaks[i - 1][1] < py || peaks[i + 1][1] < py) continue;
      final lx = peaks[i - 1][0];
      final ly = peaks[i - 1][1];
      final ux = peaks[i + 1][0];
      final uy = peaks[i + 1][1];
      final spanW = (ux - lx) * w * 0.46;
      final spanH = math.min(44.0, math.min(ly, uy) - py);
      final ox = px * w;
      final oy = py * sy;

      canvas.drawPath(
        Path()
          ..moveTo(ox, oy)
          ..lineTo(ux * w, uy * sy)
          ..lineTo(ox + spanW * 0.25, (py + spanH * 1.65) * sy)
          ..close(),
        Paint()..color = p.midRidge.withValues(alpha: 0.72),
      );
      final capFactor = (isWinter || isSnow) ? 0.88 : 0.68;
      canvas.drawPath(
        Path()
          ..moveTo(ox, oy)
          ..lineTo(ox + (lx - px) * w * capFactor, (py + (ly - py) * capFactor) * sy)
          ..lineTo(ox - spanW * 0.16, (py + spanH * 0.48) * sy)
          ..lineTo(ox, (py + 9) * sy)
          ..lineTo(ox + spanW * 0.16, (py + spanH * 0.34) * sy)
          ..lineTo(ox + (ux - px) * w * capFactor, (py + (uy - py) * capFactor) * sy)
          ..close(),
        Paint()..color = p.snowColor.withValues(alpha: snowAlpha),
      );
    }

    // 6. Mid & near ridges
    final midPath = _buildRidgePath(w, sy, lakeTop, _midPeaks, 5.5, r);
    canvas.drawPath(midPath, Paint()..color = p.midRidge);

    // Spring valley mist band weaving between mid and near ridges
    if (spec.season == DeltaSceneSeason.spring && !banner) {
      final mistBand = Rect.fromLTWH(0, 146 * sy, w, 46 * sy);
      canvas.drawRect(
        mistBand,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.white.withValues(alpha: 0.0),
              Colors.white.withValues(alpha: isNight ? 0.14 : 0.42),
              Colors.white.withValues(alpha: 0.0),
            ],
          ).createShader(mistBand),
      );
    }

    final nearPath = _buildRidgePath(w, sy, lakeTop, _nearPeaks, 4.0, r);
    canvas.drawPath(nearPath, Paint()..color = p.nearRidge);

    // 7. Flanking shorelines
    final shorePath = Path()
      ..moveTo(0, 184 * sy)
      ..quadraticBezierTo(w * 0.20, 196 * sy, w * 0.32, 193 * sy)
      ..quadraticBezierTo(w * 0.48, 190 * sy, w * 0.63, lakeTop + 1)
      ..lineTo(0, lakeTop + 1)
      ..close()
      ..moveTo(w, 150 * sy)
      ..quadraticBezierTo(w * 0.92, 153 * sy, w * 0.84, 188 * sy)
      ..quadraticBezierTo(w * 0.76, 212 * sy, w * 0.66, lakeTop + 1)
      ..lineTo(w, lakeTop + 1)
      ..close();
    canvas.drawPath(shorePath, Paint()..color = p.midShore);

    // 8. Lake surface + TRUE MIRRORED RIDGE REFLECTION (clipped & faded!)
    final lakeRect = Rect.fromLTWH(0, lakeTop, w, h - lakeTop);
    canvas.drawRect(
      lakeRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [p.lakeTop, p.lakeBottom],
        ).createShader(lakeRect),
    );

    canvas.save();
    canvas.clipRect(lakeRect);

    // Flipped mountain ridge reflection anchored strictly on `lakeTop` waterline pivot
    canvas.save();
    canvas.translate(0, lakeTop);
    canvas.scale(1.0, -0.56);
    canvas.translate(0, -lakeTop);
    canvas.drawPath(farPath, Paint()..color = p.farRidge.withValues(alpha: 0.36));
    canvas.drawPath(midPath, Paint()..color = p.midRidge.withValues(alpha: 0.42));
    canvas.drawPath(nearPath, Paint()..color = p.nearRidge.withValues(alpha: 0.48));
    canvas.restore();

    // Vertical fade-out wash over mirrored ridge so reflection dissolves cleanly
    canvas.drawRect(
      lakeRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0.0, 0.55, 1.0],
          colors: [
            p.lakeTop.withValues(alpha: 0.08),
            p.lakeBottom.withValues(alpha: 0.45),
            p.lakeBottom.withValues(alpha: 0.85),
          ],
        ).createShader(lakeRect),
    );

    // Horizontal ripple cuts
    final rippleCount = banner ? 24 : (w / 6).round().clamp(36, 130);
    final ripplePaint = Paint()..style = PaintingStyle.stroke;
    for (var i = 0; i < rippleCount; i++) {
      final rx = r.next() * w;
      final ry = (213 + r.next() * 102) * sy;
      final rw = r.next() * 38 + 5;
      final alpha = (0.12 + r.next() * 0.40).clamp(0.0, 1.0);
      ripplePaint
        ..color = (i % 5 == 0 ? p.nearRidge : Colors.white).withValues(alpha: alpha)
        ..strokeWidth = (0.5 + r.next() * 1.3) * math.min(1.15, sy);
      canvas.drawLine(Offset(rx, ry), Offset(rx + rw, ry), ripplePaint);
    }

    // Sun/moon shimmer reflection column strictly tied to sunX & inside lake!
    if (!isRain) {
      final shimmerColor = (isNight ? const Color(0xFFD6E8FF) : p.sunColor)
          .withValues(alpha: isNight ? 0.28 : 0.46);
      final shimmerPaint = Paint()..color = shimmerColor;
      for (var i = 0; i < 6; i++) {
        final syLine = lakeTop + (8 + i * 14) * sy;
        final halfW = (28 - i * 2.5) * (wide ? 1.2 : 0.9);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset(sunX, syLine),
              width: halfW * 2,
              height: 2.2,
            ),
            const Radius.circular(99),
          ),
          shimmerPaint,
        );
      }
    }
    canvas.restore(); // end lakeRect clip

    if (!banner) {
      // 9. Right shoreline banks + SEASON-SPECIFIC TREE MORPHOLOGY
      _drawSeasonalBanksAndTrees(canvas, w, h, sy, wide, r, p, isWinter, isSnow, isNight);

      // 10. Sailboat (positioned cleanly on open water above the frosted budget strip)
      if (!isRain && !(isWinter && isSnow)) {
        final boatX = w * (wide ? 0.62 : 0.635);
        final boatY = 222 * sy;
        final bs = (wide ? 0.96 : 0.68) * math.min(1.12, sy);
        canvas.save();
        canvas.translate(boatX, boatY);
        canvas.scale(bs);
        canvas.drawPath(
          Path()
            ..moveTo(-13, 0)
            ..lineTo(13, 0)
            ..lineTo(9, 4)
            ..lineTo(-9, 4)
            ..close(),
          Paint()..color = p.fgShore,
        );
        canvas.drawPath(
          Path()
            ..moveTo(0, -22)
            ..lineTo(0, -2)
            ..lineTo(-10, -2)
            ..close()
            ..moveTo(2, -18)
            ..lineTo(2, -2)
            ..lineTo(11, -2)
            ..close(),
          Paint()..color = const Color(0xFFFFF8E5),
        );
        final wakePaint = Paint()
          ..color = Colors.white.withValues(alpha: 0.72)
          ..strokeWidth = 1.4
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(const Offset(-18, 7), const Offset(18, 7), wakePaint);
        canvas.drawLine(const Offset(-4, 11), const Offset(9, 11), wakePaint);
        canvas.restore();
      }

      // 11. Distant birds (hidden in rain)
      if (!isRain) {
        final birdPaint = Paint()
          ..color = isNight ? const Color(0xFFD2E2FF) : p.midShore
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round;
        final bx = w * (wide ? 0.54 : 0.585);
        final by = 78 * sy;
        final birds = Path()
          ..moveTo(bx, by)
          ..quadraticBezierTo(bx + 7, by - 2, bx + 12, by + 4)
          ..quadraticBezierTo(bx + 15, by - 4, bx + 24, by - 4)
          ..moveTo(bx + 31, by - 14)
          ..quadraticBezierTo(bx + 35, by - 15, bx + 39, by - 11)
          ..quadraticBezierTo(bx + 43, by - 18, bx + 49, by - 17)
          ..moveTo(bx + 47, by + 6)
          ..quadraticBezierTo(bx + 52, by + 4, bx + 56, by + 9)
          ..quadraticBezierTo(bx + 58, by + 3, bx + 63, by + 3);
        canvas.drawPath(birds, birdPaint);
      }

      // 12. Explicit precipitation (ONLY when weather == rain or snow!)
      if (isRain) {
        _drawRain(canvas, w, h, sy, r, isNight);
      } else if (isSnow) {
        _drawSnowflakes(canvas, w, h, sy, r);
      }
    }

    // 13. Left-side soft mist wash preserving hero numeral contrast
    final mistWidth = w * (wide ? 0.58 : 0.70);
    final mistRect = Rect.fromLTWH(0, 0, mistWidth, h);
    canvas.drawRect(
      mistRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            p.skyMid.withValues(alpha: wide ? 0.90 : 0.84),
            p.skyMid.withValues(alpha: isNight ? 0.30 : 0.24),
            p.skyMid.withValues(alpha: 0.0),
          ],
          stops: const [0.0, 0.55, 1.0],
        ).createShader(mistRect),
    );
  }

  void _drawSeasonalBanksAndTrees(
    Canvas canvas,
    double w,
    double h,
    double sy,
    bool wide,
    _SceneRng r,
    _MountainPalette p,
    bool isWinter,
    bool isSnow,
    bool isNight,
  ) {
    final midBank = Path()
      ..moveTo(w * 0.72, 240 * sy)
      ..quadraticBezierTo(w * 0.88, 221 * sy, w, 158 * sy)
      ..lineTo(w, 260 * sy)
      ..close();
    canvas.drawPath(midBank, Paint()..color = p.midShore);

    final fgBank = Path()
      ..moveTo(w * 0.765, 284 * sy)
      ..quadraticBezierTo(w * 0.90, 242 * sy, w, 200 * sy)
      ..lineTo(w, h)
      ..lineTo(w * 0.60, h)
      ..close();

    switch (spec.season) {
      case DeltaSceneSeason.spring:
        // Tender green sparse conifers + pale pink cherry blossom dot clusters!
        final tenderPaint = Paint()..color = p.foliageColors[0];
        final blossomPaint = Paint()..color = p.foliageColors[1];
        final sproutPaint = Paint()..color = p.foliageColors[2];
        for (var i = 0; i < 48; i++) {
          final u = r.next();
          final px = w * (0.76 + 0.24 * u);
          final py = (238 - 66 * u + 4 * math.sin(u * 8)) * sy;
          final ph = (9 + r.next() * 18 + u * 16) * sy;
          _drawPine(canvas, px, py, ph, i % 3 == 0 ? sproutPaint : tenderPaint);
        }
        canvas.drawPath(fgBank, Paint()..color = p.fgShore);
        for (var i = 0; i < 24; i++) {
          final u = r.next();
          final px = w * (0.835 + 0.165 * u);
          final py = (274 - 66 * u + 5 * math.sin(u * 7)) * sy;
          final trH = (22 + r.next() * 34) * sy;
          _drawBlossomTree(canvas, px, py, trH, p.fgShore, blossomPaint, r);
        }
      case DeltaSceneSeason.summer:
        // Lush dense emerald multi-tier conifer canopy + full shoreline bushes!
        final midPine = Paint()..color = p.foliageColors[0];
        for (var i = 0; i < 88; i++) {
          final u = r.next();
          final px = w * (0.75 + 0.25 * u);
          final py = (238 - 68 * u + 4 * math.sin(u * 8)) * sy;
          final ph = (8 + r.next() * 18 + u * 20) * sy;
          _drawPine(canvas, px, py, ph, midPine);
        }
        canvas.drawPath(fgBank, Paint()..color = p.fgShore);
        final fgPine = Paint()..color = p.foliageColors[1];
        for (var i = 0; i < 56; i++) {
          final u = r.next();
          final px = w * (0.79 + 0.22 * u);
          final py = (280 - 71 * u + 6 * math.sin(u * 7)) * sy;
          final ph = (15 + r.next() * 26 + u * r.next() * 58) * sy;
          _drawPine(canvas, px, py, ph, fgPine);
        }
        // Rounded summer shrubs along shore edge
        final bushPaint = Paint()..color = p.foliageColors[2];
        for (var i = 0; i < 10; i++) {
          final bx = w * (0.74 + i * 0.026);
          final by = (282 - i * 6.5) * sy;
          canvas.drawCircle(Offset(bx, by), (7 + (i % 3) * 2.5) * sy, bushPaint);
        }
      case DeltaSceneSeason.autumn:
        // Sparse slender deciduous trees with warm amber/orange/gold canopies + fallen leaves!
        for (var i = 0; i < 34; i++) {
          final u = r.next();
          final px = w * (0.76 + 0.24 * u);
          final py = (238 - 66 * u + 4 * math.sin(u * 8)) * sy;
          final ph = (11 + r.next() * 18 + u * 18) * sy;
          final leafColor = p.foliageColors[i % p.foliageColors.length];
          _drawAutumnTree(canvas, px, py, ph, p.midShore, leafColor, r);
        }
        canvas.drawPath(fgBank, Paint()..color = p.fgShore);
        for (var i = 0; i < 20; i++) {
          final u = r.next();
          final px = w * (0.84 + 0.16 * u);
          final py = (276 - 66 * u + 5 * math.sin(u * 7)) * sy;
          final ph = (20 + r.next() * 34 + u * 18) * sy;
          final leafColor = p.foliageColors[i % p.foliageColors.length];
          _drawAutumnTree(canvas, px, py, ph, p.fgShore, leafColor, r);
        }
        // Scattered fallen golden leaves on shore
        for (var i = 0; i < 18; i++) {
          final lx = w * (0.66 + r.next() * 0.32);
          final ly = (284 + r.next() * 30) * sy;
          canvas.drawOval(
            Rect.fromCenter(center: Offset(lx, ly), width: 5.5, height: 2.6),
            Paint()..color = p.foliageColors[i % p.foliageColors.length].withValues(alpha: 0.85),
          );
        }
      case DeltaSceneSeason.winter:
        // Bare branching deciduous winter trees + white snow-capped pine boughs & snowbank!
        final branchColor = p.foliageColors[0];
        final snowCapPaint = Paint()..color = p.foliageColors[1];
        for (var i = 0; i < 42; i++) {
          final u = r.next();
          final px = w * (0.76 + 0.24 * u);
          final py = (238 - 66 * u + 4 * math.sin(u * 8)) * sy;
          final ph = (10 + r.next() * 18 + u * 18) * sy;
          if (i % 3 == 0) {
            _drawBareWinterTree(canvas, px, py, ph * 1.15, branchColor);
          } else {
            _drawPine(canvas, px, py, ph, Paint()..color = p.midShore);
            _drawPineSnowCap(canvas, px, py, ph, snowCapPaint);
          }
        }
        canvas.drawPath(fgBank, Paint()..color = p.fgShore);
        // Sweeping white snowdrift crust along foreground shoreline
        canvas.drawPath(
          Path()
            ..moveTo(w * 0.765, 284 * sy)
            ..quadraticBezierTo(w * 0.90, 242 * sy, w, 200 * sy)
            ..lineTo(w, 212 * sy)
            ..quadraticBezierTo(w * 0.90, 254 * sy, w * 0.74, 294 * sy)
            ..close(),
          Paint()..color = p.foliageColors[1].withValues(alpha: isNight ? 0.78 : 0.95),
        );
        for (var i = 0; i < 16; i++) {
          final u = r.next();
          final px = w * (0.81 + 0.19 * u);
          final py = (278 - 66 * u + 5 * math.sin(u * 7)) * sy;
          final ph = (24 + r.next() * 38) * sy;
          _drawBareWinterTree(canvas, px, py, ph, branchColor);
        }
    }

    if (isSnow && !isWinter) {
      // Extra snow crust when snow weather occurs outside winter
      canvas.drawPath(
        Path()
          ..moveTo(w * 0.77, 284 * sy)
          ..quadraticBezierTo(w * 0.90, 242 * sy, w, 202 * sy)
          ..lineTo(w, 210 * sy)
          ..quadraticBezierTo(w * 0.90, 250 * sy, w * 0.75, 292 * sy)
          ..close(),
        Paint()..color = Colors.white.withValues(alpha: 0.85),
      );
    }

    // Wide-screen left shoreline expansion
    if (wide) {
      final leftBank = Path()
        ..moveTo(0, 199 * sy)
        ..quadraticBezierTo(w * 0.35, 231 * sy, w * 0.54, h)
        ..lineTo(0, h)
        ..close();
      canvas.drawPath(leftBank, Paint()..color = p.midShore);
      for (var j = 0; j < 20; j++) {
        final u = r.next();
        final px = w * (0.31 + 0.14 * u);
        final py = (265 + u * 27) * sy;
        final ph = (14 + r.next() * 28) * sy;
        if (spec.season == DeltaSceneSeason.winter) {
          _drawBareWinterTree(canvas, px, py, ph, p.foliageColors[0]);
        } else if (spec.season == DeltaSceneSeason.autumn) {
          _drawAutumnTree(
            canvas,
            px,
            py,
            ph,
            p.midShore,
            p.foliageColors[j % p.foliageColors.length],
            r,
          );
        } else {
          _drawPine(canvas, px, py, ph, Paint()..color = p.midShore);
        }
      }
    }
  }

  Path _buildRidgePath(
    double w,
    double sy,
    double bottomY,
    List<List<double>> pairs,
    double rough,
    _SceneRng r,
  ) {
    final path = Path()..moveTo(0, pairs[0][1] * sy);
    for (var i = 1; i < pairs.length; i++) {
      final x0 = pairs[i - 1][0];
      final y0 = pairs[i - 1][1];
      final x1 = pairs[i][0];
      final y1 = pairs[i][1];
      final steps = ((x1 - x0) * w / 9).ceil().clamp(1, 48);
      for (var j = 1; j <= steps; j++) {
        final f = j / steps;
        final jitter = j == steps ? 0.0 : (r.next() - 0.5) * rough;
        path.lineTo((x0 + (x1 - x0) * f) * w, (y0 + (y1 - y0) * f + jitter) * sy);
      }
    }
    path
      ..lineTo(w, bottomY + 1)
      ..lineTo(0, bottomY + 1)
      ..close();
    return path;
  }

  void _drawPine(Canvas canvas, double x, double y, double h, Paint paint) {
    final s = h / 58.0;
    final path = Path()
      ..moveTo(x, y - 58 * s)
      ..lineTo(x - 6 * s, y - 39 * s)
      ..lineTo(x - 3 * s, y - 40 * s)
      ..lineTo(x - 11 * s, y - 26 * s)
      ..lineTo(x - 6 * s, y - 28 * s)
      ..lineTo(x - 15 * s, y - 16 * s)
      ..lineTo(x - 9 * s, y - 17 * s)
      ..lineTo(x - 19 * s, y - 4 * s)
      ..lineTo(x - 2 * s, y - 7 * s)
      ..lineTo(x - 2 * s, y)
      ..lineTo(x + 2 * s, y)
      ..lineTo(x + 2 * s, y - 6 * s)
      ..lineTo(x + 18 * s, y - 4 * s)
      ..lineTo(x + 10 * s, y - 18 * s)
      ..lineTo(x + 15 * s, y - 16 * s)
      ..lineTo(x + 6 * s, y - 29 * s)
      ..lineTo(x + 10 * s, y - 27 * s)
      ..lineTo(x + 3 * s, y - 41 * s)
      ..lineTo(x + 6 * s, y - 39 * s)
      ..close();
    canvas.drawPath(path, paint);
  }

  void _drawPineSnowCap(Canvas canvas, double x, double y, double h, Paint paint) {
    final s = h / 58.0;
    final cap = Path()
      ..moveTo(x, y - 58 * s)
      ..lineTo(x - 7 * s, y - 38 * s)
      ..quadraticBezierTo(x, y - 34 * s, x + 7 * s, y - 38 * s)
      ..close();
    canvas.drawPath(cap, paint);
  }

  void _drawBlossomTree(
    Canvas canvas,
    double x,
    double y,
    double h,
    Color trunkColor,
    Paint blossomPaint,
    _SceneRng r,
  ) {
    final trunk = Paint()
      ..color = trunkColor
      ..strokeWidth = (h * 0.08).clamp(1.4, 3.0)
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(x, y), Offset(x, y - h * 0.58), trunk);
    final crownY = y - h * 0.68;
    final rad = (h * 0.25).clamp(4.0, 12.0);
    canvas.drawCircle(Offset(x, crownY), rad, blossomPaint);
    canvas.drawCircle(Offset(x - rad * 0.72, crownY + rad * 0.25), rad * 0.72, blossomPaint);
    canvas.drawCircle(Offset(x + rad * 0.72, crownY + rad * 0.20), rad * 0.68, blossomPaint);
    canvas.drawCircle(
      Offset(x + (r.next() - 0.5) * rad, crownY - rad * 0.55),
      rad * 0.55,
      Paint()..color = Colors.white.withValues(alpha: 0.78),
    );
  }

  void _drawAutumnTree(
    Canvas canvas,
    double x,
    double y,
    double h,
    Color trunkColor,
    Color leafColor,
    _SceneRng r,
  ) {
    final trunk = Paint()
      ..color = trunkColor
      ..strokeWidth = (h * 0.075).clamp(1.2, 2.8)
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(x, y), Offset(x, y - h * 0.62), trunk);
    final cy = y - h * 0.70;
    final rad = (h * 0.23).clamp(3.8, 11.0);
    final lp = Paint()..color = leafColor;
    canvas.drawOval(
      Rect.fromCenter(center: Offset(x, cy), width: rad * 2.1, height: rad * 1.65),
      lp,
    );
    canvas.drawCircle(Offset(x - rad * 0.65, cy + rad * 0.22), rad * 0.62, lp);
    canvas.drawCircle(
      Offset(x + rad * 0.58, cy + rad * 0.16),
      rad * 0.58,
      Paint()..color = leafColor.withValues(alpha: 0.88),
    );
  }

  void _drawBareWinterTree(
    Canvas canvas,
    double x,
    double y,
    double h,
    Color branchColor,
  ) {
    final p = Paint()
      ..color = branchColor
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = (h * 0.06).clamp(1.1, 2.4);
    final topY = y - h * 0.82;
    canvas.drawPath(
      Path()
        ..moveTo(x, y)
        ..lineTo(x, topY)
        // left forks
        ..moveTo(x, y - h * 0.38)
        ..lineTo(x - h * 0.24, y - h * 0.62)
        ..moveTo(x - h * 0.12, y - h * 0.50)
        ..lineTo(x - h * 0.26, y - h * 0.52)
        // right forks
        ..moveTo(x, y - h * 0.45)
        ..lineTo(x + h * 0.23, y - h * 0.68)
        ..moveTo(x + h * 0.11, y - h * 0.56)
        ..lineTo(x + h * 0.25, y - h * 0.58)
        // crown twig
        ..moveTo(x, y - h * 0.66)
        ..lineTo(x - h * 0.10, y - h * 0.88)
        ..moveTo(x, y - h * 0.66)
        ..lineTo(x + h * 0.11, y - h * 0.86),
      p,
    );
  }

  @override
  bool shouldRepaint(covariant _MountainLakePainter oldDelegate) =>
      oldDelegate.isDark != isDark ||
      oldDelegate.compact != compact ||
      oldDelegate.banner != banner ||
      oldDelegate.spec != spec;
}

// ============================================================================
// 2. 轻迹 · 陪伴 — Refined Xiao Li with 4 distinct poses + weather accessories
// ============================================================================
class _MeadowXiaoLiPainter extends CustomPainter {
  final bool isDark;
  final bool compact;
  final bool banner;
  final DeltaSceneSpec spec;

  _MeadowXiaoLiPainter({
    required this.isDark,
    required this.compact,
    required this.banner,
    required this.spec,
  });

  List<Color> _meadowColors() {
    final isNight = spec.light == DeltaSceneLight.night;
    if (isNight) {
      return const [
        Color(0xFF38324F), // sky top
        Color(0xFF514765), // sky mid
        Color(0xFF75657A), // sky horizon
        Color(0xFF737654), // back hill
        Color(0xFF454E3C), // front hill
      ];
    }

    final List<Color> natural;
    if (spec.weather == DeltaSceneWeather.rain) {
      natural = const [
        Color(0xFFA7BFC9),
        Color(0xFFC8DCDF),
        Color(0xFFDAE8E9),
        Color(0xFFAAC6A0),
        Color(0xFF8AAE88),
      ];
    } else if (spec.weather == DeltaSceneWeather.snow) {
      natural = const [
        Color(0xFFBBD7EE),
        Color(0xFFDFEEFA),
        Color(0xFFF6FAFD),
        Color(0xFFE6F2F9),
        Color(0xFFC5DCEB),
      ];
    } else if (spec.light == DeltaSceneLight.dusk) {
      natural = const [
        Color(0xFFFFAE90),
        Color(0xFFFFD399),
        Color(0xFFFFF1C9),
        Color(0xFFC6B37B),
        Color(0xFFAA9D63),
      ];
    } else if (spec.light == DeltaSceneLight.morning) {
      natural = const [
        Color(0xFFFFE5B4),
        Color(0xFFFFF0C8),
        Color(0xFFFFF9E6),
        Color(0xFFCBE08E),
        Color(0xFF9EC76F),
      ];
    } else {
      natural = const [
        Color(0xFFFFE09D),
        Color(0xFFFFEDBB),
        Color(0xFFFFF7DF),
        Color(0xFFD1DD92),
        Color(0xFFA3C670),
      ];
    }

    if (!isDark) return natural;
    // Lower luminance & contrast in Dark UI while preserving unmistakable
    // morning / day / dusk natural hues (no moonlight or night sky during daytime).
    final skyShade = switch (spec.light) {
      DeltaSceneLight.morning => const Color(0xFF39424E),
      DeltaSceneLight.day => const Color(0xFF3E3B42),
      DeltaSceneLight.dusk => const Color(0xFF472C3D),
      DeltaSceneLight.night => const Color(0xFF38324F),
    };
    const hillShade = Color(0xFF282E26);
    return [
      Color.lerp(natural[0], skyShade, 0.58)!,
      Color.lerp(natural[1], skyShade, 0.52)!,
      Color.lerp(natural[2], skyShade, 0.44)!,
      Color.lerp(natural[3], hillShade, 0.46)!,
      Color.lerp(natural[4], hillShade, 0.42)!,
    ];
  }

  /// Exact bounding box in local coords for proportional right-side placement
  /// (covers crest, wheels, cup/steam, pillow, fork, and scarf tail!).
  static ({double halfW, double halfH, double shadowY, double shadowW})
      _poseMetrics(XiaoLiPose pose) => switch (pose) {
            XiaoLiPose.sleep => (halfW: 108, halfH: 76, shadowY: 42, shadowW: 190),
            XiaoLiPose.breakfast => (halfW: 112, halfH: 94, shadowY: 66, shadowW: 170),
            XiaoLiPose.cycling => (halfW: 118, halfH: 104, shadowY: 74, shadowW: 185),
            XiaoLiPose.tea => (halfW: 104, halfH: 92, shadowY: 60, shadowW: 152),
            XiaoLiPose.companion => (halfW: 94, halfH: 92, shadowY: 60, shadowW: 146),
          };

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final c = _meadowColors();
    final w = size.width;
    final h = size.height;
    final sy = h / 320.0;
    final wide = w >= 750;
    final narrow = w < 350;
    final r = _SceneRng(592);
    final isNight = spec.light == DeltaSceneLight.night;
    final darkSurface = isNight || isDark;
    final isRain = spec.weather == DeltaSceneWeather.rain;
    final isSnow = spec.weather == DeltaSceneWeather.snow;

    final fullRect = Rect.fromLTWH(0, 0, w, h);

    // 1. Sky
    canvas.drawRect(
      fullRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [c[0], c[1], c[2]],
        ).createShader(fullRect),
    );

    // 2. Stars
    if (isNight && !isRain && !banner) {
      final count = (w / 10).round().clamp(20, 100);
      final starPaint = Paint();
      for (var i = 0; i < count; i++) {
        final sx = r.next() * w;
        final starY = r.next() * 185 * sy;
        final sr = r.next() * 1.3 + 0.35;
        starPaint.color = Colors.white.withValues(alpha: 0.35 + 0.6 * r.next());
        canvas.drawCircle(Offset(sx, starY), sr, starPaint);
      }
    }

    // 3. Sun / crescent moon (hidden in rain; dusk sun descends visibly below noon height)
    final isDusk = spec.light == DeltaSceneLight.dusk;
    final sunX = w *
        (banner
            ? 0.88
            : (isNight ? 0.912 : (isDusk ? 0.925 : 0.897)));
    final sunY = (banner
            ? 66.0
            : (isNight
                ? (compact ? 60.0 : 66.0)
                : (isDusk
                    ? (compact ? 104.0 : 122.0)
                    : (compact ? 74.0 : 88.0)))) *
        sy;
    final sunR = banner
        ? (compact ? 13.5 : 15.5)
        : (wide ? 26.0 : (compact ? 19.0 : 23.0));
    if (!isRain) {
      if (isNight) {
        _drawMoon(canvas, Offset(sunX, sunY), sunR * 0.92, const Color(0xFFFFF3CA));
      } else {
        final glowRect = Rect.fromCircle(center: Offset(sunX, sunY), radius: sunR * 3.4);
        canvas.drawCircle(
          Offset(sunX, sunY),
          sunR * 3.4,
          Paint()
            ..shader = RadialGradient(
              colors: [
                const Color(0xFFFFF9C7).withValues(alpha: isSnow ? 0.48 : 0.86),
                const Color(0xFFFFEDC3).withValues(alpha: 0.0),
              ],
            ).createShader(glowRect),
        );
        canvas.drawCircle(
          Offset(sunX, sunY),
          sunR,
          Paint()..color = const Color(0xFFFFBC43),
        );
      }
    }

    // 4. Fluffy clouds
    final cloudPaint = Paint()
      ..color = isRain
          ? const Color(0xFF839BA8).withValues(alpha: darkSurface ? 0.24 : 0.34)
          : Colors.white.withValues(alpha: isNight ? 0.14 : (isDark ? 0.26 : 0.78));
    final cloudCount = isRain ? (banner ? 3 : 6) : (narrow ? 3 : 4);
    for (var i = 0; i < cloudCount; i++) {
      final cx = w * (0.14 + ((i * 29) % 85) * 0.01);
      final cy = (66 + ((i * 41) % 72)) * sy;
      final cs = (0.62 + r.next() * 0.62) * (narrow ? 0.78 : 1.0);
      canvas.save();
      canvas.translate(cx, cy);
      canvas.scale(cs, cs * 0.72);
      canvas.drawPath(
        Path()
          ..moveTo(-38, 3)
          ..cubicTo(-37, -9, -27, -13, -16, -11)
          ..cubicTo(-13, -32, 20, -36, 26, -10)
          ..cubicTo(39, -13, 47, -6, 48, 3)
          ..close(),
        cloudPaint,
      );
      canvas.restore();
    }

    // 5. Rolling hills
    canvas.drawPath(
      Path()
        ..moveTo(0, 196 * sy)
        ..quadraticBezierTo(w * 0.22, 141 * sy, w * 0.44, 201 * sy)
        ..quadraticBezierTo(w * 0.72, 250 * sy, w, 149 * sy)
        ..lineTo(w, h)
        ..lineTo(0, h)
        ..close(),
      Paint()..color = c[3],
    );
    canvas.drawPath(
      Path()
        ..moveTo(0, 193 * sy)
        ..quadraticBezierTo(w * 0.25, 252 * sy, w * 0.52, 211 * sy)
        ..quadraticBezierTo(w * 0.76, 182 * sy, w, 219 * sy)
        ..lineTo(w, h)
        ..lineTo(0, h)
        ..close(),
      Paint()..color = c[4],
    );

    // Precompute Xiao Li placement so foliage naturally clears feet, shadow, and props.
    final effectivePose = banner ? XiaoLiPose.companion : spec.pose;
    final m = _poseMetrics(effectivePose);
    final maxScaleByH = banner ? (h * 0.72) / (m.halfH * 2) : (h * 0.48) / (m.halfH * 2);
    final maxScaleByW = (w * (wide ? 0.36 : 0.42)) / (m.halfW * 2);
    final rawScale = banner
        ? (compact ? 0.46 : 0.56)
        : (wide ? 1.12 : (narrow ? 0.64 : 0.80));
    final scale = math
        .min(rawScale, math.min(maxScaleByH, maxScaleByW))
        .clamp(banner ? 0.34 : 0.44, 1.18);

    final bodyX = (w * (banner ? 0.81 : (wide ? 0.785 : (narrow ? 0.80 : 0.78))))
        .clamp(w * 0.58, w - m.halfW * scale * 0.86);
    final bodyY = banner
        ? (h * 0.58).clamp(m.halfH * scale + 6, h - m.shadowY * scale - 4)
        : ((wide ? 190.0 : 170.0) * sy)
            .clamp(m.halfH * scale + 14, h - m.shadowY * scale - 62 * sy - 10);

    final avoidHalfW = m.shadowW * scale * 0.56 + 10;
    final avoidTop = bodyY + m.shadowY * scale - 22 * scale;
    final avoidBottom = bodyY + m.shadowY * scale + 20 * scale;

    // 6. Daisies / grass tufts / smooth winter snowbank drifts
    if (isSnow) {
      final driftColor = darkSurface ? const Color(0xFFD5E3F2) : const Color(0xFFF3F8FD);
      canvas.drawPath(
        Path()
          ..moveTo(0, 214 * sy)
          ..quadraticBezierTo(w * 0.24, 198 * sy, w * 0.50, 218 * sy)
          ..quadraticBezierTo(w * 0.78, 200 * sy, w, 212 * sy)
          ..lineTo(w, h)
          ..lineTo(0, h)
          ..close(),
        Paint()..color = driftColor.withValues(alpha: darkSurface ? 0.52 : 0.72),
      );
      canvas.drawPath(
        Path()
          ..moveTo(0, 240 * sy)
          ..quadraticBezierTo(w * 0.30, 224 * sy, w * 0.62, 238 * sy)
          ..quadraticBezierTo(w * 0.86, 220 * sy, w, 234 * sy)
          ..lineTo(w, h)
          ..lineTo(0, h)
          ..close(),
        Paint()..color = (darkSurface ? const Color(0xFFE7F0FA) : Colors.white)
            .withValues(alpha: darkSurface ? 0.44 : 0.66),
      );
    } else {
      final foliageCount = narrow ? 8 : (w / 22).round().clamp(12, 42);
      final grassPaint = Paint()
        ..color = darkSurface ? const Color(0xFF394B2E) : const Color(0xFF60924B)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.0
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      final petalPaint = Paint()
        ..color = (darkSurface ? const Color(0xFFFFF3DC) : const Color(0xFFFFF8EA))
            .withValues(alpha: darkSurface ? 0.76 : 0.96);
      final centerPaint = Paint()..color = const Color(0xFFF6AE32);

      for (var i = 0; i < foliageCount; i++) {
        final fx = r.next() * w;
        final fy = (212 + r.next() * 102) * sy;
        final inCharacterFootprint = !banner &&
            fx >= bodyX - avoidHalfW &&
            fx <= bodyX + avoidHalfW &&
            fy >= avoidTop &&
            fy <= avoidBottom;
        // Keep left speech bubble zone, bottom frosted budget strip, and Xiao Li feet clear
        if (inCharacterFootprint ||
            (!banner && (fy > h - 78 * sy || (fx < w * 0.56 && fy > h - 195 * sy)))) {
          continue;
        }
        final fs = (0.44 + r.next() * 0.72) * math.min(1.0, sy * 1.15);
        if (i.isOdd) {
          canvas.save();
          canvas.translate(fx, fy);
          canvas.scale(fs);
          canvas.drawPath(
            Path()
              ..moveTo(-6, -5)
              ..lineTo(0, 3)
              ..lineTo(3, -7),
            grassPaint,
          );
          canvas.restore();
        } else {
          canvas.save();
          canvas.translate(fx, fy);
          canvas.scale(fs);
          canvas.drawCircle(const Offset(-5, 0), 4.5, petalPaint);
          canvas.drawCircle(const Offset(5, 0), 4.5, petalPaint);
          canvas.drawCircle(const Offset(0, 5), 4.5, petalPaint);
          canvas.drawCircle(const Offset(0, -5), 4.5, petalPaint);
          canvas.drawCircle(Offset.zero, 3.5, centerPaint);
          canvas.restore();
        }
      }
    }

    // 7. Precipitation (behind/around character, skipping left numeral safe zone)
    if (!banner) {
      if (isRain) {
        _drawRain(canvas, w, h, sy, r, isNight);
      } else if (isSnow) {
        _drawSnowflakes(canvas, w, h, sy, r);
      }
    }

    // 8. Xiao Li (simplified companion on banners, full expressive poses on Home!)

    // Ground contact shadow
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(bodyX, bodyY + m.shadowY * scale),
        width: m.shadowW * scale,
        height: 15 * scale,
      ),
      Paint()
        ..color = const Color(0xFF53432A).withValues(alpha: darkSurface ? 0.32 : 0.17),
    );

    canvas.save();
    canvas.translate(bodyX, bodyY);
    canvas.scale(scale);
    final drawHat = (isNight || isSnow) && effectivePose != XiaoLiPose.cycling;
    final hatColor = isSnow ? const Color(0xFFEB6952) : const Color(0xFF9D95D8);
    switch (effectivePose) {
      case XiaoLiPose.sleep:
        _drawXiaoLiSleep(canvas, isSnow: isSnow);
      case XiaoLiPose.breakfast:
        _drawXiaoLiBreakfast(canvas, isDark: darkSurface, drawHat: drawHat, hatColor: hatColor);
      case XiaoLiPose.cycling:
        _drawXiaoLiCycling(canvas, isDark: darkSurface, isSnow: isSnow);
      case XiaoLiPose.tea:
        _drawXiaoLiTea(canvas, isDark: darkSurface, drawHat: drawHat, hatColor: hatColor);
      case XiaoLiPose.companion:
        canvas.rotate((isNight ? -3.0 : 3.5) * math.pi / 180.0);
        _drawXiaoLiCompanion(
          canvas,
          isDark: darkSurface,
          drawHat: drawHat,
          hatColor: hatColor,
          showFork: !isSnow,
        );
    }

    // Yellow rain umbrella held aloft during rain (non-sleep, non-banner!)
    if (!banner && isRain && effectivePose != XiaoLiPose.sleep) {
      _drawYellowUmbrella(canvas);
    }
    canvas.restore();
  }

  Paint _stroke([double width = 3.6]) => Paint()
    ..color = const Color(0xFF5A3626)
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  void _fillStroke(Canvas canvas, Path path, Color color, [double sw = 3.6]) {
    canvas.drawPath(path, Paint()..color = color);
    canvas.drawPath(path, _stroke(sw));
  }

  void _drawBaseBody(
    Canvas canvas, {
    required bool showCrest,
    required bool closedEyes,
    Offset eyeShift = Offset.zero,
    bool smileEyes = false,
  }) {
    final s = _stroke();

    // Fanned tail feathers
    _fillStroke(
      canvas,
      Path()
        ..moveTo(48, 7)
        ..quadraticBezierTo(94, -2, 92, 8)
        ..quadraticBezierTo(90, 18, 61, 25)
        ..quadraticBezierTo(90, 28, 82, 34)
        ..quadraticBezierTo(74, 40, 44, 38),
      const Color(0xFF945732),
    );

    // Chubby chestnut body
    final body = Path()
      ..moveTo(-67, 4)
      ..cubicTo(-67, -41, -46, -71, -10, -71)
      ..cubicTo(26, -71, 52, -49, 62, -9)
      ..cubicTo(78, 44, 35, 55, -10, 55)
      ..quadraticBezierTo(-73, 54, -67, 4)
      ..close();
    canvas.drawPath(body, Paint()..color = const Color(0xFFCB8954));

    // Cream face bib & belly
    final belly = Path()
      ..moveTo(-65, -7)
      ..cubicTo(-60, -36, -32, -40, -16, -30)
      ..quadraticBezierTo(10, -42, 35, -22)
      ..quadraticBezierTo(60, -2, 47, 37)
      ..quadraticBezierTo(28, 55, -10, 53)
      ..quadraticBezierTo(-75, 51, -65, -7)
      ..close();
    canvas.drawPath(belly, Paint()..color = const Color(0xFFFFF7DA));
    canvas.drawPath(body, s);

    // Forehead brow mark
    canvas.drawPath(
      Path()
        ..moveTo(-42, -54)
        ..quadraticBezierTo(-18, -39, 10, -57),
      Paint()
        ..color = const Color(0xFF8C4B31)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2
        ..strokeCap = StrokeCap.round,
    );

    // Double crest cowlick tuft
    if (showCrest) {
      _fillStroke(
        canvas,
        Path()
          ..moveTo(-12, -70)
          ..quadraticBezierTo(-26, -82, -21, -87)
          ..quadraticBezierTo(-16, -92, -6, -75)
          ..quadraticBezierTo(6, -95, 14, -87)
          ..quadraticBezierTo(22, -79, 2, -69),
        const Color(0xFFCB8954),
      );
    }

    // Eyes
    final eyeLeft = const Offset(-43, -8) + eyeShift;
    final eyeRight = const Offset(6, -8) + eyeShift;
    if (closedEyes) {
      final lid = Paint()
        ..color = const Color(0xFF432C20)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.6
        ..strokeCap = StrokeCap.round;
      canvas.drawPath(
        Path()
          ..moveTo(eyeLeft.dx - 7, eyeLeft.dy - 1)
          ..quadraticBezierTo(eyeLeft.dx, eyeLeft.dy + 6, eyeLeft.dx + 7, eyeLeft.dy - 1)
          ..moveTo(eyeRight.dx - 7, eyeRight.dy - 1)
          ..quadraticBezierTo(eyeRight.dx, eyeRight.dy + 6, eyeRight.dx + 7, eyeRight.dy - 1),
        lid,
      );
    } else if (smileEyes) {
      final lid = Paint()
        ..color = const Color(0xFF432C20)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.6
        ..strokeCap = StrokeCap.round;
      canvas.drawPath(
        Path()
          ..moveTo(eyeLeft.dx - 7, eyeLeft.dy + 3)
          ..quadraticBezierTo(eyeLeft.dx, eyeLeft.dy - 5, eyeLeft.dx + 7, eyeLeft.dy + 3)
          ..moveTo(eyeRight.dx - 7, eyeRight.dy + 3)
          ..quadraticBezierTo(eyeRight.dx, eyeRight.dy - 5, eyeRight.dx + 7, eyeRight.dy + 3),
        lid,
      );
    } else {
      final eyePaint = Paint()..color = const Color(0xFF432C20);
      canvas.drawOval(Rect.fromCenter(center: eyeLeft, width: 9.6, height: 12.8), eyePaint);
      canvas.drawOval(Rect.fromCenter(center: eyeRight, width: 9.6, height: 12.8), eyePaint);
      canvas.drawCircle(eyeLeft + const Offset(-1, -3), 1.8, Paint()..color = Colors.white);
      canvas.drawCircle(eyeRight + const Offset(-1, -3), 1.8, Paint()..color = Colors.white);
    }

    // Rosy cheeks
    final blushPaint = Paint()..color = const Color(0xFFFFA684);
    canvas.drawOval(Rect.fromCenter(center: const Offset(-51, 3), width: 16, height: 8.6), blushPaint);
    canvas.drawOval(Rect.fromCenter(center: const Offset(14, 3), width: 16, height: 8.6), blushPaint);

    // Golden beak
    final beak = Path()
      ..moveTo(-27, -4)
      ..quadraticBezierTo(-19, -12, -10, -4)
      ..quadraticBezierTo(-18, 9, -27, -4)
      ..close();
    canvas.drawPath(beak, Paint()..color = const Color(0xFFFFB428));
    canvas.drawPath(beak, _stroke(2.4));
  }

  void _drawScarf(Canvas canvas, {bool fluttering = false}) {
    _fillStroke(
      canvas,
      Path()
        ..moveTo(-65, 17)
        ..quadraticBezierTo(-13, 34, 42, 13)
        ..lineTo(39, 27)
        ..quadraticBezierTo(0, 45, -61, 28)
        ..close(),
      const Color(0xFFFF8834),
    );
    if (fluttering) {
      // Dynamic trailing scarf for cycling
      _fillStroke(
        canvas,
        Path()
          ..moveTo(32, 22)
          ..quadraticBezierTo(62, 14, 88, 6)
          ..quadraticBezierTo(96, 12, 86, 22)
          ..quadraticBezierTo(58, 30, 30, 31)
          ..close(),
        const Color(0xFFFF9A3E),
      );
      canvas.drawLine(
        const Offset(68, 13),
        const Offset(75, 22),
        Paint()
          ..color = const Color(0xFFFFF1BE)
          ..strokeWidth = 4.6
          ..strokeCap = StrokeCap.round,
      );
    } else {
      _fillStroke(
        canvas,
        Path()
          ..moveTo(15, 33)
          ..quadraticBezierTo(7, 50, 17, 57)
          ..lineTo(34, 52)
          ..lineTo(23, 31)
          ..close(),
        const Color(0xFFFF9A3E),
      );
      canvas.drawLine(
        const Offset(20, 41),
        const Offset(27, 39),
        Paint()
          ..color = const Color(0xFFFFF1BE)
          ..strokeWidth = 5
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  void _drawCap(Canvas canvas, Color color) {
    _fillStroke(
      canvas,
      Path()
        ..moveTo(-61, -45)
        ..quadraticBezierTo(-41, -118, 29, -82)
        ..lineTo(62, -59)
        ..quadraticBezierTo(39, -69, 31, -52)
        ..close(),
      color,
    );
    canvas.drawPath(
      Path()
        ..moveTo(-58, -42)
        ..quadraticBezierTo(-21, -53, 36, -46),
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 13
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(const Offset(59, -59), 10.5, Paint()..color = Colors.white);
  }

  void _drawYellowUmbrella(Canvas canvas) {
    final handle = Paint()
      ..color = const Color(0xFF6B462A)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.2
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(-28, -28), const Offset(-28, -108), handle);
    _fillStroke(
      canvas,
      Path()
        ..moveTo(-102, -74)
        ..quadraticBezierTo(-82, -124, -28, -124)
        ..quadraticBezierTo(26, -124, 46, -74)
        ..quadraticBezierTo(28, -84, 10, -74)
        ..quadraticBezierTo(-9, -84, -28, -74)
        ..quadraticBezierTo(-47, -84, -66, -74)
        ..quadraticBezierTo(-84, -84, -102, -74)
        ..close(),
      const Color(0xFFFFD75C),
      3.0,
    );
    canvas.drawLine(const Offset(-28, -124), const Offset(-28, -133), handle);
  }

  /// 1. Sleep Pose: curled relaxed body pressed into plump pillow, closed eyes, nightcap!
  void _drawXiaoLiSleep(Canvas canvas, {required bool isSnow}) {
    // Plump soft cloud pillow beneath head & body
    _fillStroke(
      canvas,
      Path()
        ..moveTo(-98, 22)
        ..quadraticBezierTo(-106, -4, -76, -8)
        ..lineTo(54, -4)
        ..quadraticBezierTo(86, 0, 82, 26)
        ..quadraticBezierTo(78, 46, 48, 44)
        ..lineTo(-76, 44)
        ..quadraticBezierTo(-102, 44, -98, 22)
        ..close(),
      const Color(0xFFF2EEFA),
      3.2,
    );
    // Pillow side piping button dimple
    canvas.drawPath(
      Path()
        ..moveTo(-94, 18)
        ..quadraticBezierTo(-78, 26, -68, 20),
      Paint()
        ..color = const Color(0xFFC9C0E0)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round,
    );

    canvas.save();
    canvas.translate(8, -12);
    canvas.rotate(-13 * math.pi / 180.0);
    canvas.scale(0.95, 0.84);
    _drawBaseBody(canvas, showCrest: false, closedEyes: true);
    _drawScarf(canvas);
    // Folded resting wings tucked snug along flank
    _fillStroke(
      canvas,
      Path()
        ..moveTo(46, 6)
        ..quadraticBezierTo(70, 14, 58, 36)
        ..quadraticBezierTo(36, 44, 30, 24)
        ..close(),
      const Color(0xFFB97342),
    );
    _fillStroke(
      canvas,
      Path()
        ..moveTo(-64, 10)
        ..quadraticBezierTo(-74, 28, -50, 34)
        ..quadraticBezierTo(-42, 24, -46, 12)
        ..close(),
      const Color(0xFFB97342),
    );
    _drawCap(canvas, isSnow ? const Color(0xFFEB6952) : const Color(0xFF9D95D8));
    canvas.restore();
  }

  /// 2. Breakfast Pose: upright at wooden breakfast table, wing lifting toast with bite notch!
  void _drawXiaoLiBreakfast(
    Canvas canvas, {
    required bool isDark,
    required bool drawHat,
    required Color hatColor,
  }) {
    // Feet grounded behind table
    canvas.drawPath(
      Path()
        ..moveTo(-4, 43)
        ..lineTo(-5, 62)
        ..lineTo(-14, 62)
        ..moveTo(32, 44)
        ..lineTo(34, 62)
        ..lineTo(44, 62),
      _stroke(),
    );

    canvas.save();
    canvas.translate(20, -2);
    canvas.rotate(2 * math.pi / 180.0);
    _drawBaseBody(canvas, showCrest: !drawHat, closedEyes: false, eyeShift: const Offset(-5, 2));
    _drawScarf(canvas);
    // Right wing resting comfortably
    _fillStroke(
      canvas,
      Path()
        ..moveTo(50, 2)
        ..quadraticBezierTo(76, -12, 72, 10)
        ..quadraticBezierTo(60, 32, 42, 24)
        ..close(),
      const Color(0xFFB97342),
    );
    if (drawHat) _drawCap(canvas, hatColor);
    canvas.restore();

    // Small warm-oak breakfast table cleanly spaced from left speech bubble
    _fillStroke(
      canvas,
      Path()
        ..addRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(-92, 24, 78, 11),
            const Radius.circular(5.5),
          ),
        ),
      const Color(0xFFD99E66),
      2.8,
    );
    canvas.drawLine(const Offset(-82, 35), const Offset(-82, 64), _stroke(3.4));
    canvas.drawLine(const Offset(-24, 35), const Offset(-24, 64), _stroke(3.4));

    // Shallow ceramic plate resting flat on table (distinct from lifted toast!)
    _fillStroke(
      canvas,
      Path()..addOval(const Rect.fromLTWH(-86, 15, 56, 11)),
      const Color(0xFFFFFDF8),
      2.4,
    );

    // Sunny-side-up fried egg flat on plate so it never overlaps the raised toast
    _fillStroke(
      canvas,
      Path()
        ..addOval(const Rect.fromLTWH(-76, 16, 36, 8)),
      const Color(0xFFFFFCF2),
      1.8,
    );
    canvas.drawOval(
      const Rect.fromLTWH(-64, 15, 13, 7),
      Paint()..color = const Color(0xFFFFBA33),
    );

    // Left wing lifting a warm toast slice with clear rounded BITE NOTCH up toward beak!
    canvas.save();
    canvas.translate(-26, -11);
    canvas.rotate(-14 * math.pi / 180.0);
    _fillStroke(
      canvas,
      Path()
        ..moveTo(-26, 20)
        ..lineTo(-26, -12)
        ..quadraticBezierTo(-24, -24, -10, -22)
        ..quadraticBezierTo(-2, -20, 0, -14)
        // crisp rounded bite notch on top-right edge near beak!
        ..quadraticBezierTo(-8, -8, -1, 0)
        ..lineTo(4, 2)
        ..lineTo(4, 20)
        ..close(),
      const Color(0xFFF7CA77),
      2.8,
    );
    // Warm golden crust rim
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(-18, -8, 12, 18), const Radius.circular(3)),
      Paint()..color = const Color(0xFFFFE5A8),
    );
    // Holding wing cupping underside
    _fillStroke(
      canvas,
      Path()
        ..moveTo(4, 10)
        ..quadraticBezierTo(-18, 28, -28, 16)
        ..quadraticBezierTo(-22, 6, 4, 4)
        ..close(),
      const Color(0xFFB97342),
      3.2,
    );
    canvas.restore();
  }

  /// 3. Cycling Pose: dynamic leaning Xiao Li gripping handlebar, 2 spoked wheels grounded!
  void _drawXiaoLiCycling(
    Canvas canvas, {
    required bool isDark,
    required bool isSnow,
  }) {
    final wheelStroke = Paint()
      ..color = isDark ? const Color(0xFFE7ECF5) : const Color(0xFF425468)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5.4;
    final rimStroke = Paint()
      ..color = isDark ? const Color(0xFF9EB4CC) : const Color(0xFFCBD6E2)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;
    final spokePaint = Paint()
      ..color = (isDark ? Colors.white : const Color(0xFF5A6D80)).withValues(alpha: 0.45)
      ..strokeWidth = 1.3;

    void drawWheel(Offset c) {
      canvas.drawCircle(c, 28, wheelStroke);
      canvas.drawCircle(c, 23, rimStroke);
      for (var i = 0; i < 6; i++) {
        final a = i * math.pi / 3;
        canvas.drawLine(
          c,
          Offset(c.dx + math.cos(a) * 23, c.dy + math.sin(a) * 23),
          spokePaint,
        );
      }
      canvas.drawCircle(c, 4.5, Paint()..color = const Color(0xFFFF922F));
    }

    const rearCenter = Offset(52, 42);
    const frontCenter = Offset(-56, 42);
    const crankCenter = Offset(6, 44);
    const seatPostTop = Offset(22, 2);
    const headTubeTop = Offset(-36, -6);

    // Grounded wheels (tires bottom = 42 + 28 + 2.7 ≈ 72.7 matching shadowY 74!)
    drawWheel(rearCenter);
    drawWheel(frontCenter);

    // Vintage mint/coral bike frame
    final framePaint = Paint()
      ..color = const Color(0xFF48A699)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(
      Path()
        ..moveTo(rearCenter.dx, rearCenter.dy)
        ..lineTo(crankCenter.dx, crankCenter.dy)
        ..lineTo(seatPostTop.dx, seatPostTop.dy)
        ..lineTo(rearCenter.dx, rearCenter.dy)
        ..moveTo(crankCenter.dx, crankCenter.dy)
        ..lineTo(headTubeTop.dx, headTubeTop.dy)
        ..lineTo(frontCenter.dx, frontCenter.dy)
        ..moveTo(seatPostTop.dx, seatPostTop.dy)
        ..lineTo(headTubeTop.dx, headTubeTop.dy),
      framePaint,
    );

    // Curved handlebar + stem + dark rubber grip
    final barPaint = Paint()
      ..color = const Color(0xFF5A3626)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.2
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(
      Path()
        ..moveTo(headTubeTop.dx, headTubeTop.dy)
        ..lineTo(-34, -22)
        ..quadraticBezierTo(-24, -26, -16, -18),
      barPaint,
    );
    canvas.drawLine(
      const Offset(-23, -23),
      const Offset(-14, -17),
      Paint()
        ..color = const Color(0xFF2D2420)
        ..strokeWidth = 6.2
        ..strokeCap = StrokeCap.round,
    );
    // Crank arm & visible rear + front pedals!
    canvas.drawLine(crankCenter, const Offset(18, 30), barPaint..strokeWidth = 3.8);
    canvas.drawLine(const Offset(11, 30), const Offset(26, 30), barPaint..strokeWidth = 4.4);
    canvas.drawCircle(crankCenter, 9.5, Paint()..color = const Color(0xFF5A3626));
    canvas.drawCircle(crankCenter, 5.0, Paint()..color = const Color(0xFFDDE5EE));
    canvas.drawLine(crankCenter, const Offset(-4, 58), barPaint..strokeWidth = 4.2);
    canvas.drawLine(const Offset(-14, 58), const Offset(6, 58), barPaint..strokeWidth = 5.0);

    // Xiao Li leaning FORWARD gripping handlebar (lifted slightly so saddle reads clearly!)
    canvas.save();
    canvas.translate(14, -46);
    canvas.rotate(-14 * math.pi / 180.0);
    canvas.scale(0.82);
    // Active pedaling legs (rear & front)
    canvas.drawPath(
      Path()
        ..moveTo(-18, 44)
        ..lineTo(-16, 110)
        ..moveTo(14, 46)
        ..lineTo(4, 92),
      _stroke(3.8),
    );
    _drawBaseBody(
      canvas,
      showCrest: !isSnow,
      closedEyes: false,
      eyeShift: const Offset(-6, -2),
    );
    _drawScarf(canvas, fluttering: true);
    // Left wing extended forward gripping handlebar!
    _fillStroke(
      canvas,
      Path()
        ..moveTo(-48, 8)
        ..quadraticBezierTo(-66, 22, -52, 34)
        ..quadraticBezierTo(-34, 28, -32, 14)
        ..close(),
      const Color(0xFFB97342),
    );
    // Right wing tucked dynamically
    _fillStroke(
      canvas,
      Path()
        ..moveTo(46, 2)
        ..quadraticBezierTo(68, -14, 62, 8)
        ..quadraticBezierTo(48, 28, 34, 20)
        ..close(),
      const Color(0xFFB97342),
    );
    if (isSnow) _drawCap(canvas, const Color(0xFFEB6952));
    canvas.restore();

    // Prominent warm leather saddle visibly supporting Xiao Li above seatpost
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(4, -5, 32, 10), const Radius.circular(5)),
      Paint()..color = const Color(0xFF8C4E2C),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(4, -5, 32, 10), const Radius.circular(5)),
      _stroke(2.0),
    );
  }

  /// 4. Tea Pose: cozy relaxed seated posture, BOTH wings cupping wide ceramic teacup!
  void _drawXiaoLiTea(
    Canvas canvas, {
    required bool isDark,
    required bool drawHat,
    required Color hatColor,
  }) {
    // Grounded cozy seated cushion shadow
    canvas.drawPath(
      Path()
        ..moveTo(-36, 46)
        ..lineTo(-42, 58)
        ..lineTo(-26, 58)
        ..moveTo(30, 46)
        ..lineTo(34, 58)
        ..lineTo(46, 58),
      _stroke(),
    );

    canvas.save();
    canvas.translate(4, 0);
    canvas.scale(0.98, 0.94);
    _drawBaseBody(canvas, showCrest: !drawHat, closedEyes: false, smileEyes: true);
    _drawScarf(canvas);
    if (drawHat) _drawCap(canvas, hatColor);

    // Wide cream ceramic teacup tilted slightly downward so amber tea meniscus shines clearly
    final cupRect = RRect.fromRectAndCorners(
      const Rect.fromLTWH(-38, 16, 52, 31),
      topLeft: const Radius.circular(6),
      topRight: const Radius.circular(6),
      bottomLeft: const Radius.circular(18),
      bottomRight: const Radius.circular(18),
    );
    // Cup handle
    canvas.drawArc(
      const Rect.fromLTWH(8, 22, 18, 17),
      -math.pi / 2,
      math.pi,
      false,
      _stroke(3.6),
    );
    canvas.drawRRect(cupRect, Paint()..color = const Color(0xFFFFFBF0));
    // Sage decorative band
    canvas.drawRect(
      const Rect.fromLTWH(-36, 29, 48, 6.5),
      Paint()..color = const Color(0xFF6BA690),
    );
    canvas.drawRRect(cupRect, _stroke(3.0));
    // Perspective open oval rim + rich warm amber tea meniscus & glint
    canvas.drawOval(
      const Rect.fromLTWH(-37, 9, 50, 14),
      Paint()..color = const Color(0xFFFFFBF0),
    );
    canvas.drawOval(
      const Rect.fromLTWH(-33, 11, 42, 10),
      Paint()..color = const Color(0xFFC97832),
    );
    canvas.drawArc(
      const Rect.fromLTWH(-27, 13, 24, 5),
      math.pi,
      math.pi * 0.72,
      false,
      Paint()
        ..color = const Color(0xFFF3B56B)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawOval(
      const Rect.fromLTWH(-37, 9, 50, 14),
      _stroke(2.5),
    );

    // BOTH wings tenderly cradling the teacup sides!
    _fillStroke(
      canvas,
      Path()
        ..moveTo(-64, 12)
        ..quadraticBezierTo(-56, 39, -34, 37)
        ..quadraticBezierTo(-32, 25, -48, 13)
        ..close(),
      const Color(0xFFB97342),
      3.2,
    );
    _fillStroke(
      canvas,
      Path()
        ..moveTo(46, 10)
        ..quadraticBezierTo(40, 39, 14, 37)
        ..quadraticBezierTo(10, 25, 30, 13)
        ..close(),
      const Color(0xFFB97342),
      3.2,
    );
    canvas.restore();
  }

  /// 5. Companion Pose (original polished Xiao Li holding wooden fork; tucked cozy wings in snow)
  void _drawXiaoLiCompanion(
    Canvas canvas, {
    required bool isDark,
    required bool drawHat,
    required Color hatColor,
    bool showFork = true,
  }) {
    canvas.drawPath(
      Path()
        ..moveTo(-26, 43)
        ..lineTo(-27, 59)
        ..lineTo(-38, 59)
        ..moveTo(22, 44)
        ..lineTo(24, 59)
        ..lineTo(36, 59),
      _stroke(),
    );
    _drawBaseBody(canvas, showCrest: !drawHat, closedEyes: false);
    if (showFork) {
      // Left wing
      _fillStroke(
        canvas,
        Path()
          ..moveTo(-65, 6)
          ..quadraticBezierTo(-94, -6, -88, 10)
          ..quadraticBezierTo(-82, 26, -61, 31),
        const Color(0xFFB97342),
      );
      // Right wing
      _fillStroke(
        canvas,
        Path()
          ..moveTo(50, 0)
          ..quadraticBezierTo(78, -31, 82, -19)
          ..quadraticBezierTo(86, -7, 64, 21)
          ..quadraticBezierTo(47, 41, 36, 23)
          ..quadraticBezierTo(34, 13, 50, 0)
          ..close(),
        const Color(0xFFB97342),
      );
      _drawScarf(canvas);

      // Tiny wooden fork held under left wing
      canvas.save();
      canvas.translate(-59, -14);
      canvas.rotate(-21 * math.pi / 180.0);
      final forkPaint = Paint()
        ..color = isDark ? const Color(0xFFEBD2B5) : const Color(0xFF65422E)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.1
        ..strokeCap = StrokeCap.round;
      canvas.drawPath(
        Path()
          ..moveTo(-13, -8)
          ..lineTo(-13, -21)
          ..moveTo(-4, -9)
          ..lineTo(-4, -22)
          ..moveTo(5, -8)
          ..lineTo(5, -21)
          ..moveTo(-13, -9)
          ..quadraticBezierTo(-5, 5, 5, -9)
          ..moveTo(-4, -2)
          ..lineTo(-4, 23),
        forkPaint,
      );
      canvas.restore();
    } else {
      // Cozy wings tucked snugly around warm scarf outdoors in snow!
      _drawScarf(canvas);
      _fillStroke(
        canvas,
        Path()
          ..moveTo(-64, 8)
          ..quadraticBezierTo(-72, 34, -42, 38)
          ..quadraticBezierTo(-34, 24, -48, 10)
          ..close(),
        const Color(0xFFB97342),
      );
      _fillStroke(
        canvas,
        Path()
          ..moveTo(50, 6)
          ..quadraticBezierTo(68, 28, 42, 38)
          ..quadraticBezierTo(28, 26, 38, 10)
          ..close(),
        const Color(0xFFB97342),
      );
    }

    if (drawHat) _drawCap(canvas, hatColor);
  }

  @override
  bool shouldRepaint(covariant _MeadowXiaoLiPainter oldDelegate) =>
      oldDelegate.isDark != isDark ||
      oldDelegate.compact != compact ||
      oldDelegate.banner != banner ||
      oldDelegate.spec != spec;
}

// ============================================================================
// 3. Lightweight one-shot micro-motion overlay (950 ms, zero heavy redraws)
// ============================================================================
class _SceneMicroMotionPainter extends CustomPainter {
  final DeltaThemeStyle style;
  final bool isDark;
  final bool compact;
  final DeltaSceneSpec spec;
  final double progress;

  _SceneMicroMotionPainter({
    required this.style,
    required this.isDark,
    required this.compact,
    required this.spec,
    required this.progress,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final w = size.width;
    final h = size.height;
    final sy = h / 320.0;
    final wide = w >= 750;
    final narrow = w < 350;
    final t = Curves.easeInOut.transform(progress.clamp(0.0, 1.0));

    final isNight = spec.light == DeltaSceneLight.night;
    final darkSurface = isNight || isDark;
    if (style == DeltaThemeStyle.shanlan) {
      // Gentle shimmering highlight glints moving subtly across sunX reflection column
      if (spec.weather == DeltaSceneWeather.rain) return;
      final sunX = w * (wide ? 0.72 : 0.785);
      final lakeTop = 210 * sy;
      final drift = math.sin(t * math.pi) * 6.0;
      final alpha = (darkSurface ? 0.25 : 0.42) * (0.45 + 0.55 * t);
      final glintPaint = Paint()
        ..color = (isNight ? const Color(0xFFD8EBFF) : Colors.white)
            .withValues(alpha: alpha)
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round;
      for (var i = 0; i < 3; i++) {
        final y = lakeTop + (18 + i * 22) * sy;
        final hw = (22 - i * 4.0) * (wide ? 1.2 : 0.9);
        final dx = (i.isEven ? 1 : -1) * drift;
        canvas.drawLine(Offset(sunX - hw + dx, y), Offset(sunX + hw + dx, y), glintPaint);
      }
      return;
    }

    // Chestnut Xiao Li localized micro-animations matching current pose!
    final m = _MeadowXiaoLiPainter._poseMetrics(spec.pose);
    final maxScaleByH = (h * 0.48) / (m.halfH * 2);
    final maxScaleByW = (w * (wide ? 0.36 : 0.42)) / (m.halfW * 2);
    final rawScale = wide ? 1.12 : (narrow ? 0.64 : 0.80);
    final scale = math
        .min(rawScale, math.min(maxScaleByH, maxScaleByW))
        .clamp(0.44, 1.18);
    final bodyX = (w * (wide ? 0.785 : (narrow ? 0.80 : 0.78)))
        .clamp(w * 0.58, w - m.halfW * scale * 0.86);
    final bodyY = ((wide ? 190.0 : 170.0) * sy)
        .clamp(m.halfH * scale + 14, h - m.shadowY * scale - 62 * sy - 10);

    canvas.save();
    canvas.translate(bodyX, bodyY);
    canvas.scale(scale);

    switch (spec.pose) {
      case XiaoLiPose.tea:
        // Soft haloed wavy steam curls rising unmistakably above the teacup rim
        final haloPaint = Paint()
          ..color = (isNight ? const Color(0xFF8C725A) : const Color(0xFFB88E66))
              .withValues(alpha: 0.34 + 0.24 * t)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5.4
          ..strokeCap = StrokeCap.round;
        final steamPaint = Paint()
          ..color = (isNight ? const Color(0xFFFFF4DE) : const Color(0xFFFFFDF8))
              .withValues(alpha: 0.72 + 0.26 * t)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6
          ..strokeCap = StrokeCap.round;
        final lift = (1.0 - t) * 18.0;
        for (var i = 0; i < 2; i++) {
          final sx = -20.0 + i * 18.0;
          final baseY = 4.0 + lift * (i == 0 ? 1.0 : 0.65);
          final sway = math.sin(t * math.pi * 2 + i * 1.1) * 7.0;
          final curl = Path()
            ..moveTo(sx, baseY)
            ..quadraticBezierTo(sx - 8 + sway, baseY - 15, sx + 3, baseY - 28)
            ..quadraticBezierTo(sx + 9 - sway, baseY - 40, sx - 2, baseY - 54);
          canvas.drawPath(curl, haloPaint);
          canvas.drawPath(curl, steamPaint);
        }
      case XiaoLiPose.sleep:
        // Crisp floating Z strokes clearly outside the nightcap in open dark sky
        final zColor = (isNight ? const Color(0xFFF0EAFF) : const Color(0xFF7B6BA6))
            .withValues(alpha: 0.56 + 0.42 * t);
        final zPaint = Paint()
          ..color = zColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.8
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;
        void drawZ(double x, double y, double sz) {
          canvas.drawPath(
            Path()
              ..moveTo(x, y)
              ..lineTo(x + sz, y)
              ..lineTo(x, y + sz)
              ..lineTo(x + sz, y + sz),
            zPaint,
          );
        }
        final rise = (1.0 - t) * 10.0;
        drawZ(-86, -82 + rise, 11.5);
        drawZ(-62, -106 + rise * 0.6, 15.5);
      case XiaoLiPose.cycling:
        // Subtle breeze trail lines behind scarf & front wheel
        final breezeAlpha = 0.25 + 0.45 * math.sin(t * math.pi);
        final breeze = Paint()
          ..color = (isDark ? const Color(0xFFFFF2D6) : Colors.white)
              .withValues(alpha: breezeAlpha)
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round;
        final shift = t * 10.0;
        canvas.drawLine(Offset(78 + shift, -22), Offset(102 + shift, -22), breeze);
        canvas.drawLine(Offset(86 + shift * 0.7, 22), Offset(108 + shift * 0.7, 22), breeze);
      case XiaoLiPose.breakfast:
      case XiaoLiPose.companion:
        // Gentle one-shot soft blink gleam during [0.18..0.42] that ends open & calm at 1.0
        if (progress > 0.18 && progress < 0.42) {
          final isNight = spec.light == DeltaSceneLight.night;
          final lid = Paint()
            ..color = const Color(0xFF432C20)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3.8
            ..strokeCap = StrokeCap.round;
          if (spec.pose == XiaoLiPose.companion) {
            canvas.rotate((isNight ? -3.0 : 3.5) * math.pi / 180.0);
            canvas.drawRect(
              const Rect.fromLTWH(-52, -16, 18, 16),
              Paint()..color = const Color(0xFFFFF7DA),
            );
            canvas.drawRect(
              const Rect.fromLTWH(-3, -16, 18, 16),
              Paint()..color = const Color(0xFFFFF7DA),
            );
            canvas.drawPath(
              Path()
                ..moveTo(-49, -8)
                ..quadraticBezierTo(-43, -3, -37, -8)
                ..moveTo(0, -8)
                ..quadraticBezierTo(6, -3, 12, -8),
              lid,
            );
          } else {
            canvas.translate(16, -2);
            canvas.rotate(2 * math.pi / 180.0);
            canvas.drawCircle(
              const Offset(-48, -6),
              9,
              Paint()..color = const Color(0xFFFFF7DA),
            );
            canvas.drawCircle(
              const Offset(1, -6),
              9,
              Paint()..color = const Color(0xFFFFF7DA),
            );
            canvas.drawPath(
              Path()
                ..moveTo(-54, -6)
                ..quadraticBezierTo(-48, -1, -42, -6)
                ..moveTo(-5, -6)
                ..quadraticBezierTo(1, -1, 7, -6),
              lid,
            );
          }
        }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SceneMicroMotionPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.style != style ||
      oldDelegate.isDark != isDark ||
      oldDelegate.compact != compact ||
      oldDelegate.spec != spec;
}

// Shared weather particle helpers skipping left hero numeral safe-zone!
void _drawRain(
  Canvas canvas,
  double w,
  double h,
  double sy,
  _SceneRng r,
  bool isNight,
) {
  final count = (w / 5.5).round().clamp(28, 108);
  final paint = Paint()
    ..color = (isNight ? const Color(0xFFA6CAFF) : Colors.white)
        .withValues(alpha: isNight ? 0.32 : 0.42)
    ..strokeWidth = 1.05
    ..strokeCap = StrokeCap.round;
  for (var i = 0; i < count; i++) {
    final rx = r.next() * w;
    final ry = r.next() * h;
    // Skip top header/weather pills, left hero numeral zone, and bottom frosted strip
    if (ry < 48 * sy ||
        (rx < w * 0.48 && ry < 200 * sy) ||
        ry > h - 82 * sy) {
      continue;
    }
    canvas.drawLine(Offset(rx, ry), Offset(rx - 3, ry + 12), paint);
  }
}

void _drawSnowflakes(
  Canvas canvas,
  double w,
  double h,
  double sy,
  _SceneRng r,
) {
  final count = (w / 6).round().clamp(26, 100);
  final paint = Paint()..color = Colors.white.withValues(alpha: 0.80);
  for (var i = 0; i < count; i++) {
    final sx = r.next() * w;
    final fy = r.next() * h;
    if ((fy < 48 * sy && sx > w * 0.58) ||
        (sx < w * 0.48 && fy < 200 * sy) ||
        fy > h - 82 * sy) {
      continue;
    }
    final sr = 1.5 + r.next() * 1.3;
    canvas.drawCircle(Offset(sx, fy), sr, paint);
  }
}

void _drawMoon(Canvas canvas, Offset center, double radius, Color color) {
  final path = Path()
    ..addOval(Rect.fromCircle(center: center, radius: radius));
  final cutout = Path()
    ..addOval(
      Rect.fromCircle(
        center: Offset(center.dx + radius * 0.42, center.dy - radius * 0.28),
        radius: radius * 0.86,
      ),
    );
  final crescent = Path.combine(PathOperation.difference, path, cutout);
  canvas.drawPath(crescent, Paint()..color = color);
}

// ============================================================================
// 4. Macro Nutrient Ring Card (`营养摄入`) shared on Home (unchanged in U6)
// ============================================================================
class DeltaMacroCard extends StatelessWidget {
  final DailyEnergySummary energy;
  final double? proteinG;
  final double? carbsG;
  final double? fatG;
  final UserProfile profile;
  final bool hasAnyUnknownMacros;
  final VoidCallback? onOpenGoal;

  const DeltaMacroCard({
    super.key,
    required this.energy,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
    required this.profile,
    this.hasAnyUnknownMacros = false,
    this.onOpenGoal,
  });

  @override
  Widget build(BuildContext context) {
    final palette = DeltaPalette.of(context);
    final isChestnut = palette.style == DeltaThemeStyle.chestnut;
    final pGoal = profile.confirmedProteinGoalG;
    final cGoal = profile.confirmedCarbsGoalG;
    final fGoal = profile.confirmedFatGoalG;
    final hasGoals = pGoal != null && cGoal != null && fGoal != null;

    final pColor = isChestnut
        ? (palette.isDark ? const Color(0xFFFFAD65) : const Color(0xFFF28B39))
        : (palette.isDark ? const Color(0xFF58A7FF) : const Color(0xFF3888FF));
    final cColor = isChestnut
        ? (palette.isDark ? const Color(0xFFFFD06B) : const Color(0xFFD19A24))
        : (palette.isDark ? const Color(0xFFFFBB5D) : const Color(0xFFF39B39));
    final fColor = isChestnut
        ? (palette.isDark ? const Color(0xFFBEDC6A) : const Color(0xFF77AC46))
        : (palette.isDark ? const Color(0xFF53D2B6) : const Color(0xFF22AF9A));

    return Container(
      key: const ValueKey('delta-macro-card'),
      padding: const EdgeInsets.fromLTRB(18, 15, 18, 16),
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(palette.cardRadius),
        border: palette.cardBorder,
        boxShadow: palette.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '营养摄入',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: palette.ink,
                ),
              ),
              if (hasAnyUnknownMacros && energy.hasConfirmedMeal) ...[
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    '部分营养素待补充',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, color: palette.muted),
                  ),
                ),
              ] else if (!hasGoals && energy.hasConfirmedMeal) ...[
                const SizedBox(width: 8),
                if (onOpenGoal != null)
                  Flexible(
                    child: InkWell(
                      key: const ValueKey('home-macro-open-goal-btn'),
                      onTap: onOpenGoal,
                      borderRadius: BorderRadius.circular(999),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 4,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                '未设目标 · 去设置',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: palette.accent,
                                ),
                              ),
                            ),
                            Icon(
                              Icons.chevron_right_rounded,
                              size: 14,
                              color: palette.accent,
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                else
                  Flexible(
                    child: Text(
                      '未设目标，仅展示已记数值',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, color: palette.muted),
                    ),
                  ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final textScale = MediaQuery.textScalerOf(context).scale(1.0);
              final stackRows = constraints.maxWidth < 300 || textScale >= 1.32;
              final items = [
                _MacroGaugeItem(
                  label: '蛋白质',
                  valueG: energy.hasConfirmedMeal ? proteinG : null,
                  goalG: hasGoals ? pGoal.toDouble() : null,
                  color: pColor,
                  icon: Icons.egg_alt_outlined,
                ),
                _MacroGaugeItem(
                  label: '碳水',
                  valueG: energy.hasConfirmedMeal ? carbsG : null,
                  goalG: hasGoals ? cGoal.toDouble() : null,
                  color: cColor,
                  icon: Icons.rice_bowl_outlined,
                ),
                _MacroGaugeItem(
                  label: '脂肪',
                  valueG: energy.hasConfirmedMeal ? fatG : null,
                  goalG: hasGoals ? fGoal.toDouble() : null,
                  color: fColor,
                  icon: Icons.water_drop_outlined,
                ),
              ];
              if (stackRows) {
                return Column(
                  children: [
                    for (var i = 0; i < items.length; i++) ...[
                      if (i > 0) const SizedBox(height: 10),
                      items[i],
                    ],
                  ],
                );
              }
              return Row(
                children: [
                  for (var i = 0; i < items.length; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Expanded(child: items[i]),
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _MacroGaugeItem extends StatelessWidget {
  final String label;
  final double? valueG;
  final double? goalG;
  final Color color;
  final IconData icon;

  const _MacroGaugeItem({
    required this.label,
    required this.valueG,
    required this.goalG,
    required this.color,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final palette = DeltaPalette.of(context);
    final hasValue = valueG != null;
    final hasGoal = goalG != null && goalG! > 0;
    final progress = (hasValue && hasGoal) ? (valueG! / goalG!).clamp(0.0, 1.0) : 0.0;

    String fmtVal(double v) =>
        v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1);

    final numText = !hasValue
        ? '—'
        : hasGoal
            ? '${fmtVal(valueG!)}/${goalG!.round()}g'
            : '${fmtVal(valueG!)}g';

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 34,
          height: 34,
          child: Stack(
            alignment: Alignment.center,
            children: [
              CustomPaint(
                size: const Size(34, 34),
                painter: _MiniRingPainter(
                  progress: progress,
                  trackColor: palette.fill,
                  arcColor: color,
                ),
              ),
              Icon(icon, size: 15, color: color),
            ],
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  numText,
                  maxLines: 1,
                  softWrap: false,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: hasValue ? palette.ink : palette.muted,
                    fontFeatures: kTabularFigures,
                  ),
                ),
              ),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, color: palette.sub),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MiniRingPainter extends CustomPainter {
  final double progress;
  final Color trackColor;
  final Color arcColor;

  _MiniRingPainter({
    required this.progress,
    required this.trackColor,
    required this.arcColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const strokeW = 4.2;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - strokeW) / 2;
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = trackColor
        ..strokeWidth = strokeW
        ..style = PaintingStyle.stroke,
    );
    if (progress > 0.002) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        2 * math.pi * progress,
        false,
        Paint()
          ..color = arcColor
          ..strokeWidth = strokeW
          ..strokeCap = StrokeCap.round
          ..style = PaintingStyle.stroke,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MiniRingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.arcColor != arcColor;
}
