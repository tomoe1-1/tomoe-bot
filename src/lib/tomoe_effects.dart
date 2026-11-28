import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'hair_wind.dart';

class TomoeEffects {
  static int blinkFrame(double time) {
    final t = (time * 24) % 6.8;
    if (t < 2.2 || t >= 2.48) return 0;
    return const [1, 2, 2, 1][((t - 2.2) / .07).floor().clamp(0, 3)];
  }

  static Offset point(
    double u,
    double v,
    Size size,
    double time,
    bool motion, {
    bool blue = false,
  }) => HairWind.point(u, v, size, time, motion, blueScene: blue);

  static MeteorFlight? meteor(double time, int index) {
    final age = (time * 24) % 12 - const [1.0, 4.8, 8.4][index];
    if (age < 0 || age > 1.35) return null;
    final k = age / 1.35,
        start = Offset(.14 + index * .08, .03 + index * .03),
        end = Offset(.54 + index * .015, .52 + index * .04);
    final head = Offset.lerp(start, end, k)!;
    return MeteorFlight(
      head,
      head - (end - start) * .23,
      math.sin(k * math.pi).clamp(0.0, 1.0),
      k,
    );
  }

  static Offset orbitPoint(double time, int index) {
    final a = time * math.pi * 2 + index * math.pi * 2 / 3;
    return Offset(.60 + .28 * math.cos(a), .20 + .45 * math.sin(a));
  }

  static void paint(
    Canvas canvas,
    Rect projection,
    double time, {
    bool blue = false,
  }) {
    canvas.save();
    canvas.translate(projection.left, projection.top);
    final w = projection.width, h = projection.height, t = time * math.pi * 2;
    if (!blue) {
      // A moving light band and beads follow the halo; painted character pixels never move.
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(0, 0, w * .64, h * .74));
      final orbit = Rect.fromCenter(
        center: Offset(w * .60, h * .20),
        width: w * .56,
        height: h * .90,
      );
      final occluder = Path()
        ..moveTo(w * .43, 0)
        ..lineTo(w * .65, 0)
        ..lineTo(w * .63, h * .60)
        ..lineTo(w * .49, h * .61)
        ..lineTo(w * .43, h * .42)
        ..close();
      canvas.clipPath(
        Path.combine(
          PathOperation.difference,
          Path()..addRect(Rect.fromLTWH(0, 0, w * .64, h * .74)),
          occluder,
        ),
      );
      for (int i = 0; i < 3; i++) {
        final a = t + i * math.pi * 2 / 3;
        canvas.drawArc(
          orbit,
          a - .55,
          .55,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.2
            ..color = const Color(0xBB81F3E5),
        );
        final p = orbitPoint(time, i);
        final dot = Offset(p.dx * w, p.dy * h);
        canvas.drawCircle(dot, 6, Paint()..color = const Color(0x2082F4E3));
        canvas.drawCircle(dot, 2.8, Paint()..color = const Color(0xFFE1FFF5));
      }
      canvas.restore();
    }
    for (int i = 0; i < 10; i++) {
      final x = w * (.18 + (i * .071) % .4),
          y = h * ((i * .137 + time * .6) % 1);
      if (y > h * .72) continue;
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(t * .5 + i);
      final paper = Path()
        ..moveTo(0, -4)
        ..lineTo(3, 0)
        ..lineTo(0, 5)
        ..lineTo(-2, 0)
        ..close();
      canvas.drawPath(
        paper,
        Paint()
          ..color = Color.fromRGBO(
            225,
            219,
            183,
            .13 + .08 * math.sin(t + i).abs(),
          ),
      );
      canvas.restore();
    }
    // Meteors live behind the UI and are clipped clear of facial anatomy.
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, w * .60, h));
    for (int i = 0; i < 3; i++) {
      final flight = meteor(time, i);
      if (flight == null) continue;
      final head = Offset(flight.head.dx * w, flight.head.dy * h),
          tail = Offset(flight.tail.dx * w, flight.tail.dy * h);
      final trail = Paint()
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 2.3
        ..shader = LinearGradient(
          colors: [
            Colors.transparent,
            Color.fromRGBO(248, 192, 98, flight.alpha * .75),
            Color.fromRGBO(255, 239, 193, flight.alpha * .95),
          ],
        ).createShader(Rect.fromPoints(tail, head));
      canvas.drawLine(
        tail,
        head,
        Paint()
          ..strokeWidth = 8
          ..color = Color.fromRGBO(248, 181, 84, flight.alpha * .08)
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawLine(tail, head, trail);
      canvas.drawCircle(
        head,
        2.7,
        Paint()..color = Color.fromRGBO(247, 246, 227, flight.alpha),
      );
      if (flight.phase > .78) {
        final decay = ((1 - flight.phase) / .22).clamp(0.0, 1.0);
        for (int j = 0; j < 5; j++) {
          final a = j * 2.399, r = (flight.phase - .78) * w * .07;
          canvas.drawCircle(
            head + Offset(math.cos(a) * r, math.sin(a) * r * .5),
            .7,
            Paint()..color = Color.fromRGBO(230, 198, 134, decay * .55),
          );
        }
      }
    }
    canvas.restore();
    if (blinkFrame(time) == 0) {
      final irises = blue
          ? const [Rect.fromLTWH(.862, .473, .12, .16)]
          : const [
              Rect.fromLTWH(.739, .337, .049, .055),
              Rect.fromLTWH(.919, .458, .029, .036),
            ];
      for (final r in irises) {
        final eye = Rect.fromLTWH(
          r.left * w,
          r.top * h,
          r.width * w,
          r.height * h,
        );
        canvas.save();
        canvas.clipPath(Path()..addOval(eye));
        for (int j = 0; j < 5; j++) {
          final x = eye.left + eye.width * (j + .5) / 5,
              y = eye.top + eye.height * ((time * 8 + j * .19) % 1);
          canvas.drawLine(
            Offset(x, y),
            Offset(x, y + eye.height * .12),
            Paint()
              ..strokeWidth = .7
              ..color = const Color(0x4474FFE4),
          );
        }
        canvas.restore();
      }
    }
    canvas.restore();
  }
}

class MeteorFlight {
  final Offset head, tail;
  final double alpha, phase;
  const MeteorFlight(this.head, this.tail, this.alpha, this.phase);
}
