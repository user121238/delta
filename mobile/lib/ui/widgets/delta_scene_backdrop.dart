import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../models/delta_models.dart';
import 'delta_theme.dart';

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

  static DeltaSceneTokens of(DeltaPalette palette) {
    final isChestnut = palette.style == DeltaThemeStyle.chestnut;
    final isDark = palette.isDark;
    if (isChestnut) {
      if (isDark) {
        return const DeltaSceneTokens(
          heroInk: Color(0xFFFFF2D6),
          heroSub: Color(0xFFF7D9B6),
          heroDigitColor: Color(0xFFFFC487),
          flameColor: Color(0xFFFFAD65),
          glassBg: Color(0xD8402D35),
          glassBorder: Color(0x52F4D6BA),
          glassDivider: Color(0x3DF7D9B6),
          numberBubbleBg: Color(0xDE3D2A2F),
          numberBubbleBorder: Color(0x4FF4D6BA),
          numberBubbleShadow: Color(0x33000000),
          headerChipBg: Color(0xBF402D35),
          headerChipBorder: Color(0x4DF4D6BA),
        );
      }
      return const DeltaSceneTokens(
        heroInk: Color(0xFF4D301F),
        heroSub: Color(0xFF795130),
        heroDigitColor: Color(0xFF98440D),
        flameColor: Color(0xFFEF8628),
        glassBg: Color(0xE8FFFDF2),
        glassBorder: Color(0xFFFFFDF7),
        glassDivider: Color(0x38795130),
        numberBubbleBg: Color(0xF0FFFDF6),
        numberBubbleBorder: Color(0xFFFFFDF7),
        numberBubbleShadow: Color(0x18894416),
        headerChipBg: Color(0xDEFFFDF2),
        headerChipBorder: Color(0xFFFFFDF7),
      );
    }

    // 山岚 · 浮光
    if (isDark) {
      return const DeltaSceneTokens(
        heroInk: Color(0xFFF0F6FF),
        heroSub: Color(0xFFC5DCF5),
        heroDigitColor: Color(0xFFF0F6FF),
        flameColor: Color(0xFF96D7FF),
        glassBg: Color(0xC2132E51),
        glassBorder: Color(0x4DD3E6FF),
        glassDivider: Color(0x3BC5DCF5),
        numberBubbleBg: Colors.transparent,
        numberBubbleBorder: Colors.transparent,
        numberBubbleShadow: Colors.transparent,
        headerChipBg: Color(0xB3132E51),
        headerChipBorder: Color(0x47D3E6FF),
      );
    }
    return const DeltaSceneTokens(
      heroInk: Color(0xFF103156),
      heroSub: Color(0xFF23466A),
      heroDigitColor: Color(0xFF103156),
      flameColor: Color(0xFF1277E5),
      glassBg: Color(0xD8FFFFFF),
      glassBorder: Color(0xF0FFFFFF),
      glassDivider: Color(0x3B23466A),
      numberBubbleBg: Colors.transparent,
      numberBubbleBorder: Colors.transparent,
      numberBubbleShadow: Colors.transparent,
      headerChipBg: Color(0xD8FFFFFF),
      headerChipBorder: Color(0xF0FFFFFF),
    );
  }
}

/// Pure static dual-theme scenic illustration layer (山岚湖光 / 暖坡小栗).
/// - Zero timers, zero DB/network access, zero gesture or accessibility noise.
/// - Sun/moon and Xiao Li stay strictly proportional (never stretched on wide views).
class DeltaSceneBackdrop extends StatelessWidget {
  final DeltaThemeStyle style;
  final bool isDark;
  final bool compact;
  final bool banner;

