import 'package:flutter/material.dart';

/// ThemeExtension carrying Delta's warm oatmeal (light) and warm charcoal (dark) palette.
/// Prefer `DeltaPalette.of(context)` in new and refactored widgets; legacy top-level
/// `kCanvas`/`kInk` getters delegate to the active synced palette for full compatibility.
@immutable
class DeltaPalette extends ThemeExtension<DeltaPalette> {
  final bool isDark;
  final Color canvas;
  final Color ink;
  final Color onInk;
  final Color sub;
  final Color muted;
  final Color hairline;
  final Color surface;
  final Color backdrop;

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

  const DeltaPalette({
    required this.isDark,
    required this.canvas,
    required this.ink,
    required this.onInk,
    required this.sub,
    required this.muted,
    required this.hairline,
    required this.surface,
    required this.backdrop,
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
  });

  static const DeltaPalette light = DeltaPalette(
    isDark: false,
    canvas: Color(0xFFF7F4EF),
    ink: Color(0xFF2C241E),
    onInk: Color(0xFFFBF9F6),
    sub: Color(0xFF746960),
    muted: Color(0xFF9D9287),
    hairline: Color(0xFFE2D9CE),
    surface: Color(0xFFEAE3D9),
    backdrop: Color(0xFFEFEAE2),
    amberAccent: Color(0xFFC96A42),
    cobaltAccent: Color(0xFF4A6E8A),
    emeraldAccent: Color(0xFF4B7A58),
    indigoAccent: Color(0xFF635A8C),
    danger: Color(0xFFB84A39),
    amberSoftBg: Color(0xFFF5E9E0),
    draftBg: Color(0xFFF5E7DC),
    draftFg: Color(0xFF9E4D2B),
    draftBorder: Color(0xFFE7CCB9),
    highSodiumBg: Color(0xFFF6E5E2),
    chartMuted: Color(0xFFC9BEB2),
    selectedSubAccent: Color(0xFFE07B52),
    selectedBg: Color(0xFF2C241E),
    onSelected: Color(0xFFFBF9F6),
    selectedBorder: Color(0xFF2C241E),
    settingsIconBg: Color(0xFFEAE3D9),
    settingsIconFg: Color(0xFF2C241E),
    tooltipBg: Color(0xFFEAE3D9),
    tooltipBorder: Color(0xFFE2D9CE),
  );

  static const DeltaPalette dark = DeltaPalette(
    isDark: true,
    canvas: Color(0xFF171513),
    ink: Color(0xFFF3ECE4),
    onInk: Color(0xFF171513),
    sub: Color(0xFFA59A8F),
    muted: Color(0xFF756B62),
    hairline: Color(0xFF2E2924),
    surface: Color(0xFF24201C),
    backdrop: Color(0xFF0E0D0C),
    amberAccent: Color(0xFFE07B52),
    cobaltAccent: Color(0xFF6B96B8),
    emeraldAccent: Color(0xFF68A377),
    indigoAccent: Color(0xFF8E84B8),
    danger: Color(0xFFE06C5A),
    amberSoftBg: Color(0xFF291F19),
    draftBg: Color(0xFF30221A),
    draftFg: Color(0xFFE8926E),
    draftBorder: Color(0xFF573828),
    highSodiumBg: Color(0xFF301C19),
    chartMuted: Color(0xFF453E38),
    selectedSubAccent: Color(0xFFC96A42),
    selectedBg: Color(0xFFF3ECE4),
    onSelected: Color(0xFF171513),
    selectedBorder: Color(0xFFF3ECE4),
    settingsIconBg: Color(0xFF24201C),
    settingsIconFg: Color(0xFFF3ECE4),
    tooltipBg: Color(0xFF24201C),
    tooltipBorder: Color(0xFF2E2924),
  );

  static DeltaPalette of(BuildContext context) {
    final ext = Theme.of(context).extension<DeltaPalette>();
    if (ext != null) return ext;
    return Theme.of(context).brightness == Brightness.dark ? dark : light;
  }

  @override
  DeltaPalette copyWith({
    bool? isDark,
    Color? canvas,
    Color? ink,
    Color? onInk,
    Color? sub,
    Color? muted,
    Color? hairline,
    Color? surface,
    Color? backdrop,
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
  }) {
    return DeltaPalette(
      isDark: isDark ?? this.isDark,
      canvas: canvas ?? this.canvas,
      ink: ink ?? this.ink,
      onInk: onInk ?? this.onInk,
      sub: sub ?? this.sub,
      muted: muted ?? this.muted,
      hairline: hairline ?? this.hairline,
      surface: surface ?? this.surface,
      backdrop: backdrop ?? this.backdrop,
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
    );
  }

  @override
  DeltaPalette lerp(covariant ThemeExtension<DeltaPalette>? other, double t) {
    if (other is! DeltaPalette) return this;
    return DeltaPalette(
      isDark: t < 0.5 ? isDark : other.isDark,
      canvas: Color.lerp(canvas, other.canvas, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      onInk: Color.lerp(onInk, other.onInk, t)!,
      sub: Color.lerp(sub, other.sub, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      hairline: Color.lerp(hairline, other.hairline, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      backdrop: Color.lerp(backdrop, other.backdrop, t)!,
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
    );
  }
}

DeltaPalette _activePalette = DeltaPalette.light;
bool get isDeltaDarkMode => _activePalette.isDark;

void setDeltaDarkMode(bool isDark) {
  _activePalette = isDark ? DeltaPalette.dark : DeltaPalette.light;
}

class DeltaPrefsScope extends InheritedWidget {
  final bool isDark;
  final String weightUnit;
  final double fontScale;

  const DeltaPrefsScope({
    super.key,
    required this.isDark,
    required this.weightUnit,
    required this.fontScale,
    required super.child,
  });

  static DeltaPrefsScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DeltaPrefsScope>();

  @override
  bool updateShouldNotify(DeltaPrefsScope oldWidget) =>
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
Color get kInk => _activePalette.ink;
Color get kOnInk => _activePalette.onInk;
Color get kSub => _activePalette.sub;
Color get kMuted => _activePalette.muted;
Color get kHairline => _activePalette.hairline;
Color get kSurface => _activePalette.surface;
Color get kBackdrop => _activePalette.backdrop;

// Backwards-compatible aliases
Color get kPaper => _activePalette.surface;
Color get kBorder => _activePalette.hairline;

// Semantic accents (warm oatmeal & warm charcoal organic minimalism)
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
