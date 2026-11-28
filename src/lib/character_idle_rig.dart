import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Blink support and a bounded hair-tip field. No anatomical deformation.
class CharacterIdleRig {
  static double blink(double time) {
    final seconds = (time * 24) % 5.2;
    if (seconds < 2.15 || seconds > 2.47) return 0;
    return math
        .pow(math.sin((seconds - 2.15) / .32 * math.pi).clamp(0.0, 1.0), .6)
        .toDouble();
  }

  static Offset point(
    double u,
    double v,
    Size size,
    double time,
    bool portrait,
    bool enabled,
  ) {
    // Legacy portraits have no safely isolated hair layer. Keep their geometry
    // entirely rigid rather than deforming clothing; blinking remains separate.
    return Offset(u * size.width, v * size.height);
  }
}