  const DeltaSceneBackdrop({
    super.key,
    required this.style,
    required this.isDark,
    this.compact = false,
    this.banner = false,
  });

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: CustomPaint(
            key: ValueKey('delta-scene-${style.code}-${isDark ? 'dark' : 'light'}'),
            painter: style == DeltaThemeStyle.chestnut
                ? _MeadowXiaoLiPainter(isDark: isDark, compact: compact, banner: banner)
                : _MountainLakePainter(isDark: isDark, compact: compact, banner: banner),
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// 1. 山岚 · 浮光 — Alpine snow peaks, misty pine shoreline, lake reflection
// ============================================================================
class _MountainLakePainter extends CustomPainter {
  final bool isDark;
  final bool compact;
  final bool banner;

  _MountainLakePainter({
    required this.isDark,
    required this.compact,
    this.banner = false,
  });

  static const _dayColors = [
    Color(0xFF9CCFFB), // 0 sky top
    Color(0xFFD1ECFF), // 1 sky mid
    Color(0xFFFFF5DF), // 2 sky horizon
    Color(0xFFA0CEEF), // 3 far mountain
    Color(0xFF72B3E7), // 4 mid ridge
    Color(0xFF488DCC), // 5 near ridge
    Color(0xFF276AAE), // 6 far bank / pines
    Color(0xFF12477E), // 7 foreground bank / pines
    Color(0xFFA0DCF3), // 8 lake top
    Color(0xFF4DA3D7), // 9 lake bottom
    Color(0xFFFFFBE3), // 10 sun
  ];

  static const _nightColors = [
    Color(0xFF111E43),
    Color(0xFF274679),
    Color(0xFF736E99),
    Color(0xFF476396),
    Color(0xFF34517E),
    Color(0xFF2A4169),
    Color(0xFF1B3158),
    Color(0xFF102441),
    Color(0xFF5284AC),
    Color(0xFF203E65),
    Color(0xFFFFF5D3),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final c = isDark ? _nightColors : _dayColors;
    final w = size.width;
    final h = size.height;
    final sy = h / 320.0;
    final wide = w >= 740;
    final r = _SceneRng(592);

    final fullRect = Rect.fromLTWH(0, 0, w, h);

    // 1. Sky gradient
    canvas.drawRect(
      fullRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [c[0], c[1], c[2]],
        ).createShader(fullRect),
    );

    // 2. Stars (night only)
    if (isDark) {
      final count = (w / 9).round().clamp(24, 140);
      final starPaint = Paint();
      for (var i = 0; i < count; i++) {
        final sx = r.next() * w;
        final starY = r.next() * 191 * sy;
        final sr = (r.next() * 1.25 + 0.35);
        starPaint.color = Colors.white.withValues(alpha: 0.35 + 0.62 * r.next());
        canvas.drawCircle(Offset(sx, starY), sr, starPaint);
      }
    }

    // 3. Circular sun / crescent moon (always pixel-circular!)
    final sunX = w * (wide ? 0.72 : (banner ? 0.86 : 0.79));
    final sunY = (isDark ? 98.0 : (banner ? 82.0 : 112.0)) * sy;
    final sunR = banner
        ? (compact ? 14.0 : 16.5)
        : (wide ? 34.0 : (compact ? 22.0 : 27.0));
    if (isDark) {
      _drawMoon(canvas, Offset(sunX, sunY), sunR * 0.92, const Color(0xFFFFF3CA));
    } else {
      final glowRect = Rect.fromCircle(center: Offset(sunX, sunY), radius: sunR * 3.4);
      canvas.drawCircle(
        Offset(sunX, sunY),
        sunR * 3.4,
        Paint()
          ..shader = RadialGradient(
            colors: [
              const Color(0xFFFFF9C7).withValues(alpha: 0.85),
              const Color(0xFFFFEDC3).withValues(alpha: 0.0),
            ],
          ).createShader(glowRect),
      );
      canvas.drawCircle(Offset(sunX, sunY), sunR, Paint()..color = c[10]);
    }

    // 4. Soft distant cloud wisps
    final cloudPaint = Paint()..color = Colors.white.withValues(alpha: isDark ? 0.12 : 0.50);
    for (var i = 0; i < 4; i++) {
      final cx = w * (0.14 + ((i * 31) % 85) * 0.01);
      final cy = (66 + ((i * 43) % 76)) * sy;
      final s = 0.65 + r.next() * 0.65;
      final path = Path()
        ..moveTo(cx - 60 * s, cy)
        ..quadraticBezierTo(cx - 25 * s, cy - 5.5 * s, cx - 10 * s, cy - 4 * s)
        ..quadraticBezierTo(cx + 2 * s, cy - 4 * s, cx + 9 * s, cy - 7 * s)
        ..quadraticBezierTo(cx + 24 * s, cy - 11 * s, cx + 40 * s, cy - 5 * s)
        ..lineTo(cx + 72 * s, cy)
        ..close();
      canvas.drawPath(path, cloudPaint);
    }

    // 5. Far snow-capped mountain peaks
    final peaks = wide
        ? const <List<double>>[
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
        : const <List<double>>[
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

    _drawRidge(canvas, w, sy, peaks, c[3], 6.5, r);

    // Snow caps & sunlit/shaded mountain facets
    final snowColor = (isDark ? const Color(0xFFB6D0EE) : const Color(0xFFFFFDF7))
        .withValues(alpha: isDark ? 0.72 : 0.88);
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

      // Shaded right flank
      final shadePath = Path()
        ..moveTo(ox, oy)
        ..lineTo(ux * w, uy * sy)
        ..lineTo(ox + spanW * 0.25, (py + spanH * 1.65) * sy)
        ..close();
      canvas.drawPath(shadePath, Paint()..color = c[4].withValues(alpha: 0.75));

      // Lit snow cap
      final capPath = Path()
        ..moveTo(ox, oy)
        ..lineTo(ox + (lx - px) * w * 0.70, (py + (ly - py) * 0.70) * sy)
        ..lineTo(ox + (lx - px) * w * 0.70 + spanW * 0.36, (py + (ly - py) * 0.70 - 6) * sy)
        ..lineTo(ox - spanW * 0.19, (py + spanH * 0.45) * sy)
        ..lineTo(ox - spanW * 0.09, (py + spanH * 0.45 + 5) * sy)
        ..lineTo(ox, (py + 8) * sy)
        ..lineTo(ox + spanW * 0.17, (py + spanH * 0.28) * sy)
        ..lineTo(ox + spanW * 0.17 + 2, (py + spanH * 0.28 - 5) * sy)
        ..lineTo(ox + (ux - px) * w * 0.72, (py + (uy - py) * 0.72) * sy)
        ..close();
      canvas.drawPath(capPath, Paint()..color = snowColor);
    }

    // 6. Mid & near ridges
    _drawRidge(
      canvas,
      w,
      sy,
      const [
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
      ],
      c[4],
      5.5,
      r,
    );
    _drawRidge(
      canvas,
      w,
      sy,
      const [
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
      ],
      c[5],
      4.0,
      r,
    );

    // 7. Far shorelines framing the lake inlet
    final shorePath = Path()
      ..moveTo(0, 184 * sy)
      ..quadraticBezierTo(w * 0.20, 196 * sy, w * 0.32, 193 * sy)
      ..quadraticBezierTo(w * 0.48, 190 * sy, w * 0.63, 225 * sy)
      ..lineTo(0, 225 * sy)
      ..close()
      ..moveTo(w, 150 * sy)
      ..quadraticBezierTo(w * 0.92, 153 * sy, w * 0.84, 188 * sy)
      ..quadraticBezierTo(w * 0.76, 212 * sy, w * 0.66, 225 * sy)
      ..lineTo(w, 225 * sy)
      ..close();
    canvas.drawPath(shorePath, Paint()..color = c[6]);

    // 8. Lake surface + simplified ridge reflection + horizontal ripples
    final lakeTop = 224 * sy;
    final lakeRect = Rect.fromLTWH(0, lakeTop, w, h - lakeTop);
    canvas.drawRect(
      lakeRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [c[8], c[9]],
        ).createShader(lakeRect),
    );
    final reflPath = Path()
      ..moveTo(w * 0.63, lakeTop)
      ..lineTo(w, lakeTop)
      ..lineTo(w, lakeTop + 30 * sy)
      ..close()
      ..moveTo(0, lakeTop)
      ..lineTo(0, lakeTop + 31 * sy)
      ..lineTo(w * 0.57, lakeTop)
      ..close();
    canvas.drawPath(reflPath, Paint()..color = c[5].withValues(alpha: 0.52));

    final rippleCount = (w / 6).round().clamp(40, 150);
    final ripplePaint = Paint()..style = PaintingStyle.stroke;
    for (var i = 0; i < rippleCount; i++) {
      final rx = r.next() * w;
      final ry = (225 + r.next() * 92) * sy;
      final rw = r.next() * 40 + 5;
      final alpha = (0.12 + r.next() * 0.46).clamp(0.0, 1.0);
      ripplePaint
        ..color = (i % 5 == 0 ? c[5] : Colors.white).withValues(alpha: alpha)
        ..strokeWidth = (0.5 + r.next() * 1.4) * math.min(1.15, sy);
      canvas.drawLine(Offset(rx, ry), Offset(rx + rw, ry), ripplePaint);
    }

    // 9. Sun/moon shimmer column on lake
    final shimmerPaint = Paint()
      ..color = (isDark ? const Color(0xFFD6E8FF) : const Color(0xFFFFFBE3))
          .withValues(alpha: isDark ? 0.24 : 0.42);
    for (var i = 0; i < 6; i++) {
      final syLine = lakeTop + (8 + i * 14) * sy;
      final halfW = (28 - i * 2.5) * (wide ? 1.25 : 0.9);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(sunX, syLine), width: halfW * 2, height: 2.2),
          const Radius.circular(99),
        ),
        shimmerPaint,
      );
    }

    // 10. Mid-ground right bank + conifer pine cluster
    final midBank = Path()
      ..moveTo(w * 0.72, 240 * sy)
      ..quadraticBezierTo(w * 0.88, 221 * sy, w, 158 * sy)
      ..lineTo(w, 260 * sy)
      ..close();
    canvas.drawPath(midBank, Paint()..color = c[6]);
    final pinePaintMid = Paint()..color = c[6];
    for (var i = 0; i < 82; i++) {
      final u = r.next();
      final px = w * (0.76 + 0.25 * u);
      final py = (238 - 68 * u + 4 * math.sin(u * 8)) * sy;
      final ph = (6 + r.next() * 16 + u * 16) * sy;
      _drawPine(canvas, px, py, ph, pinePaintMid);
    }

    // 11. Foreground dark right bank + taller pines
    final fgBank = Path()
      ..moveTo(w * 0.765, 284 * sy)
      ..quadraticBezierTo(w * 0.90, 242 * sy, w, 200 * sy)
      ..lineTo(w, h)
      ..lineTo(w * 0.60, h)
      ..close();
    canvas.drawPath(fgBank, Paint()..color = c[7]);
    final pinePaintFg = Paint()..color = c[7];
    for (var i = 0; i < 52; i++) {
      final u = r.next();
      final px = w * (0.80 + 0.22 * u);
      final py = (280 - 71 * u + 6 * math.sin(u * 7)) * sy;
      final ph = (13 + r.next() * 24 + u * r.next() * 58) * sy;
      _drawPine(canvas, px, py, ph, pinePaintFg);
    }

    // 12. Wide-screen left shoreline expansion
    if (wide) {
      for (var j = 0; j < 34; j++) {
        final u = r.next();
        final px = w * (0.31 + 0.14 * u);
        final py = (265 + u * 27) * sy;
        final ph = (12 + r.next() * 32) * sy;
        _drawPine(canvas, px, py, ph, pinePaintMid);
      }
      final leftBank = Path()
        ..moveTo(0, 199 * sy)
        ..quadraticBezierTo(w * 0.35, 231 * sy, w * 0.54, h)
        ..lineTo(0, h)
        ..close();
      canvas.drawPath(leftBank, Paint()..color = c[6]);
    }

    // 13. Tiny sailboat & distant birds
    final boatX = w * (wide ? 0.64 : 0.70);
    final boatY = 244 * sy;
    final bs = (wide ? 1.0 : 0.68) * math.min(1.15, sy);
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
      Paint()..color = c[7],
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

    // 3 V-shaped birds in upper sky
    final birdPaint = Paint()
      ..color = isDark ? const Color(0xFFD2E2FF) : c[6]
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.65
      ..strokeCap = StrokeCap.round;
    final bx = w * (wide ? 0.515 : 0.53);
    final by = 92 * sy;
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

    // 14. Left-side soft mist gradient wash so hero digits read effortlessly
    final mistWidth = w * (wide ? 0.58 : 0.72);
    final mistRect = Rect.fromLTWH(0, 0, mistWidth, h);
    canvas.drawRect(
      mistRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            c[1].withValues(alpha: wide ? 0.90 : 0.84),
            c[1].withValues(alpha: isDark ? 0.30 : 0.25),
            c[1].withValues(alpha: 0.0),
          ],
          stops: const [0.0, 0.56, 1.0],
        ).createShader(mistRect),
    );
  }

  void _drawRidge(
    Canvas canvas,
    double w,
    double sy,
    List<List<double>> pairs,
    Color color,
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
      ..lineTo(w, 226 * sy)
      ..lineTo(0, 226 * sy)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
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

  @override
  bool shouldRepaint(covariant _MountainLakePainter oldDelegate) =>
      oldDelegate.isDark != isDark ||
      oldDelegate.compact != compact ||
      oldDelegate.banner != banner;
}

