import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import '../../data/media_store.dart';

// Dynamic light/dark palette tokens.
// `DeltaApp` calls `setDeltaDarkMode(...)` whenever effective brightness changes
// and marks the element tree dirty so every page updates immediately with zero drift.
bool _deltaIsDark = false;
bool get isDeltaDarkMode => _deltaIsDark;

void setDeltaDarkMode(bool isDark) {
  _deltaIsDark = isDark;
}

bool _deltaWeightIsKg = false;
bool get isWeightUnitKg => _deltaWeightIsKg;
String get weightUnitLabel => _deltaWeightIsKg ? 'kg' : '斤';

void setDeltaWeightUnit(String unit) {
  _deltaWeightIsKg = unit.trim().toLowerCase() == 'kg';
}

double jinToDisplayWeight(double jin) => _deltaWeightIsKg ? jin / 2.0 : jin;

double displayWeightToJin(double displayVal) =>
    _deltaWeightIsKg ? displayVal * 2.0 : displayVal;

String formatWeightNum(double jin, {int decimals = 1}) =>
    jinToDisplayWeight(jin).toStringAsFixed(decimals);

String formatWeight(double jin, {int decimals = 1, bool space = true}) =>
    '${formatWeightNum(jin, decimals: decimals)}${space ? ' ' : ''}$weightUnitLabel';

String formatWeightDeltaNum(double deltaJin, {int decimals = 1}) =>
    jinToDisplayWeight(deltaJin).abs().toStringAsFixed(decimals);

Color weightDeltaColor(double delta) =>
    delta < 0 ? kEmeraldAccent : (delta > 0 ? kDanger : kMuted);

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

