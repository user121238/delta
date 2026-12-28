import 'package:flutter/material.dart';

/// Visual style family for Delta 2.0 dual themes.
/// Independent from `ThemeMode` (light/dark/system) and `UiModes` (lite/full).
enum DeltaThemeStyle {
  shanlan(
    code: 'shanlan',
    label: '山岚 · 浮光',
    tagline: '冷蓝留白，清澈克制',
  ),
  chestnut(
    code: 'chestnut',
    label: '轻迹 · 陪伴',
    tagline: '暖米橙意，圆润轻柔',
  );

  final String code;
  final String label;
  final String tagline;

  const DeltaThemeStyle({
    required this.code,
    required this.label,
    required this.tagline,
  });

  static DeltaThemeStyle parse(String? raw) {
    final clean = (raw ?? '').trim().toLowerCase();
    return switch (clean) {
      'chestnut' || 'lite_warm' => DeltaThemeStyle.chestnut,
      _ => DeltaThemeStyle.shanlan,
    };
  }
}

/// ThemeExtension carrying Delta 2.0 dual-theme tokens (`shanlan` & `chestnut`,
/// each in light and dark variants) from `docs/delta-2-dual.html`.
/// Prefer `DeltaPalette.of(context)` in new and refactored widgets; legacy
/// top-level `kCanvas`/`kInk` getters delegate to the active synced palette.
@immutable
class DeltaPalette extends ThemeExtension<DeltaPalette> {
  final DeltaThemeStyle style;
  final bool isDark;
  final Color canvas;
  final Color card;
  final Color ink;
  final Color onInk;
  final Color sub;
  final Color muted;
  final Color hairline;
  final Color surface;
  final Color tint;
  final Color backdrop;

  final Color accent;
  final Color mainButton;
  final Color onMainButton;
  final Color mainButtonShadow;
  final Color positive;
  final Color navShadow;

  final Color amberAccent;
  final Color cobaltAccent;
  final Color emeraldAccent;
  final Color indigoAccent;
  final Color danger;

  final Color amberSoftBg;
  final Color draftBg;
  final Color draftFg;
  final Color draftBorder;
  final Color highSodiumBg;
  final Color chartMuted;
  final Color selectedSubAccent;
  final Color selectedBg;
  final Color onSelected;
  final Color selectedBorder;
  final Color settingsIconBg;
  final Color settingsIconFg;
  final Color tooltipBg;
  final Color tooltipBorder;

  final double cardRadius;
  final double controlRadius;
  final double navTopRadius;
  final double sectionGap;

  const DeltaPalette({
    this.style = DeltaThemeStyle.shanlan,
    required this.isDark,
    required this.canvas,
    required this.card,
    required this.ink,
    required this.onInk,
    required this.sub,
    required this.muted,
    required this.hairline,
    required this.surface,
    required this.tint,
    required this.backdrop,
    required this.accent,
    required this.mainButton,
    required this.onMainButton,
    required this.mainButtonShadow,
    required this.positive,
    required this.navShadow,
    required this.amberAccent,
    required this.cobaltAccent,
    required this.emeraldAccent,
    required this.indigoAccent,
    required this.danger,
    required this.amberSoftBg,
    required this.draftBg,
    required this.draftFg,
    required this.draftBorder,
    required this.highSodiumBg,
    required this.chartMuted,
    required this.selectedSubAccent,
    required this.selectedBg,
    required this.onSelected,
    required this.selectedBorder,
    required this.settingsIconBg,
    required this.settingsIconFg,
    required this.tooltipBg,
    required this.tooltipBorder,
    this.cardRadius = 24.0,
    this.controlRadius = 20.0,
    this.navTopRadius = 30.0,
    this.sectionGap = 15.0,
  });

