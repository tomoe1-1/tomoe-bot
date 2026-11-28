import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Traced free-lock islands. These stop above the shoulder with multiple mesh
/// rows of safety margin; a broad rectangular lower-image field is forbidden.
class HairWind {
  static const tomoe = <Offset>[
    Offset(.035, .70),
    Offset(.12, .66),
    Offset(.25, .65),
    Offset(.40, .55),
    Offset(.50, .49),
    Offset(.55, .49),
    Offset(.53, .57),
    Offset(.44, .66),
    Offset(.26, .73),
    Offset(.12, .74),
    Offset(.035, .74),
  ];
  static const blue = <Offset>[
    Offset(.30, .48),
    Offset(.40, .44),
    Offset(.55, .43),
    Offset(.62, .50),
    Offset(.60, .61),
    Offset(.49, .68),
    Offset(.35, .72),
    Offset(.23, .72),
    Offset(.25, .62),
  ];
  static double weight(double u, double v, {bool blueScene = false}) {
    if (u < .02 || u > .64 || v < .42 || v >= .74) return 0;
    final shape = blueScene ? blue : tomoe, p = Offset(u, v);
    var inside = false;
    var distance = double.infinity;
    for (int i = 0, j = shape.length - 1; i < shape.length; j = i++) {
      final a = shape[j], b = shape[i];
      if ((a.dy > v) != (b.dy > v) &&
          u < (b.dx - a.dx) * (v - a.dy) / (b.dy - a.dy) + a.dx)
        inside = !inside;
      final edge = b - a, length = edge.distanceSquared;
      final t = length == 0
          ? 0.0
          : ((p - a).dx * edge.dx + (p - a).dy * edge.dy) / length;
      final nearest = a + edge * t.clamp(0.0, 1.0);
      distance = math.min(distance, (p - nearest).distance);
    }
    if (!inside) return 0;
    final x = (distance / .018).clamp(0.0, 1.0);
    return x * x * (3 - 2 * x);
  }

  static Offset point(
    double u,
    double v,
    Size size,
    double time,
    bool enabled, {
    bool blueScene = false,
  }) {
    final p = Offset(u * size.width, v * size.height);
    if (!enabled) return p;
    final mask = weight(u, v, blueScene: blueScene);
    if (mask == 0) return p;
    // A steady leeward bias with small travelling ripples. The lock never
    // crosses back through its rest pose, so it cannot look spring-loaded.
    // Integer harmonics preserve position, velocity and acceleration at wrap.
    final phase = time * math.pi * 2;
    final scale = size.width / 1672;
    final ripple = phase * 2 + u * .5 - v * 1.4 + .4;
    return p +
        Offset(
              -4.8 -
                  1.6 * math.sin(ripple) -
                  .25 * math.sin(phase * 3 + v * 2 + u),
              .55 * math.sin(ripple + .7) + .15 * math.sin(phase * 3 - u),
            ) *
            mask *
            scale;
  }
}