Widget deltaTapTooltip({
  required String message,
  required Widget child,
  double? verticalOffset,
}) {
  return Tooltip(
    triggerMode: TooltipTriggerMode.tap,
    showDuration: const Duration(seconds: 4),
    preferBelow: true,
    verticalOffset: verticalOffset,
    message: message,
    child: child,
  );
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

Color get kCanvas => _deltaIsDark ? const Color(0xFF171513) : const Color(0xFFF7F4EF);
Color get kInk => _deltaIsDark ? const Color(0xFFF3ECE4) : const Color(0xFF2C241E);
Color get kOnInk => _deltaIsDark ? const Color(0xFF171513) : const Color(0xFFFBF9F6);
Color get kSub => _deltaIsDark ? const Color(0xFFA59A8F) : const Color(0xFF746960);
Color get kMuted => _deltaIsDark ? const Color(0xFF756B62) : const Color(0xFF9D9287);
Color get kHairline => _deltaIsDark ? const Color(0xFF2E2924) : const Color(0xFFE2D9CE);
Color get kSurface => _deltaIsDark ? const Color(0xFF24201C) : const Color(0xFFEAE3D9);
Color get kBackdrop => _deltaIsDark ? const Color(0xFF0E0D0C) : const Color(0xFFEFEAE2);

// Backwards-compatible aliases
Color get kPaper => kSurface;
Color get kBorder => kHairline;

// Semantic accents (warm oatmeal & warm charcoal organic minimalism)
Color get kAmberAccent => _deltaIsDark ? const Color(0xFFE07B52) : const Color(0xFFC96A42);
Color get kCobaltAccent => _deltaIsDark ? const Color(0xFF6B96B8) : const Color(0xFF4A6E8A);
Color get kEmeraldAccent => _deltaIsDark ? const Color(0xFF68A377) : const Color(0xFF4B7A58);
Color get kIndigoAccent => _deltaIsDark ? const Color(0xFF8E84B8) : const Color(0xFF635A8C);
Color get kDanger => _deltaIsDark ? const Color(0xFFE06C5A) : const Color(0xFFB84A39);

// Semantic soft badge, floating capsule nav & chart tokens
Color get kAmberSoftBg => _deltaIsDark ? const Color(0xFF291F19) : const Color(0xFFF5E9E0);
Color get kDraftBg => _deltaIsDark ? const Color(0xFF30221A) : const Color(0xFFF5E7DC);
Color get kDraftFg => _deltaIsDark ? const Color(0xFFE8926E) : const Color(0xFF9E4D2B);
Color get kDraftBorder => _deltaIsDark ? const Color(0xFF573828) : const Color(0xFFE7CCB9);
Color get kHighSodiumBg => _deltaIsDark ? const Color(0xFF301C19) : const Color(0xFFF6E5E2);
Color get kChartMuted => _deltaIsDark ? const Color(0xFF453E38) : const Color(0xFFC9BEB2);
Color get kSelectedSubAccent => _deltaIsDark ? const Color(0xFFC96A42) : const Color(0xFFE07B52);
Color get kSelectedBg => _deltaIsDark ? const Color(0xFFF3ECE4) : const Color(0xFF2C241E);
Color get kOnSelected => _deltaIsDark ? const Color(0xFF171513) : const Color(0xFFFBF9F6);
Color get kSelectedBorder => _deltaIsDark ? const Color(0xFFF3ECE4) : const Color(0xFF2C241E);
Color get kSettingsIconBg => _deltaIsDark ? const Color(0xFF24201C) : const Color(0xFFEAE3D9);
Color get kSettingsIconFg => _deltaIsDark ? const Color(0xFFF3ECE4) : const Color(0xFF2C241E);
Color get kTooltipBg => _deltaIsDark ? const Color(0xFF24201C) : const Color(0xFFEAE3D9);
Color get kTooltipBorder => _deltaIsDark ? const Color(0xFF2E2924) : const Color(0xFFE2D9CE);

// App-wide typography routing:
// 1. JetBrainsMonoDigits maps only U+0030-0039 -> metrics, timestamps, calendars, charts.
// 2. Prose font (Inter + MiSans) -> natural Chinese/English body text & AI review Markdown.
const String kAppFontFamily = 'JetBrainsMonoDigits';
const List<String> kAppFontFallback = ['Inter', 'MiSans'];
const String kProseFontFamily = 'Inter';
const List<String> kProseFontFallback = ['MiSans'];
const String kMonoFontFamily = 'JetBrainsMono';

const List<FontFeature> kTabularFigures = [FontFeature.tabularFigures()];

String localTodayIso() => fmtIsoDate(DateTime.now());

String localOffsetIso(int deltaDays) =>
    fmtIsoDate(DateTime.now().add(Duration(days: deltaDays)));

String fmtIsoDate(DateTime dt) =>
    '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';

String formatMonthLabel(String isoDate) {
  final dt = DateTime.tryParse(isoDate) ?? DateTime.now();
  return '${dt.year}年${dt.month}月';
}

String formatDayHeading(String isoDate) {
  final today = localTodayIso();
  final yesterday = localOffsetIso(-1);
  if (isoDate.length < 10) return isoDate;
  final mm = int.tryParse(isoDate.substring(5, 7)) ?? 0;
  final dd = int.tryParse(isoDate.substring(8, 10)) ?? 0;
  final short = '$mm月$dd日';
  if (isoDate == today) return '$short · 今天';
  if (isoDate == yesterday) return '$short · 昨天';
  return short;
}

String formatCommaInt(int value) {
  final neg = value < 0;
  final s = value.abs().toString();
  final buf = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    final posFromRight = s.length - i;
    if (i > 0 && posFromRight % 3 == 0) buf.write(',');
    buf.write(s[i]);
  }
  return neg ? '-$buf' : buf.toString();
}

/// Monochrome delta triangle mark from prototype header
class DeltaLogoBadge extends StatelessWidget {
  final double size;

  const DeltaLogoBadge({super.key, this.size = 24});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: kInk,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Center(
        child: SizedBox(
          width: size * 0.54,
          height: size * 0.54,
          child: CustomPaint(painter: _DeltaTrianglePainter(kOnInk)),
        ),
      ),
    );
  }
}

class _DeltaTrianglePainter extends CustomPainter {
  final Color color;

  const _DeltaTrianglePainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.9
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final path = Path()
      ..moveTo(size.width * 0.5, size.height * 0.14)
      ..lineTo(size.width * 0.12, size.height * 0.86)
      ..lineTo(size.width * 0.88, size.height * 0.86)
      ..close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _DeltaTrianglePainter oldDelegate) => oldDelegate.color != color;
}

