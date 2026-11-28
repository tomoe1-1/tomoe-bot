import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'theme.dart';

/// Original Q-version 勾玉灵.
/// Stages: scanline assemble → reveal → idle (bob/blink/aura).
/// Not traced from the reference video character.
class TomoeMascot extends StatefulWidget {
  final double size;
  final bool animate;
  /// Restart form when this value changes (e.g. entering chat page).
  final int replayToken;
  const TomoeMascot({
    super.key,
    this.size = 120,
    this.animate = true,
    this.replayToken = 0,
  });

  @override
  State<TomoeMascot> createState() => _TomoeMascotState();
}

class _TomoeMascotState extends State<TomoeMascot>
    with TickerProviderStateMixin {
  late final AnimationController form;
  late final AnimationController idle;
  late final Animation<double> formCurve;

  @override
  void initState() {
    super.initState();
    form = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2800),
    );
    idle = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2600),
    );
    formCurve = CurvedAnimation(parent: form, curve: Curves.easeInOutCubic);
    _playForm();
  }

  Future<void> _playForm() async {
    idle.stop();
    if (!widget.animate) {
      form.value = 1;
      return;
    }
    form.value = 0;
    await form.forward();
    if (mounted) idle.repeat();
  }

  @override
  void didUpdateWidget(covariant TomoeMascot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.replayToken != widget.replayToken) {
      _playForm();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      form.value = 1;
      idle.stop();
    }
  }

  @override
  void dispose() {
    form.dispose();
    idle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.size,
      height: widget.size * 1.15,
      child: AnimatedBuilder(
        animation: Listenable.merge([formCurve, idle]),
        builder: (_, __) => CustomPaint(
          painter: _TomoeMascotPainter(
            form: formCurve.value,
            idle: idle.isAnimating ? idle.value : 0,
            reduced: MediaQuery.disableAnimationsOf(context),
          ),
        ),
      ),
    );
  }
}