// ============================================================================
// 2. 轻迹 · 陪伴 — Warm cream meadow, rolling hills, clouds, daisies & Xiao Li
// ============================================================================
class _MeadowXiaoLiPainter extends CustomPainter {
  final bool isDark;
  final bool compact;
  final bool banner;

  _MeadowXiaoLiPainter({
    required this.isDark,
    required this.compact,
    this.banner = false,
  });

  static const _dayColors = [
    Color(0xFFFFE09D), // sky top
    Color(0xFFFFEDBB), // sky mid
    Color(0xFFFFF7DF), // sky horizon
    Color(0xFFD1DD92), // back hill
    Color(0xFFA3C670), // front hill
  ];

  static const _nightColors = [
    Color(0xFF38324F),
    Color(0xFF514765),
    Color(0xFF75657A),
    Color(0xFF737654),
    Color(0xFF454E3C),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final c = isDark ? _nightColors : _dayColors;
    final w = size.width;
    final h = size.height;
    final sy = h / 320.0;
    final wide = w >= 750;
    final narrow = w < 350;
    final r = _SceneRng(592);

    final fullRect = Rect.fromLTWH(0, 0, w, h);

    // 1. Warm sky gradient
    canvas.drawRect(
      fullRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [c[0], c[1], c[2]],
        ).createShader(fullRect),
    );