  /// Soft surface shadow paired with each visual style.
  List<BoxShadow> get cardShadow => isDark
      ? [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.14),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ]
      : style == DeltaThemeStyle.chestnut
          ? const [
              BoxShadow(
                color: Color(0x0B754719),
                blurRadius: 0,
                offset: Offset(0, 4),
              ),
              BoxShadow(
                color: Color(0x0A674019),
                blurRadius: 14,
                offset: Offset(0, 3),
              ),
            ]
          : const [
              BoxShadow(
                color: Color(0x0C183A65),
                blurRadius: 20,
                offset: Offset(0, 5),
              ),
              BoxShadow(
                color: Color(0x08183A65),
                blurRadius: 3,
                offset: Offset(0, 1),
              ),
            ];

  /// Subtle card outline matching prototype inset hairline on chestnut light.
  Border? get cardBorder => (!isDark && style == DeltaThemeStyle.chestnut)
      ? Border.all(color: const Color(0x14815222), width: 1)
      : Border.all(color: hairline.withValues(alpha: isDark ? 0.55 : 0.7), width: 0.8);

  /// Alias used across new V2 widgets for secondary fill backgrounds.
  Color get fill => surface;

  /// High-contrast fill for text-labeled primary CTA buttons (>= 4.5:1 WCAG AA
  /// at normal font size), while keeping U1-locked `mainButton` unchanged for
  /// the iconic raised center `+` button.
  Color get primaryCtaBg => switch ((style, isDark)) {
        (DeltaThemeStyle.shanlan, false) => const Color(0xFF0D6EE0), // #FFF = 4.86:1
        (DeltaThemeStyle.shanlan, true) => const Color(0xFF156CD3), // #FFF = 5.10:1
        _ => mainButton, // chestnut already 6.25:1 / 6.29:1
      };

  /// 山岚 · 浮光（日）
  static const DeltaPalette shanlanLight = DeltaPalette(
    style: DeltaThemeStyle.shanlan,
    isDark: false,
    canvas: Color(0xFFF2F6FC),
    card: Color(0xFFFFFFFF),
    ink: Color(0xFF172943),
    onInk: Color(0xFFFFFFFF),
    sub: Color(0xFF52647D),
    muted: Color(0xFF5B6C82),
    hairline: Color(0xFFE5ECF5),
    surface: Color(0xFFF0F5FB),
    tint: Color(0xFFE8F2FF),
    backdrop: Color(0xFFECF2FA),
    accent: Color(0xFF126BDB),
    mainButton: Color(0xFF1078F2),
    onMainButton: Color(0xFFFFFFFF),
    mainButtonShadow: Color(0xFF0A58B4),
    positive: Color(0xFF077E69),
    navShadow: Color(0x14253D5D),
    amberAccent: Color(0xFFF39B39),
    cobaltAccent: Color(0xFF126BDB),
    emeraldAccent: Color(0xFF077E69),
    indigoAccent: Color(0xFF3888FF),
    danger: Color(0xFFC94744),
    amberSoftBg: Color(0xFFFFF3E4),
    draftBg: Color(0xFFE8F2FF),
    draftFg: Color(0xFF0E5EC4),
    draftBorder: Color(0xFFC5DEFF),
    highSodiumBg: Color(0xFFFDECEB),
    chartMuted: Color(0xFFC3D1E3),
    selectedSubAccent: Color(0xFF3888FF),
    selectedBg: Color(0xFF0D6EE0),
    onSelected: Color(0xFFFFFFFF),
    selectedBorder: Color(0xFF0D6EE0),
    settingsIconBg: Color(0xFFE8F2FF),
    settingsIconFg: Color(0xFF126BDB),
    tooltipBg: Color(0xFFFFFFFF),
    tooltipBorder: Color(0xFFE5ECF5),
    cardRadius: 24.0,
    controlRadius: 20.0,
    navTopRadius: 30.0,
    sectionGap: 15.0,
  );

  /// 轻迹 · 陪伴（日）
  static const DeltaPalette chestnutLight = DeltaPalette(
    style: DeltaThemeStyle.chestnut,
    isDark: false,
    canvas: Color(0xFFFFF7E6),
    card: Color(0xFFFFFEFA),
    ink: Color(0xFF472F23),
    onInk: Color(0xFFFFFEFA),
    sub: Color(0xFF755742),
    muted: Color(0xFF805E49),
    hairline: Color(0xFFF2E7D5),
    surface: Color(0xFFFCF2E0),
    tint: Color(0xFFFFE9C9),
    backdrop: Color(0xFFF7EBD6),
    accent: Color(0xFFB34C0B),
    mainButton: Color(0xFFFF922F),
    onMainButton: Color(0xFF442410),
    mainButtonShadow: Color(0xFFD76926),
    positive: Color(0xFF307660),
    navShadow: Color(0x12562B10),
    amberAccent: Color(0xFFB34C0B),
    cobaltAccent: Color(0xFFF28B39),
    emeraldAccent: Color(0xFF307660),
    indigoAccent: Color(0xFF77AC46),
    danger: Color(0xFFC94744),
    amberSoftBg: Color(0xFFFFE9C9),
    draftBg: Color(0xFFFFE9C9),
    draftFg: Color(0xFF98440D),
    draftBorder: Color(0xFFF1CBA0),
    highSodiumBg: Color(0xFFFCE6E2),
    chartMuted: Color(0xFFDCC9AE),
    selectedSubAccent: Color(0xFFF28B39),
    selectedBg: Color(0xFFFF922F),
    onSelected: Color(0xFF442410),
    selectedBorder: Color(0xFFD76926),
    settingsIconBg: Color(0xFFFFE9C9),
    settingsIconFg: Color(0xFFB34C0B),
    tooltipBg: Color(0xFFFFFEFA),
    tooltipBorder: Color(0xFFF2E7D5),
    cardRadius: 28.0,
    controlRadius: 24.0,
    navTopRadius: 30.0,
    sectionGap: 15.0,
  );

  /// 山岚 · 浮光（夜）
  static const DeltaPalette shanlanDark = DeltaPalette(
    style: DeltaThemeStyle.shanlan,
    isDark: true,
    canvas: Color(0xFF101A29),
    card: Color(0xFF1B2A3F),
    ink: Color(0xFFEEF6FF),
    onInk: Color(0xFF101A29),
    sub: Color(0xFFB1C3DB),
    muted: Color(0xFFA1B4CA),
    hairline: Color(0xFF2C4058),
    surface: Color(0xFF23364F),
    tint: Color(0xFF22446B),
    backdrop: Color(0xFF0B131F),
    accent: Color(0xFF80BFFF),
    mainButton: Color(0xFF1977E1),
    onMainButton: Color(0xFFFFFFFF),
    mainButtonShadow: Color(0xFF0A4A94),
    positive: Color(0xFF57D8B9),
    navShadow: Color(0x38000000),
    amberAccent: Color(0xFFFFBB5D),
    cobaltAccent: Color(0xFF58A7FF),
    emeraldAccent: Color(0xFF53D2B6),
    indigoAccent: Color(0xFF80BFFF),
    danger: Color(0xFFFF8F88),
    amberSoftBg: Color(0xFF2D2820),
    draftBg: Color(0xFF22446B),
    draftFg: Color(0xFF9ACBFF),
    draftBorder: Color(0xFF355C8C),
    highSodiumBg: Color(0xFF3B2428),
    chartMuted: Color(0xFF3B516D),
    selectedSubAccent: Color(0xFF58A7FF),
    selectedBg: Color(0xFF156CD3),
    onSelected: Color(0xFFFFFFFF),
    selectedBorder: Color(0xFF156CD3),
    settingsIconBg: Color(0xFF22446B),
    settingsIconFg: Color(0xFF80BFFF),
    tooltipBg: Color(0xFF1B2A3F),
    tooltipBorder: Color(0xFF2C4058),
    cardRadius: 24.0,
    controlRadius: 20.0,
    navTopRadius: 30.0,
    sectionGap: 15.0,
  );

  /// 轻迹 · 陪伴（夜）
  static const DeltaPalette chestnutDark = DeltaPalette(
    style: DeltaThemeStyle.chestnut,
    isDark: true,
    canvas: Color(0xFF261E20),
    card: Color(0xFF392B2B),
    ink: Color(0xFFFFF3DA),
    onInk: Color(0xFF261E20),
    sub: Color(0xFFE2C6AA),
    muted: Color(0xFFD4B7A0),
    hairline: Color(0xFF533E3A),
    surface: Color(0xFF493332),
    tint: Color(0xFF613B24),
    backdrop: Color(0xFF1D1517),
    accent: Color(0xFFFFB36B),
    mainButton: Color(0xFFFF9D45),
    onMainButton: Color(0xFF482A13),
    mainButtonShadow: Color(0xFFB85A1D),
    positive: Color(0xFFBEDC6A),
    navShadow: Color(0x3D000000),
    amberAccent: Color(0xFFFFB36B),
    cobaltAccent: Color(0xFFFFAD65),
    emeraldAccent: Color(0xFFBEDC6A),
    indigoAccent: Color(0xFFFFD06B),
    danger: Color(0xFFFF8F88),
    amberSoftBg: Color(0xFF4C3324),
    draftBg: Color(0xFF613B24),
    draftFg: Color(0xFFFFC487),
    draftBorder: Color(0xFF855233),
    highSodiumBg: Color(0xFF472527),
    chartMuted: Color(0xFF634C48),
    selectedSubAccent: Color(0xFFFFAD65),
    selectedBg: Color(0xFFFF9D45),
    onSelected: Color(0xFF482A13),
    selectedBorder: Color(0xFFD76926),
    settingsIconBg: Color(0xFF613B24),
    settingsIconFg: Color(0xFFFFB36B),
    tooltipBg: Color(0xFF392B2B),
    tooltipBorder: Color(0xFF533E3A),
    cardRadius: 28.0,
    controlRadius: 24.0,
    navTopRadius: 30.0,
    sectionGap: 15.0,
  );

  // Backwards-compatible default aliases used by legacy tests and fallbacks.
  static const DeltaPalette light = shanlanLight;
  static const DeltaPalette dark = shanlanDark;

  static DeltaPalette resolve({
    required DeltaThemeStyle style,
    required bool isDark,
  }) =>
      switch ((style, isDark)) {
        (DeltaThemeStyle.shanlan, false) => shanlanLight,
        (DeltaThemeStyle.shanlan, true) => shanlanDark,
        (DeltaThemeStyle.chestnut, false) => chestnutLight,
        (DeltaThemeStyle.chestnut, true) => chestnutDark,
      };

  static DeltaPalette of(BuildContext context) {
    final ext = Theme.of(context).extension<DeltaPalette>();
    if (ext != null) return ext;
    return Theme.of(context).brightness == Brightness.dark
        ? shanlanDark
        : shanlanLight;
  }

  @override
  DeltaPalette copyWith({
    DeltaThemeStyle? style,
    bool? isDark,
    Color? canvas,
    Color? card,
    Color? ink,
    Color? onInk,
    Color? sub,
    Color? muted,
    Color? hairline,
    Color? surface,
    Color? tint,
    Color? backdrop,
    Color? accent,
    Color? mainButton,
    Color? onMainButton,
    Color? mainButtonShadow,
    Color? positive,
    Color? navShadow,
    Color? amberAccent,
    Color? cobaltAccent,
    Color? emeraldAccent,
    Color? indigoAccent,
    Color? danger,
    Color? amberSoftBg,
    Color? draftBg,
    Color? draftFg,
    Color? draftBorder,
    Color? highSodiumBg,
    Color? chartMuted,
    Color? selectedSubAccent,
    Color? selectedBg,
    Color? onSelected,
    Color? selectedBorder,
    Color? settingsIconBg,
    Color? settingsIconFg,
    Color? tooltipBg,
    Color? tooltipBorder,
    double? cardRadius,
    double? controlRadius,
    double? navTopRadius,
    double? sectionGap,
  }) {
    return DeltaPalette(
      style: style ?? this.style,
      isDark: isDark ?? this.isDark,
      canvas: canvas ?? this.canvas,
      card: card ?? this.card,
      ink: ink ?? this.ink,
      onInk: onInk ?? this.onInk,
      sub: sub ?? this.sub,
      muted: muted ?? this.muted,
      hairline: hairline ?? this.hairline,
      surface: surface ?? this.surface,
      tint: tint ?? this.tint,
      backdrop: backdrop ?? this.backdrop,
      accent: accent ?? this.accent,
      mainButton: mainButton ?? this.mainButton,
      onMainButton: onMainButton ?? this.onMainButton,
      mainButtonShadow: mainButtonShadow ?? this.mainButtonShadow,
      positive: positive ?? this.positive,
      navShadow: navShadow ?? this.navShadow,
      amberAccent: amberAccent ?? this.amberAccent,
      cobaltAccent: cobaltAccent ?? this.cobaltAccent,
      emeraldAccent: emeraldAccent ?? this.emeraldAccent,
      indigoAccent: indigoAccent ?? this.indigoAccent,
      danger: danger ?? this.danger,
      amberSoftBg: amberSoftBg ?? this.amberSoftBg,
      draftBg: draftBg ?? this.draftBg,
      draftFg: draftFg ?? this.draftFg,
      draftBorder: draftBorder ?? this.draftBorder,
      highSodiumBg: highSodiumBg ?? this.highSodiumBg,
      chartMuted: chartMuted ?? this.chartMuted,
      selectedSubAccent: selectedSubAccent ?? this.selectedSubAccent,
      selectedBg: selectedBg ?? this.selectedBg,
      onSelected: onSelected ?? this.onSelected,
      selectedBorder: selectedBorder ?? this.selectedBorder,
      settingsIconBg: settingsIconBg ?? this.settingsIconBg,
      settingsIconFg: settingsIconFg ?? this.settingsIconFg,
      tooltipBg: tooltipBg ?? this.tooltipBg,
      tooltipBorder: tooltipBorder ?? this.tooltipBorder,
      cardRadius: cardRadius ?? this.cardRadius,
      controlRadius: controlRadius ?? this.controlRadius,
      navTopRadius: navTopRadius ?? this.navTopRadius,
      sectionGap: sectionGap ?? this.sectionGap,
    );
  }

  @override
  DeltaPalette lerp(covariant ThemeExtension<DeltaPalette>? other, double t) {
    if (other is! DeltaPalette) return this;
    return DeltaPalette(
      style: t < 0.5 ? style : other.style,
      isDark: t < 0.5 ? isDark : other.isDark,
      canvas: Color.lerp(canvas, other.canvas, t)!,
      card: Color.lerp(card, other.card, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      onInk: Color.lerp(onInk, other.onInk, t)!,
      sub: Color.lerp(sub, other.sub, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      hairline: Color.lerp(hairline, other.hairline, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      tint: Color.lerp(tint, other.tint, t)!,
      backdrop: Color.lerp(backdrop, other.backdrop, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      mainButton: Color.lerp(mainButton, other.mainButton, t)!,
      onMainButton: Color.lerp(onMainButton, other.onMainButton, t)!,
      mainButtonShadow: Color.lerp(mainButtonShadow, other.mainButtonShadow, t)!,
      positive: Color.lerp(positive, other.positive, t)!,
      navShadow: Color.lerp(navShadow, other.navShadow, t)!,
      amberAccent: Color.lerp(amberAccent, other.amberAccent, t)!,
      cobaltAccent: Color.lerp(cobaltAccent, other.cobaltAccent, t)!,
      emeraldAccent: Color.lerp(emeraldAccent, other.emeraldAccent, t)!,
      indigoAccent: Color.lerp(indigoAccent, other.indigoAccent, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      amberSoftBg: Color.lerp(amberSoftBg, other.amberSoftBg, t)!,
      draftBg: Color.lerp(draftBg, other.draftBg, t)!,
      draftFg: Color.lerp(draftFg, other.draftFg, t)!,
      draftBorder: Color.lerp(draftBorder, other.draftBorder, t)!,
      highSodiumBg: Color.lerp(highSodiumBg, other.highSodiumBg, t)!,
      chartMuted: Color.lerp(chartMuted, other.chartMuted, t)!,
      selectedSubAccent: Color.lerp(selectedSubAccent, other.selectedSubAccent, t)!,
      selectedBg: Color.lerp(selectedBg, other.selectedBg, t)!,
      onSelected: Color.lerp(onSelected, other.onSelected, t)!,
      selectedBorder: Color.lerp(selectedBorder, other.selectedBorder, t)!,
      settingsIconBg: Color.lerp(settingsIconBg, other.settingsIconBg, t)!,
      settingsIconFg: Color.lerp(settingsIconFg, other.settingsIconFg, t)!,
      tooltipBg: Color.lerp(tooltipBg, other.tooltipBg, t)!,
      tooltipBorder: Color.lerp(tooltipBorder, other.tooltipBorder, t)!,
      cardRadius: cardRadius + (other.cardRadius - cardRadius) * t,
      controlRadius: controlRadius + (other.controlRadius - controlRadius) * t,
      navTopRadius: navTopRadius + (other.navTopRadius - navTopRadius) * t,
      sectionGap: sectionGap + (other.sectionGap - sectionGap) * t,
    );
  }
}

DeltaPalette _activePalette = DeltaPalette.shanlanLight;
DeltaThemeStyle _activeStyle = DeltaThemeStyle.shanlan;
bool get isDeltaDarkMode => _activePalette.isDark;
DeltaThemeStyle get activeDeltaThemeStyle => _activeStyle;

void setDeltaPalette({
  required DeltaThemeStyle style,
  required bool isDark,
}) {
  _activeStyle = style;
  _activePalette = DeltaPalette.resolve(style: style, isDark: isDark);
}

void setDeltaThemeStyle(DeltaThemeStyle style) {
  _activeStyle = style;
  _activePalette = DeltaPalette.resolve(style: style, isDark: _activePalette.isDark);
}

void setDeltaDarkMode(bool isDark) {
  _activePalette = DeltaPalette.resolve(style: _activeStyle, isDark: isDark);
}

class DeltaPrefsScope extends InheritedWidget {
  final DeltaThemeStyle themeStyle;
  final bool isDark;
  final String weightUnit;
  final double fontScale;

  const DeltaPrefsScope({
    super.key,
    this.themeStyle = DeltaThemeStyle.shanlan,
    required this.isDark,
    required this.weightUnit,
    required this.fontScale,
    required super.child,
  });

  static DeltaPrefsScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DeltaPrefsScope>();

  @override
  bool updateShouldNotify(DeltaPrefsScope oldWidget) =>
      oldWidget.themeStyle != themeStyle ||
      oldWidget.isDark != isDark ||
      oldWidget.weightUnit != weightUnit ||
      oldWidget.fontScale != fontScale;
}

void rebuildWidgetTree(BuildContext context) {
  void visit(Element el) {
    el.markNeedsBuild();
    el.visitChildren(visit);
  }
  if (context is Element) {
    visit(context);
  }
}

Color get kCanvas => _activePalette.canvas;
Color get kCard => _activePalette.card;
Color get kInk => _activePalette.ink;
Color get kOnInk => _activePalette.onInk;
Color get kSub => _activePalette.sub;
Color get kMuted => _activePalette.muted;
Color get kHairline => _activePalette.hairline;
Color get kSurface => _activePalette.surface;
Color get kTint => _activePalette.tint;
Color get kBackdrop => _activePalette.backdrop;
Color get kAccent => _activePalette.accent;
Color get kMainButton => _activePalette.mainButton;
Color get kOnMainButton => _activePalette.onMainButton;
Color get kPositive => _activePalette.positive;

// Backwards-compatible aliases
Color get kPaper => _activePalette.surface;
Color get kBorder => _activePalette.hairline;

// Semantic accents
Color get kAmberAccent => _activePalette.amberAccent;
Color get kCobaltAccent => _activePalette.cobaltAccent;
Color get kEmeraldAccent => _activePalette.emeraldAccent;
Color get kIndigoAccent => _activePalette.indigoAccent;
Color get kDanger => _activePalette.danger;

// Semantic soft badge & chart tokens
Color get kAmberSoftBg => _activePalette.amberSoftBg;
Color get kDraftBg => _activePalette.draftBg;
Color get kDraftFg => _activePalette.draftFg;
Color get kDraftBorder => _activePalette.draftBorder;
Color get kHighSodiumBg => _activePalette.highSodiumBg;
Color get kChartMuted => _activePalette.chartMuted;
Color get kSelectedSubAccent => _activePalette.selectedSubAccent;
Color get kSelectedBg => _activePalette.selectedBg;
Color get kOnSelected => _activePalette.onSelected;
Color get kSelectedBorder => _activePalette.selectedBorder;
Color get kSettingsIconBg => _activePalette.settingsIconBg;
Color get kSettingsIconFg => _activePalette.settingsIconFg;
Color get kTooltipBg => _activePalette.tooltipBg;
Color get kTooltipBorder => _activePalette.tooltipBorder;

// App-wide typography routing:
// 1. JetBrainsMonoDigits maps only U+0030-0039 -> metrics, timestamps, calendars, charts.
// 2. Prose font (Inter + MiSans) -> natural Chinese/English body text & AI review Markdown.
const String kAppFontFamily = 'JetBrainsMonoDigits';
const List<String> kAppFontFallback = ['Inter', 'MiSans'];
const String kProseFontFamily = 'Inter';
const List<String> kProseFontFallback = ['MiSans'];
const String kMonoFontFamily = 'JetBrainsMono';

const List<FontFeature> kTabularFigures = [FontFeature.tabularFigures()];