/// Stylized workout trajectory mini-curve matching prototype SVG
class WorkoutRouteThumb extends StatelessWidget {
  final int seed;
  final double width;
  final double height;

  const WorkoutRouteThumb({
    super.key,
    this.seed = 0,
    this.width = 44,
    this.height = 30,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: height,
      child: CustomPaint(painter: _RouteSparkPainter(seed: seed, isDark: isDeltaDarkMode)),
    );
  }
}

class _RouteSparkPainter extends CustomPainter {
  final int seed;
  final bool isDark;

  _RouteSparkPainter({required this.seed, this.isDark = false});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final p = Path();
    final variant = seed.abs() % 3;
    final start = Offset(w * 0.10, h * 0.82);
    final end = Offset(w * 0.90, h * 0.20);

    p.moveTo(start.dx, start.dy);
    if (variant == 0) {
      p.cubicTo(w * 0.32, h * 0.70, w * 0.57, h * 0.46, end.dx, end.dy);
    } else if (variant == 1) {
      p.lineTo(w * 0.41, h * 0.56);
      p.cubicTo(w * 0.25, h * 0.50, w * 0.32, h * 0.33, w * 0.52, h * 0.40);
      p.lineTo(end.dx, end.dy);
    } else {
      p.cubicTo(w * 0.24, h * 0.62, w * 0.40, h * 0.75, w * 0.52, h * 0.46);
      p.cubicTo(w * 0.64, h * 0.24, w * 0.77, h * 0.42, end.dx, end.dy);
    }

    canvas.drawPath(
      p,
      Paint()
        ..color = kCobaltAccent
        ..strokeWidth = 2.2
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawCircle(start, 2.3, Paint()..color = kInk);
    canvas.drawCircle(end, 2.3, Paint()..color = kCobaltAccent);
  }

  @override
  bool shouldRepaint(covariant _RouteSparkPainter oldDelegate) =>
      oldDelegate.seed != seed || oldDelegate.isDark != isDark;
}

class DateFilterBar extends StatelessWidget {
  final String selectedDate;
  final ValueChanged<String> onSelectDate;
  final Set<String> activeDates;
  final String allLabel;

  const DateFilterBar({
    super.key,
    required this.selectedDate,
    required this.onSelectDate,
    required this.activeDates,
    this.allLabel = '全部日期',
  });

  @override
  Widget build(BuildContext context) {
    final today = localTodayIso();
    final yesterday = localOffsetIso(-1);
    final isCustom =
        selectedDate != 'all' && selectedDate != today && selectedDate != yesterday;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _pill(
            label: '今天',
            active: selectedDate == today,
            onTap: () => onSelectDate(today),
          ),
          const SizedBox(width: 6),
          _pill(
            label: '昨天',
            active: selectedDate == yesterday,
            onTap: () => onSelectDate(yesterday),
          ),
          const SizedBox(width: 6),
          _pill(
            icon: Icons.calendar_today_outlined,
            label: isCustom ? selectedDate.substring(5) : '日历',
            active: isCustom,
            onTap: () async {
              final initial = DateTime.tryParse(
                    selectedDate == 'all' ? today : selectedDate,
                  ) ??
                  DateTime.now();
              final picked = await showDatePicker(
                context: context,
                initialDate: initial,
                firstDate: DateTime(2024),
                lastDate: DateTime.now().add(const Duration(days: 30)),
                selectableDayPredicate: (_) => true,
              );
              if (picked != null) {
                onSelectDate(fmtIsoDate(picked));
              }
            },
          ),
          const SizedBox(width: 6),
          _pill(
            label: allLabel,
            active: selectedDate == 'all',
            onTap: () => onSelectDate('all'),
          ),
          if (activeDates.isNotEmpty) ...[
            const SizedBox(width: 10),
            Text(
              '有记录 ${activeDates.length} 天',
              style: TextStyle(fontSize: 11.5, color: kMuted),
            ),
          ],
        ],
      ),
    );
  }

  Widget _pill({
    required String label,
    required bool active,
    required VoidCallback onTap,
    IconData? icon,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        height: 34,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: active ? kInk : kSurface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: active ? kInk : kHairline),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 13.5, color: active ? kOnInk : kSub),
              const SizedBox(width: 5),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                color: active ? kOnInk : kInk,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class MarkdownBubble extends StatelessWidget {
  final String content;
  final TextStyle? baseStyle;

  const MarkdownBubble({super.key, required this.content, this.baseStyle});

  @override
  Widget build(BuildContext context) {
    final style = baseStyle ??
        TextStyle(
          fontFamily: kProseFontFamily,
          fontFamilyFallback: kProseFontFallback,
          fontSize: 15,
          height: 1.6,
          color: kInk,
        );
    return MarkdownBody(
      data: content,
      selectable: true,
      styleSheet: MarkdownStyleSheet(
        p: style,
        strong: style.copyWith(fontWeight: FontWeight.w700),
        listBullet: style,
        h1: style.copyWith(fontSize: 15, fontWeight: FontWeight.w700),
        h2: style.copyWith(fontSize: 14, fontWeight: FontWeight.w700),
        h3: style.copyWith(fontSize: 13.5, fontWeight: FontWeight.w600),
        code: style.copyWith(
          fontFamily: kMonoFontFamily,
          fontFamilyFallback: kAppFontFallback,
          fontSize: 12,
          backgroundColor: kBackdrop,
        ),
        blockquoteDecoration: BoxDecoration(
          border: Border(left: BorderSide(color: kMuted, width: 3)),
        ),
      ),
    );
  }
}