    // 2. Stars (night only)
    if (isDark) {
      final count = (w / 10).round().clamp(20, 110);
      final starPaint = Paint();
      for (var i = 0; i < count; i++) {
        final sx = r.next() * w;
        final starY = r.next() * 185 * sy;
        final sr = r.next() * 1.3 + 0.35;
        starPaint.color = Colors.white.withValues(alpha: 0.35 + 0.6 * r.next());
        canvas.drawCircle(Offset(sx, starY), sr, starPaint);
      }
    }

    // 3. Circular golden sun / crescent moon
    final sunX = w * (banner ? 0.88 : 0.897);
    final sunY = (banner ? 66.0 : (compact ? 74.0 : 88.0)) * sy;
    final sunR = banner
        ? (compact ? 13.5 : 15.5)
        : (wide ? 26.0 : (compact ? 19.0 : 23.0));
    if (isDark) {
      _drawMoon(canvas, Offset(sunX, sunY), sunR * 0.92, const Color(0xFFFFF3CA));
    } else {
      final glowRect = Rect.fromCircle(center: Offset(sunX, sunY), radius: sunR * 3.4);
      canvas.drawCircle(
        Offset(sunX, sunY),
        sunR * 3.4,
        Paint()
          ..shader = RadialGradient(
            colors: [
              const Color(0xFFFFF9C7).withValues(alpha: 0.86),
              const Color(0xFFFFEDC3).withValues(alpha: 0.0),
            ],
          ).createShader(glowRect),
      );
      canvas.drawCircle(Offset(sunX, sunY), sunR, Paint()..color = const Color(0xFFFFBC43));
    }

