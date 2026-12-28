import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import '../../data/media_store.dart';
import 'delta_theme.dart';

export 'delta_theme.dart';
export 'wheel_pickers.dart';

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
    final palette = DeltaPalette.of(context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: palette.ink,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Center(
        child: SizedBox(
          width: size * 0.54,
          height: size * 0.54,
          child: CustomPaint(painter: _DeltaTrianglePainter(palette.onInk)),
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
  bool shouldRepaint(covariant _DeltaTrianglePainter oldDelegate) =>
      oldDelegate.color != color;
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
    final palette = DeltaPalette.of(context);
    return SizedBox(
      width: width,
      height: height,
      child: CustomPaint(
        painter: _RouteSparkPainter(
          seed: seed,
          inkColor: palette.ink,
          accentColor: palette.cobaltAccent,
        ),
      ),
    );
  }
}

class _RouteSparkPainter extends CustomPainter {
  final int seed;
  final Color inkColor;
  final Color accentColor;

  _RouteSparkPainter({
    required this.seed,
    required this.inkColor,
    required this.accentColor,
  });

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
        ..color = accentColor
        ..strokeWidth = 2.2
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawCircle(start, 2.3, Paint()..color = inkColor);
    canvas.drawCircle(end, 2.3, Paint()..color = accentColor);
  }

  @override
  bool shouldRepaint(covariant _RouteSparkPainter oldDelegate) =>
      oldDelegate.seed != seed ||
      oldDelegate.inkColor != inkColor ||
      oldDelegate.accentColor != accentColor;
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
    final palette = DeltaPalette.of(context);
    final today = localTodayIso();
    final yesterday = localOffsetIso(-1);
    final isCustom =
        selectedDate != 'all' && selectedDate != today && selectedDate != yesterday;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _pill(
            palette: palette,
            label: '今天',
            active: selectedDate == today,
            onTap: () => onSelectDate(today),
          ),
          const SizedBox(width: 6),
          _pill(
            palette: palette,
            label: '昨天',
            active: selectedDate == yesterday,
            onTap: () => onSelectDate(yesterday),
          ),
          const SizedBox(width: 6),
          _pill(
            palette: palette,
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
            palette: palette,
            label: allLabel,
            active: selectedDate == 'all',
            onTap: () => onSelectDate('all'),
          ),
          if (activeDates.isNotEmpty) ...[
            const SizedBox(width: 10),
            Text(
              '有记录 ${activeDates.length} 天',
              style: TextStyle(fontSize: 11.5, color: palette.muted),
            ),
          ],
        ],
      ),
    );
  }

  Widget _pill({
    required DeltaPalette palette,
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
          color: active ? palette.ink : palette.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: active ? palette.ink : palette.hairline),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 13.5, color: active ? palette.onInk : palette.sub),
              const SizedBox(width: 5),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                color: active ? palette.onInk : palette.ink,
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
    final palette = DeltaPalette.of(context);
    final style = baseStyle ??
        TextStyle(
          fontFamily: kProseFontFamily,
          fontFamilyFallback: kProseFontFallback,
          fontSize: 15,
          height: 1.6,
          color: palette.ink,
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
          backgroundColor: palette.backdrop,
        ),
        blockquoteDecoration: BoxDecoration(
          border: Border(left: BorderSide(color: palette.muted, width: 3)),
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
    final palette = DeltaPalette.of(context);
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
            color: palette.surface,
            border: Border.all(color: palette.hairline),
            borderRadius: BorderRadius.circular(borderRadius),
          ),
          child: file != null
              ? Image.file(
                  file,
                  fit: BoxFit.cover,
                  cacheWidth: decodePx,
                  cacheHeight: decodePx,
                  errorBuilder: (_, _, _) => Center(
                    child: Icon(Icons.broken_image_outlined, size: 18, color: palette.muted),
                  ),
                )
              : Center(
                  child: Icon(Icons.broken_image_outlined, size: 18, color: palette.muted),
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
  State<_ImageGalleryLightboxDialog> createState() =>
      _ImageGalleryLightboxDialogState();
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

void showAppToast(
  BuildContext context,
  String message, {
  bool isError = false,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  final palette = DeltaPalette.of(context);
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
                color: isError ? Colors.white : palette.emeraldAccent,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                message,
                style: TextStyle(
                  fontSize: 13.5,
                  color: isError ? Colors.white : palette.onInk,
                ),
              ),
            ),
          ],
        ),
        backgroundColor: isError ? palette.danger : palette.ink,
        behavior: SnackBarBehavior.floating,
        elevation: 6,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        margin: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        duration: Duration(seconds: isError ? 4 : 2),
        persist: false,
      ),
    );
}

/// Floating SnackBar with an undo action that auto-dismisses after [duration].
/// Flutter 3.32+ defaults `persist = action != null`, pinning undo toasts
/// forever unless `persist: false` is set explicitly.
bool showUndoToast(
  BuildContext context,
  String message, {
  required VoidCallback onUndo,
  String actionLabel = '撤销',
  Duration duration = const Duration(seconds: 4),
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return false;
  final palette = DeltaPalette.of(context);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: TextStyle(fontSize: 13.5, color: palette.onInk),
        ),
        backgroundColor: palette.ink,
        behavior: SnackBarBehavior.floating,
        elevation: 6,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        margin: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        duration: duration,
        persist: false,
        action: SnackBarAction(
          label: actionLabel,
          textColor: palette.selectedSubAccent,
          onPressed: onUndo,
        ),
      ),
    );
  return true;
}