class _TomoeMascotPainter extends CustomPainter {
  final double form;
  final double idle;
  final bool reduced;
  _TomoeMascotPainter({
    required this.form,
    required this.idle,
    required this.reduced,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final f = form.clamp(0.0, 1.0);
    // Phase map:
    // 0.00-0.55 scan assemble
    // 0.55-0.78 solidify / glow flash
    // 0.78-1.00 settle into idle-ready
    final scan = (f / 0.55).clamp(0.0, 1.0);
    final solid = ((f - 0.55) / 0.23).clamp(0.0, 1.0);
    final settle = ((f - 0.78) / 0.22).clamp(0.0, 1.0);
    final bob = (f < 0.78 || reduced)
        ? 0.0
        : math.sin(idle * math.pi * 2) * s * 0.028;
    final cx = size.width / 2;
    final cy = size.height * 0.52 + bob;

    // High-visibility assemble plate (always readable on charcoal)
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(cx, cy), width: s * 1.05, height: s * 1.15),
        const Radius.circular(18),
      ),
      Paint()..color = const Color(0x66101820),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(cx, cy), width: s * 1.05, height: s * 1.15),
        const Radius.circular(18),
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = kTomoeCyan.withValues(alpha: 0.85),
    );

    // Ground shadow after partial reveal
    if (solid > 0) {
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(cx, cy + s * 0.46),
          width: s * 0.55 * solid,
          height: s * 0.1 * solid,
        ),
        Paint()..color = Colors.black.withValues(alpha: 0.4 * solid),
      );
    }

    // Aura (grows with solid)
    if (solid > 0.05) {
      final pulse = 0.2 + 0.12 * math.sin(idle * math.pi * 2);
      canvas.drawCircle(
        Offset(cx, cy + s * 0.02),
        s * (0.42 + 0.06 * settle),
        Paint()
          ..color = kTomoeCyan.withValues(alpha: pulse * solid)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18),
      );
    }

    // Orbiting assemble sparks during scan phase
    if (scan < 1) {
      final rnd = math.Random(9);
      for (var i = 0; i < 64; i++) {
        final ang = rnd.nextDouble() * math.pi * 2 + scan * 4;
        final dist = s * (0.7 - 0.55 * scan) * (0.3 + rnd.nextDouble());
        final px = cx + math.cos(ang) * dist;
        final py = cy + math.sin(ang * 1.15) * dist * 0.9;
        canvas.drawCircle(
          Offset(px, py),
          1.0 + rnd.nextDouble() * 2.0,
          Paint()..color = kTomoeCyanSoft.withValues(alpha: (1 - scan) * 0.95),
        );
      }
    }

    // Clip character into scanning band during assemble
    canvas.save();
    if (scan < 1) {
      final bandTop = cy - s * 0.55 + (s * 1.15 * scan) - s * 0.08;
      final band = Rect.fromLTWH(cx - s * 0.62, bandTop, s * 1.24, s * 0.22);
      // bright scan beam
      canvas.drawRect(
        band,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.transparent,
              Colors.white.withValues(alpha: 0.95),
              kTomoeCyan.withValues(alpha: 1.0),
              Colors.white.withValues(alpha: 0.95),
              Colors.transparent,
            ],
          ).createShader(band),
      );
      // revealed portion = everything above the scan line
      final revealed = Path()
        ..addRect(Rect.fromLTRB(0, 0, size.width, band.bottom));
      canvas.clipPath(revealed);
    }

    final bodyAlpha = scan < 1 ? 0.55 + 0.45 * scan : 1.0;
    _drawCharacter(
      canvas,
      cx,
      cy,
      s,
      bodyAlpha: bodyAlpha,
      solid: solid == 0 && scan < 1 ? 0.35 : (solid == 0 ? 0.7 : (0.7 + 0.3 * solid)),
      idle: idle,
      reduced: reduced,
      wireOnly: scan < 0.72 && solid < 0.15,
    );
    canvas.restore();

    // Horizontal assemble lines sweeping character silhouette
    if (scan < 1) {
      final linePaint = Paint()
        ..strokeWidth = 1
        ..color = kTomoeCyanSoft.withValues(alpha: 0.55 * (1 - scan * 0.3));
      final glowPaint = Paint()
        ..strokeWidth = 1
        ..color = Colors.white.withValues(alpha: 0.4 * (1 - scan * 0.3));
      for (var i = 0; i < 22; i++) {
        final y = cy - s * 0.55 + (i / 21) * s * scan * 1.15;
        final w = s * (0.22 + 0.28 * math.sin(i + scan * 6));
        canvas.drawLine(Offset(cx - w, y), Offset(cx + w, y), linePaint);
        canvas.drawLine(Offset(cx - w * 0.6, y + 1.5), Offset(cx + w * 0.6, y + 1.5), glowPaint);
      }
    }

    // Flash ring at solidify
    if (solid > 0 && solid < 1) {
      final ring = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Colors.white.withValues(alpha: (1 - solid) * 0.8);
      canvas.drawCircle(Offset(cx, cy), s * (0.2 + solid * 0.45), ring);
    }
  }

  void _drawCharacter(
    Canvas canvas,
    double cx,
    double cy,
    double s, {
    required double bodyAlpha,
    required double solid,
    required double idle,
    required bool reduced,
    required bool wireOnly,
  }) {
    canvas.save();
    canvas.translate(cx, cy);

    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = wireOnly ? 1.6 : 2.0
      ..color = kTomoeCyan.withValues(alpha: bodyAlpha);
    final fill = Paint()
      ..color = Color.lerp(
        const Color(0xFF1A3040),
        const Color(0xFF4E7390),
        solid,
      )!
          .withValues(alpha: wireOnly ? 0.15 * bodyAlpha : 0.92 * bodyAlpha);

    // Body
    final body = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(0, s * 0.14), width: s * 0.44, height: s * 0.5),
      Radius.circular(s * 0.16),
    );
    canvas.drawRRect(body, fill);
    canvas.drawRRect(body, stroke);

    // Collar
    canvas.drawArc(
      Rect.fromCenter(center: Offset(0, 0), width: s * 0.38, height: s * 0.2),
      math.pi * 0.12,
      math.pi * 0.76,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..color = kTomoeCyanSoft.withValues(alpha: bodyAlpha * (0.55 + 0.35 * solid)),
    );

    // Head
    final headR = s * 0.25;
    final headC = Offset(0, -s * 0.22);
    canvas.drawCircle(headC, headR, fill);
    canvas.drawCircle(headC, headR, stroke);

    // Antennae
    final ear = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..color = kTomoeCyan.withValues(alpha: bodyAlpha);
    canvas.drawLine(
      headC + Offset(-headR * 0.48, -headR * 0.48),
      headC + Offset(-headR * 0.95, -headR * 1.18),
      ear,
    );
    canvas.drawLine(
      headC + Offset(headR * 0.48, -headR * 0.48),
      headC + Offset(headR * 0.95, -headR * 1.18),
      ear,
    );
    canvas.drawCircle(
      headC + Offset(-headR * 0.95, -headR * 1.18),
      3.4,
      Paint()..color = const Color(0xFFE7FAFF).withValues(alpha: bodyAlpha),
    );
    canvas.drawCircle(
      headC + Offset(headR * 0.95, -headR * 1.18),
      3.4,
      Paint()..color = const Color(0xFFE7FAFF).withValues(alpha: bodyAlpha),
    );

    if (!wireOnly) {
      // Eyes + blink
      final blinkPhase = (idle * 3.5) % 1.0;
      final blink = (!reduced && solid > 0.8 && blinkPhase > 0.9) ? 0.12 : 1.0;
      final eyeH = headR * 0.3 * blink;
      final eyeW = headR * 0.24;
      for (final sign in [-1.0, 1.0]) {
        final e = Offset(sign * headR * 0.34, headC.dy + headR * 0.02);
        canvas.drawOval(
          Rect.fromCenter(center: e, width: eyeW * 2, height: eyeH * 2),
          Paint()..color = const Color(0xFFF3FCFF).withValues(alpha: bodyAlpha),
        );
        if (blink > 0.4) {
          canvas.drawCircle(
            e + Offset(sign * eyeW * 0.08, -eyeH * 0.1),
            eyeW * 0.48,
            Paint()..color = const Color(0xFF15222C).withValues(alpha: bodyAlpha),
          );
          canvas.drawCircle(
            e + Offset(sign * eyeW * 0.16, -eyeH * 0.2),
            eyeW * 0.15,
            Paint()..color = Colors.white.withValues(alpha: bodyAlpha),
          );
        }
      }

      // Smile
      final smile = Path()
        ..moveTo(-headR * 0.2, headC.dy + headR * 0.42)
        ..quadraticBezierTo(
          0,
          headC.dy + headR * 0.55,
          headR * 0.2,
          headC.dy + headR * 0.42,
        );
      canvas.drawPath(
        smile,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round
          ..color = Colors.white.withValues(alpha: 0.85 * bodyAlpha),
      );

      // Blush
      canvas.drawCircle(
        Offset(-headR * 0.58, headC.dy + headR * 0.3),
        headR * 0.11,
        Paint()..color = const Color(0x66FF8AAE).withValues(alpha: bodyAlpha),
      );
      canvas.drawCircle(
        Offset(headR * 0.58, headC.dy + headR * 0.3),
        headR * 0.11,
        Paint()..color = const Color(0x66FF8AAE).withValues(alpha: bodyAlpha),
      );
    }

    // Chest tomoe
    _paintTomoe(
      canvas,
      Offset(0, s * 0.16),
      s * 0.085,
      idle * math.pi * 2,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = kTomoeCyanSoft.withValues(alpha: bodyAlpha),
    );

    // Hands
    for (final sign in [-1.0, 1.0]) {
      final hp = Offset(sign * s * 0.26, s * 0.2);
      canvas.drawCircle(hp, s * 0.055, fill);
      canvas.drawCircle(hp, s * 0.055, stroke);
    }

    canvas.restore();
  }

  void _paintTomoe(Canvas canvas, Offset c, double r, double rot, Paint paint) {
    for (var i = 0; i < 3; i++) {
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(rot + i * math.pi * 2 / 3);
      final p = Path()
        ..moveTo(0, -r * 0.2)
        ..cubicTo(r * 0.7, -r * 0.9, r * 1.0, r * 0.2, 0, r)
        ..cubicTo(r * 0.25, r * 0.25, r * 0.2, 0, 0, -r * 0.2);
      canvas.drawPath(p, paint);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _TomoeMascotPainter old) =>
      old.form != form || old.idle != idle || old.reduced != reduced;
}