    // 4. Fluffy flat-bottomed clouds
    final cloudPaint = Paint()
      ..color = Colors.white.withValues(alpha: isDark ? 0.14 : 0.78);
    for (var i = 0; i < (narrow ? 3 : 4); i++) {
      final cx = w * (0.14 + ((i * 31) % 85) * 0.01);
      final cy = (66 + ((i * 43) % 72)) * sy;
      final cs = (0.62 + r.next() * 0.62) * (narrow ? 0.78 : 1.0);
      canvas.save();
      canvas.translate(cx, cy);
      canvas.scale(cs, cs * 0.72);
      final cp = Path()
        ..moveTo(-38, 3)
        ..cubicTo(-37, -9, -27, -13, -16, -11)
        ..cubicTo(-13, -32, 20, -36, 26, -10)
        ..cubicTo(39, -13, 47, -6, 48, 3)
        ..close();
      canvas.drawPath(cp, cloudPaint);
      canvas.restore();
    }

    // 5. Rolling sage / meadow hills
    final backHill = Path()
      ..moveTo(0, 196 * sy)
      ..quadraticBezierTo(w * 0.22, 141 * sy, w * 0.44, 201 * sy)
      ..quadraticBezierTo(w * 0.72, 250 * sy, w, 149 * sy)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(backHill, Paint()..color = c[3]);