class LocalMediaThumb extends StatelessWidget {
  final MediaStore media;
  final String relativeUrl;
  final List<String>? galleryUrls;
  final double size;
  final double borderRadius;
  final VoidCallback? onTap;

  const LocalMediaThumb({
    super.key,
    required this.media,
    required this.relativeUrl,
    this.galleryUrls,
    this.size = 52,
    this.borderRadius = 12,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final file = media.resolveFile(relativeUrl);
    final dpr = MediaQuery.devicePixelRatioOf(context).clamp(1.0, 3.0);
    final decodePx = (size * dpr).round().clamp(48, 512);

    return InkWell(
      onTap: onTap ??
          () {
            if (galleryUrls != null && galleryUrls!.length > 1) {
              final files = <File>[];
              var initialIdx = 0;
              for (final u in galleryUrls!) {
                final f = media.resolveFile(u);
                if (f != null && f.existsSync()) {
                  if (u == relativeUrl) initialIdx = files.length;
                  files.add(f);
                }
              }
              if (files.isNotEmpty) {
                showImageGalleryLightbox(context, files, initialIndex: initialIdx);
                return;
              }
            }
            if (file != null && file.existsSync()) {
              showImageLightbox(context, file);
            }
          },
      borderRadius: BorderRadius.circular(borderRadius),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: kSurface,
            border: Border.all(color: kHairline),
            borderRadius: BorderRadius.circular(borderRadius),
          ),
          child: file != null
              ? Image.file(
                  file,
                  fit: BoxFit.cover,
                  cacheWidth: decodePx,
                  cacheHeight: decodePx,
                  errorBuilder: (_, _, _) => Center(
                    child: Icon(Icons.broken_image_outlined, size: 18, color: kMuted),
                  ),
                )
              : Center(
                  child: Icon(Icons.broken_image_outlined, size: 18, color: kMuted),
                ),
        ),
      ),
    );
  }
}

Future<void> showImageLightbox(BuildContext context, File imageFile) {
  return showImageGalleryLightbox(context, [imageFile], initialIndex: 0);
}

Future<void> showImageGalleryLightbox(
  BuildContext context,
  List<File> imageFiles, {
  int initialIndex = 0,
}) {
  if (imageFiles.isEmpty) return Future<void>.value();
  final safeInitial = initialIndex.clamp(0, imageFiles.length - 1);
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.90),
    builder: (ctx) => _ImageGalleryLightboxDialog(
      files: imageFiles,
      initialIndex: safeInitial,
    ),
  );
}

class _ImageGalleryLightboxDialog extends StatefulWidget {
  final List<File> files;
  final int initialIndex;

  const _ImageGalleryLightboxDialog({
    required this.files,
    required this.initialIndex,
  });