    final frontHill = Path()
      ..moveTo(0, 193 * sy)
      ..quadraticBezierTo(w * 0.25, 252 * sy, w * 0.52, 211 * sy)
      ..quadraticBezierTo(w * 0.76, 182 * sy, w, 219 * sy)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(frontHill, Paint()..color = c[4]);

    // 6. Daisies & grass tufts (reduced count on narrow screens)
    final foliageCount = narrow
        ? 8
        : (w / 21).round().clamp(12, 46);
    final grassPaint = Paint()
      ..color = isDark ? const Color(0xFF394B2E) : const Color(0xFF60924B)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final petalPaint = Paint()
      ..color = (isDark ? const Color(0xFFFFF3DC) : const Color(0xFFFFF8EA))
          .withValues(alpha: isDark ? 0.76 : 0.96);
    final centerPaint = Paint()..color = const Color(0xFFF6AE32);

    for (var i = 0; i < foliageCount; i++) {
      final fx = r.next() * w;
      final fy = (212 + r.next() * 102) * sy;
      final fs = (0.44 + r.next() * 0.76) * math.min(1.0, sy * 1.15);
      canvas.save();
      canvas.translate(fx, fy);
      canvas.scale(fs);
      if (i.isOdd) {
        canvas.drawPath(
          Path()
            ..moveTo(-6, -5)
            ..lineTo(0, 3)
            ..lineTo(3, -7),
          grassPaint,
        );
      } else {
        canvas.drawCircle(const Offset(-5, 0), 4.5, petalPaint);
        canvas.drawCircle(const Offset(5, 0), 4.5, petalPaint);
        canvas.drawCircle(const Offset(0, 5), 4.5, petalPaint);
        canvas.drawCircle(const Offset(0, -5), 4.5, petalPaint);
        canvas.drawCircle(Offset.zero, 3.5, centerPaint);
      }
      canvas.restore();
    }

    // 7. Xiao Li (小栗) — positioned neatly on right so bubble/copy & fork never collide
    final maxScaleByHeight = banner ? (h * 0.72) / 148.0 : (h * 0.40) / 148.0;
    final maxScaleByWidth = (w * 0.33) / 172.0;
    final rawScale = banner
        ? (compact ? 0.48 : 0.58)
        : (wide ? 1.18 : (narrow ? 0.62 : 0.82));
    final scale = math
        .min(rawScale, math.min(maxScaleByHeight, maxScaleByWidth))
        .clamp(banner ? 0.38 : 0.50, 1.24);