  @override
  State<_ImageGalleryLightboxDialog> createState() => _ImageGalleryLightboxDialogState();
}

class _ImageGalleryLightboxDialogState extends State<_ImageGalleryLightboxDialog> {
  late final PageController _pageCtrl;
  late int _currentIndex;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    _pageCtrl = PageController(initialPage: widget.initialIndex);
  }

  @override
  void dispose() {
    _pageCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final total = widget.files.length;
    return GestureDetector(
      onTap: () => Navigator.of(context).pop(),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Stack(
            children: [
              PageView.builder(
                controller: _pageCtrl,
                itemCount: total,
                onPageChanged: (idx) => setState(() => _currentIndex = idx),
                itemBuilder: (_, idx) => Center(
                  child: InteractiveViewer(
                    minScale: 0.8,
                    maxScale: 4.0,
                    child: Image.file(
                      widget.files[idx],
                      errorBuilder: (_, _, _) => const Icon(
                        Icons.broken_image_outlined,
                        size: 44,
                        color: Colors.white54,
                      ),
                    ),
                  ),
                ),
              ),
              if (total > 1)
                Positioned(
                  top: 16,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '${_currentIndex + 1} / $total',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                          fontFeatures: kTabularFigures,
                        ),
                      ),
                    ),
                  ),
                ),
              Positioned(
                top: 12,
                right: 12,
                child: IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.white.withValues(alpha: 0.2),
                  ),
                  icon: const Icon(Icons.close, color: Colors.white),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<int?> showIosIntWheelPicker(
  BuildContext context, {
  required String title,
  required int initialValue,
  required int min,
  required int max,
  int step = 1,
  required String unit,
  bool initialKeyboardMode = false,
}) {
  return showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    backgroundColor: kCanvas,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => _IosIntWheelSheet(
      title: title,
      initialValue: initialValue,
      min: min,
      max: max,
      step: step,
      unit: unit,
      initialKeyboardMode: initialKeyboardMode,
    ),
  );
}

Future<double?> showIosDecimalWheelPicker(
  BuildContext context, {
  required String title,
  required double initialValue,
  required int minWhole,
  required int maxWhole,
  required String unit,
  List<int> decimals = const [0, 1, 2, 3, 4, 5, 6, 7, 8, 9],
  bool initialKeyboardMode = false,
}) {
  return showModalBottomSheet<double>(
    context: context,
    isScrollControlled: true,
    backgroundColor: kCanvas,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => _IosDecimalWheelSheet(
      title: title,
      initialValue: initialValue,
      minWhole: minWhole,
      maxWhole: maxWhole,
      unit: unit,
      decimals: decimals,
      initialKeyboardMode: initialKeyboardMode,
    ),
  );
}

class _IosIntWheelSheet extends StatefulWidget {
  final String title;
  final int initialValue;
  final int min;
  final int max;
  final int step;
  final String unit;
  final bool initialKeyboardMode;

  const _IosIntWheelSheet({
    required this.title,
    required this.initialValue,
    required this.min,
    required this.max,
    required this.step,
    required this.unit,
    this.initialKeyboardMode = false,
  });

  @override
  State<_IosIntWheelSheet> createState() => _IosIntWheelSheetState();
}

class _IosIntWheelSheetState extends State<_IosIntWheelSheet> {
  late final List<int> _values;
  late final FixedExtentScrollController _ctrl;
  late final TextEditingController _numCtrl;
  late int _selectedIdx;
  bool _keyboardMode = false;

  @override
  void initState() {
    super.initState();
    _values = [
      for (var v = widget.min; v <= widget.max; v += widget.step) v,
    ];
    final clamped = widget.initialValue.clamp(widget.min, widget.max);
    if (!_values.contains(clamped)) {
      _values
        ..add(clamped)
        ..sort();
    }
    _selectedIdx = _values.indexOf(clamped);
    _ctrl = FixedExtentScrollController(initialItem: _selectedIdx);
    _numCtrl = TextEditingController(text: '${_values[_selectedIdx]}');
    _keyboardMode = widget.initialKeyboardMode;
    if (_keyboardMode) {
      _numCtrl.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _numCtrl.text.length,
      );
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _numCtrl.dispose();
    super.dispose();
  }

  void _confirm() {
    if (_keyboardMode) {
      final parsed = int.tryParse(_numCtrl.text.trim()) ??
          double.tryParse(_numCtrl.text.trim())?.round();
      final out = (parsed ?? _values[_selectedIdx]).clamp(widget.min, widget.max);
      Navigator.of(context).pop(out);
      return;
    }
    Navigator.of(context).pop(_values[_selectedIdx]);
  }

  void _toggleKeyboardMode() {
    setState(() {
      if (!_keyboardMode) {
        _numCtrl.text = '${_values[_selectedIdx]}';
        _numCtrl.selection = TextSelection(
          baseOffset: 0,
          extentOffset: _numCtrl.text.length,
        );
        _keyboardMode = true;
      } else {
        final parsed = int.tryParse(_numCtrl.text.trim()) ??
            double.tryParse(_numCtrl.text.trim())?.round();
        if (parsed != null) {
          final clamped = parsed.clamp(widget.min, widget.max);
          if (!_values.contains(clamped)) {
            _values
              ..add(clamped)
              ..sort();
          }
          _selectedIdx = _values.indexOf(clamped);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (_ctrl.hasClients) _ctrl.jumpToItem(_selectedIdx);
          });
        }
        _keyboardMode = false;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return _IosWheelContainer(
      title: widget.title,
      keyboardMode: _keyboardMode,
      onToggleKeyboard: _toggleKeyboardMode,
      onConfirm: _confirm,
      child: _keyboardMode
          ? _IosWheelKeyboardInput(
              controller: _numCtrl,
              unit: widget.unit,
              decimal: false,
              onSubmitted: _confirm,
            )
          : Stack(
              alignment: Alignment.center,
              children: [
                IgnorePointer(
                  child: Container(
                    height: 40,
                    decoration: BoxDecoration(
                      color: kSurface,
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
                CupertinoPicker(
                  scrollController: _ctrl,
                  itemExtent: 40,
                  useMagnifier: true,
                  magnification: 1.06,
                  squeeze: 1.15,
                  selectionOverlay: const SizedBox.shrink(),
                  onSelectedItemChanged: (idx) => setState(() => _selectedIdx = idx),
                  children: [
                    for (final v in _values)
                      Center(
                        child: Text(
                          '$v ${widget.unit}',
                          style: TextStyle(
                            fontFamily: kAppFontFamily,
                            fontFamilyFallback: kAppFontFallback,
                            fontSize: 20,
                            fontWeight: FontWeight.w500,
                            color: kInk,
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
    );
  }
}

class _IosDecimalWheelSheet extends StatefulWidget {
  final String title;
  final double initialValue;
  final int minWhole;
  final int maxWhole;
  final String unit;
  final List<int> decimals;
  final bool initialKeyboardMode;

  const _IosDecimalWheelSheet({
    required this.title,
    required this.initialValue,
    required this.minWhole,
    required this.maxWhole,
    required this.unit,
    required this.decimals,
    this.initialKeyboardMode = false,
  });

  @override
  State<_IosDecimalWheelSheet> createState() => _IosDecimalWheelSheetState();
}

class _IosDecimalWheelSheetState extends State<_IosDecimalWheelSheet> {
  late final FixedExtentScrollController _wholeCtrl;
  late final FixedExtentScrollController _decCtrl;
  late final TextEditingController _numCtrl;
  late int _wholeIdx;
  late int _decIdx;
  bool _keyboardMode = false;

  void _syncIndicesFromValue(double v) {
    final clamped = v.clamp(
      widget.minWhole.toDouble(),
      widget.maxWhole + (widget.decimals.last / 10.0),
    );
    var whole = clamped.floor();
    var decDigit = ((clamped - whole) * 10).round();
    if (decDigit >= 10) {
      whole = (whole + 1).clamp(widget.minWhole, widget.maxWhole);
      decDigit = 0;
    }
    _wholeIdx = (whole - widget.minWhole).clamp(0, widget.maxWhole - widget.minWhole);
    var bestDecIdx = 0;
    var bestDiff = 99;
    for (var i = 0; i < widget.decimals.length; i++) {
      final d = (widget.decimals[i] - decDigit).abs();
      if (d < bestDiff) {
        bestDiff = d;
        bestDecIdx = i;
      }
    }
    _decIdx = bestDecIdx;
  }

  double get _currentWheelValue {
    final whole = widget.minWhole + _wholeIdx;
    final dec = widget.decimals[_decIdx];
    return double.parse('$whole.$dec');
  }

  @override
  void initState() {
    super.initState();
    _syncIndicesFromValue(widget.initialValue);
    _wholeCtrl = FixedExtentScrollController(initialItem: _wholeIdx);
    _decCtrl = FixedExtentScrollController(initialItem: _decIdx);
    _numCtrl = TextEditingController(
      text: widget.initialValue.toStringAsFixed(1),
    );
    _keyboardMode = widget.initialKeyboardMode;
    if (_keyboardMode) {
      _numCtrl.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _numCtrl.text.length,
      );
    }
  }

  @override
  void dispose() {
    _wholeCtrl.dispose();
    _decCtrl.dispose();
    _numCtrl.dispose();
    super.dispose();
  }

  void _confirm() {
    if (_keyboardMode) {
      final parsed = double.tryParse(_numCtrl.text.trim());
      if (parsed != null) {
        final maxAllowed = widget.maxWhole + 0.99;
        final out = parsed.clamp(widget.minWhole.toDouble(), maxAllowed);
        Navigator.of(context).pop(double.parse(out.toStringAsFixed(2)));
        return;
      }
    }
    Navigator.of(context).pop(_currentWheelValue);
  }

  void _toggleKeyboardMode() {
    setState(() {
      if (!_keyboardMode) {
        _numCtrl.text = _currentWheelValue.toStringAsFixed(1);
        _numCtrl.selection = TextSelection(
          baseOffset: 0,
          extentOffset: _numCtrl.text.length,
        );
        _keyboardMode = true;
      } else {
        final parsed = double.tryParse(_numCtrl.text.trim());
        if (parsed != null) {
          _syncIndicesFromValue(parsed);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (_wholeCtrl.hasClients) _wholeCtrl.jumpToItem(_wholeIdx);
            if (_decCtrl.hasClients) _decCtrl.jumpToItem(_decIdx);
          });
        }
        _keyboardMode = false;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final wholeCount = widget.maxWhole - widget.minWhole + 1;
    return _IosWheelContainer(
      title: widget.title,
      keyboardMode: _keyboardMode,
      onToggleKeyboard: _toggleKeyboardMode,
      onConfirm: _confirm,
      child: _keyboardMode
          ? _IosWheelKeyboardInput(
              controller: _numCtrl,
              unit: widget.unit,
              decimal: true,
              onSubmitted: _confirm,
            )
          : Stack(
              alignment: Alignment.center,
              children: [
                IgnorePointer(
                  child: Container(
                    height: 40,
                    decoration: BoxDecoration(
                      color: kSurface,
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
                Row(
                  children: [
                    const SizedBox(width: 24),
                    Expanded(
                      flex: 2,
                      child: CupertinoPicker.builder(
                        scrollController: _wholeCtrl,
                        itemExtent: 40,
                        useMagnifier: true,
                        magnification: 1.06,
                        squeeze: 1.15,
                        selectionOverlay: const SizedBox.shrink(),
                        childCount: wholeCount,
                        onSelectedItemChanged: (idx) => setState(() => _wholeIdx = idx),
                        itemBuilder: (_, idx) => Center(
                          child: Text(
                            '${widget.minWhole + idx}',
                            style: TextStyle(
                              fontFamily: kAppFontFamily,
                              fontFamilyFallback: kAppFontFallback,
                              fontSize: 21,
                              fontWeight: FontWeight.w600,
                              color: kInk,
                              fontFeatures: kTabularFigures,
                            ),
                          ),
                        ),
                      ),
                    ),
                    Text(
                      '.',
                      style: TextStyle(
                        fontFamily: kAppFontFamily,
                        fontFamilyFallback: kAppFontFallback,
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        color: kInk,
                      ),
                    ),
                    Expanded(
                      flex: 1,
                      child: CupertinoPicker(
                        scrollController: _decCtrl,
                        itemExtent: 40,
                        useMagnifier: true,
                        magnification: 1.06,
                        squeeze: 1.15,
                        selectionOverlay: const SizedBox.shrink(),
                        onSelectedItemChanged: (idx) => setState(() => _decIdx = idx),
                        children: [
                          for (final d in widget.decimals)
                            Center(
                              child: Text(
                                '$d',
                                style: TextStyle(
                                  fontFamily: kAppFontFamily,
                                  fontFamilyFallback: kAppFontFallback,
                                  fontSize: 21,
                                  fontWeight: FontWeight.w500,
                                  color: kInk,
                                  fontFeatures: kTabularFigures,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(right: 28),
                      child: Text(
                        widget.unit,
                        style: TextStyle(
                          fontFamily: kAppFontFamily,
                          fontFamilyFallback: kAppFontFallback,
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                          color: kSub,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
    );
  }
}

class _IosWheelKeyboardInput extends StatelessWidget {
  final TextEditingController controller;
  final String unit;
  final bool decimal;
  final VoidCallback onSubmitted;

  const _IosWheelKeyboardInput({
    required this.controller,
    required this.unit,
    required this.decimal,
    required this.onSubmitted,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        decoration: BoxDecoration(
          color: kSurface,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
              Expanded(
                child: TextField(
                  controller: controller,
                  autofocus: true,
                  textAlign: TextAlign.right,
                  keyboardType: TextInputType.numberWithOptions(decimal: decimal),
                  onSubmitted: (_) => onSubmitted(),
                  style: TextStyle(
                    fontFamily: kAppFontFamily,
                    fontFamilyFallback: kAppFontFallback,
                    fontSize: 26,
                    fontWeight: FontWeight.w700,
                    color: kInk,
                    fontFeatures: kTabularFigures,
                  ),
                  decoration: InputDecoration.collapsed(
                    hintText: '输入数值',
                    hintStyle: TextStyle(fontSize: 18, color: kMuted),
                  ),
                ),
              ),
            const SizedBox(width: 10),
            Text(
              unit,
              style: TextStyle(
                fontFamily: kAppFontFamily,
                fontFamilyFallback: kAppFontFallback,
                fontSize: 16,
                fontWeight: FontWeight.w500,
                color: kSub,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _IosWheelContainer extends StatelessWidget {
  final String title;
  final bool keyboardMode;
  final VoidCallback onToggleKeyboard;
  final VoidCallback onConfirm;
  final Widget child;

  const _IosWheelContainer({
    required this.title,
    required this.keyboardMode,
    required this.onToggleKeyboard,
    required this.onConfirm,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 14, 20, 20 + bottomInset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: kHairline,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: kInk,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  onPressed: onToggleKeyboard,
                  tooltip: keyboardMode ? '切回滚轮' : '切换键盘',
                  visualDensity: VisualDensity.compact,
                  style: IconButton.styleFrom(
                    backgroundColor: kSurface,
                    foregroundColor: kSub,
                    minimumSize: const Size(34, 34),
                    padding: const EdgeInsets.all(7),
                  ),
                  icon: Icon(
                    keyboardMode
                        ? Icons.tune_rounded
                        : Icons.keyboard_alt_outlined,
                    size: 18,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SizedBox(height: keyboardMode ? 112 : 204, child: child),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: kSub,
                      side: BorderSide(color: kHairline),
                      minimumSize: const Size(0, 44),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text('取消'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: onConfirm,
                    style: FilledButton.styleFrom(
                      backgroundColor: kInk,
                      foregroundColor: kOnInk,
                      minimumSize: const Size(0, 44),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text(
                      '确定',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

void showAppToast(
  BuildContext context,
  String message, {
  bool isError = false,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: isError ? Colors.white : kEmeraldAccent,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                message,
                style: TextStyle(fontSize: 13.5, color: isError ? Colors.white : kOnInk),
              ),
            ),
          ],
        ),
        backgroundColor: isError ? kDanger : kInk,
        behavior: SnackBarBehavior.floating,
        elevation: 6,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        margin: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        duration: Duration(seconds: isError ? 4 : 2),
      ),
    );
}