    final bodyX = (w * (banner ? 0.80 : (wide ? 0.785 : (narrow ? 0.83 : 0.815))))
        .clamp(w * 0.66, w - 62 * scale);
    final bodyY = banner
        ? (h * 0.58).clamp(54 * scale + 10, h - 62 * scale - 6)
        : ((wide ? 196.0 : 172.0) * sy)
            .clamp(92 * scale + 18, h - 78 * scale - 18);

    // Contact shadow on meadow
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(bodyX, bodyY + 60 * scale),
        width: 144 * scale,
        height: 15 * scale,
      ),
      Paint()..color = const Color(0xFF53432A).withValues(alpha: isDark ? 0.30 : 0.17),
    );

    canvas.save();
    canvas.translate(bodyX, bodyY);
    canvas.scale(scale);
    canvas.rotate((isDark ? -3.0 : 3.5) * math.pi / 180.0);
    _drawXiaoLi(canvas, isDark: isDark);
    canvas.restore();
  }

  /// Faithful vector port of `sparrow` from `docs/delta-2-dual.html`.
  void _drawXiaoLi(Canvas canvas, {required bool isDark}) {
    final stroke = Paint()
      ..color = const Color(0xFF5A3626)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    void fillStroke(Path p, Color color) {
      canvas.drawPath(p, Paint()..color = color);
      canvas.drawPath(p, stroke);
    }

    // Feet
    canvas.drawPath(
      Path()
        ..moveTo(-26, 43)
        ..lineTo(-27, 59)
        ..lineTo(-38, 59)
        ..moveTo(22, 44)
        ..lineTo(24, 59)
        ..lineTo(36, 59),
      stroke,
    );

    // Fanned tail feathers
    fillStroke(
      Path()
        ..moveTo(48, 7)
        ..quadraticBezierTo(94, -2, 92, 8)
        ..quadraticBezierTo(90, 18, 61, 25)
        ..quadraticBezierTo(90, 28, 82, 34)
        ..quadraticBezierTo(74, 40, 44, 38),
      const Color(0xFF945732),
    );

    // Plump chestnut body
    final body = Path()
      ..moveTo(-67, 4)
      ..cubicTo(-67, -41, -46, -71, -10, -71)
      ..cubicTo(26, -71, 52, -49, 62, -9)
      ..cubicTo(78, 44, 35, 55, -10, 55)
      ..quadraticBezierTo(-73, 54, -67, 4)
      ..close();
    canvas.drawPath(body, Paint()..color = const Color(0xFFCB8954));

    // Cream face mask & belly
    final belly = Path()
      ..moveTo(-65, -7)
      ..cubicTo(-60, -36, -32, -40, -16, -30)
      ..quadraticBezierTo(10, -42, 35, -22)
      ..quadraticBezierTo(60, -2, 47, 37)
      ..quadraticBezierTo(28, 55, -10, 53)
      ..quadraticBezierTo(-75, 51, -65, -7)
      ..close();
    canvas.drawPath(belly, Paint()..color = const Color(0xFFFFF7DA));

    // Re-stroke body outline cleanly over belly seam
    canvas.drawPath(body, stroke);

    // Forehead marking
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

    // Head sprout / double crest tuft
    fillStroke(
      Path()
        ..moveTo(-12, -70)
        ..quadraticBezierTo(-26, -82, -21, -87)
        ..quadraticBezierTo(-16, -92, -6, -75)
        ..quadraticBezierTo(6, -95, 14, -87)
        ..quadraticBezierTo(22, -79, 2, -69),
      const Color(0xFFCB8954),
    );

    // Short left wing (back-left)
    fillStroke(
      Path()
        ..moveTo(-65, 6)
        ..quadraticBezierTo(-94, -6, -88, 10)
        ..quadraticBezierTo(-82, 26, -61, 31),
      const Color(0xFFB97342),
    );

    // Short right wing
    fillStroke(
      Path()
        ..moveTo(50, 0)
        ..quadraticBezierTo(78, -31, 82, -19)
        ..quadraticBezierTo(86, -7, 64, 21)
        ..quadraticBezierTo(47, 41, 36, 23)
        ..quadraticBezierTo(34, 13, 50, 0)
        ..close(),
      const Color(0xFFB97342),
    );

    // Glossy eyes & catchlights
    final eyePaint = Paint()..color = const Color(0xFF432C20);
    canvas.drawOval(Rect.fromCenter(center: const Offset(-43, -8), width: 9.6, height: 12.8), eyePaint);
    canvas.drawOval(Rect.fromCenter(center: const Offset(6, -8), width: 9.6, height: 12.8), eyePaint);
    canvas.drawCircle(const Offset(-44, -11), 1.8, Paint()..color = Colors.white);
    canvas.drawCircle(const Offset(5, -11), 1.8, Paint()..color = Colors.white);

    // Rosy cheeks
    final blushPaint = Paint()..color = const Color(0xFFFFA684);
    canvas.drawOval(Rect.fromCenter(center: const Offset(-51, 3), width: 16, height: 8.6), blushPaint);
    canvas.drawOval(Rect.fromCenter(center: const Offset(14, 3), width: 16, height: 8.6), blushPaint);

    // Short golden beak
    final beak = Path()
      ..moveTo(-27, -4)
      ..quadraticBezierTo(-19, -12, -10, -4)
      ..quadraticBezierTo(-18, 9, -27, -4)
      ..close();
    canvas.drawPath(beak, Paint()..color = const Color(0xFFFFB428));
    canvas.drawPath(
      beak,
      Paint()
        ..color = const Color(0xFF5A3626)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeJoin = StrokeJoin.round,
    );

    // Orange scarf / crossbody strap & tag
    fillStroke(
      Path()
        ..moveTo(-65, 17)
        ..quadraticBezierTo(-13, 34, 42, 13)
        ..lineTo(39, 27)
        ..quadraticBezierTo(0, 45, -61, 28)
        ..close(),
      const Color(0xFFFF8834),
    );
    fillStroke(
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

    // Tiny wooden fork held under left wing (lightened in dark mode for crisp contrast)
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

    // Cozy night cap in dark mode (straight from `docs/delta-2-dual.html`)
    if (isDark) {
      fillStroke(
        Path()
          ..moveTo(-61, -45)
          ..quadraticBezierTo(-41, -118, 29, -82)
          ..lineTo(62, -59)
          ..quadraticBezierTo(39, -69, 31, -52)
          ..close(),
        const Color(0xFF9D95D8),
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
  }

  @override
  bool shouldRepaint(covariant _MeadowXiaoLiPainter oldDelegate) =>
      oldDelegate.isDark != isDark || oldDelegate.compact != compact;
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
// 3. Macro Nutrient Ring Card (`营养摄入`) shared on Home
// ============================================================================
class DeltaMacroCard extends StatelessWidget {
  final DailyEnergySummary energy;
  final double? proteinG;
  final double? carbsG;
  final double? fatG;
  final UserProfile profile;
  final bool hasAnyUnknownMacros;

  const DeltaMacroCard({
    super.key,
    required this.energy,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
    required this.profile,
    this.hasAnyUnknownMacros = false,
  });

  @override
  Widget build(BuildContext context) {
    final palette = DeltaPalette.of(context);
    final isChestnut = palette.style == DeltaThemeStyle.chestnut;
    final hasGoals = profile.budgetConfirmed &&
        (profile.proteinGoalG ?? 0) > 0 &&
        (profile.carbsGoalG ?? 0) > 0 &&
        (profile.fatGoalG ?? 0) > 0;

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
                  goalG: hasGoals ? profile.proteinGoalG!.toDouble() : null,
                  color: pColor,
                  icon: Icons.egg_alt_outlined,
                ),
                _MacroGaugeItem(
                  label: '碳水',
                  valueG: energy.hasConfirmedMeal ? carbsG : null,
                  goalG: hasGoals ? profile.carbsGoalG!.toDouble() : null,
                  color: cColor,
                  icon: Icons.rice_bowl_outlined,
                ),
                _MacroGaugeItem(
                  label: '脂肪',
                  valueG: energy.hasConfirmedMeal ? fatG : null,
                  goalG: hasGoals ? profile.fatGoalG!.toDouble() : null,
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
