import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';

/// Separate RGBA hair over a repaired background. Only this texture bends;
/// the portrait, clothing and ornaments retain their original geometry.
class LayeredHair {
  static Path area(bool blue) {
    if (blue) {
      return Path()
        ..moveTo(0, .47)
        ..lineTo(.32, .47)
        ..lineTo(.51, .45)
        ..lineTo(.60, .43)
        ..cubicTo(.64, .57, .64, .75, .64, 1)
        ..lineTo(0, 1)
        ..close();
    }
    return Path()
      ..moveTo(0, .47)
      ..lineTo(.34, .47)
      ..lineTo(.47, .45)
      ..lineTo(.55, .47)
      ..lineTo(.565, .64)
      ..lineTo(.52, .72)
      ..lineTo(.435, .81)
      ..lineTo(.42, .895)
      ..lineTo(.25, .905)
      ..lineTo(.205, 1)
      ..lineTo(0, 1)
      ..close();
  }

  static Offset point(
    double u,
    double v,
    Size size,
    double time, {
    required bool blue,
    required bool enabled,
  }) {
    final rest = Offset(u * size.width, v * size.height);
    if (!enabled) return rest;
    final root = blue ? .64 : .56;
    final w = ((root - u) / (root - .04)).clamp(0.0, 1.0);
    final bend = w * w * (3 - 2 * w);
    final phase = time * math.pi * 2;
    final lag = v * 4.6 + u * 1.2;
    final scale = size.width / 1672;
    return rest +
        Offset(
              -10 +
                  5 * math.sin(phase * 2 - lag) +
                  1.5 * math.sin(phase * 3 + v),
              24 * math.sin(phase * 2 - lag + .8) + 5 * math.sin(phase * 3 - u),
            ) *
            bend *
            scale;
  }

  static void paint(
    Canvas canvas,
    Rect rect,
    ui.Image original,
    ui.Image clean,
    ui.Image hair,
    double time, {
    required bool blue,
    required bool motion,
    required double opacity,
  }) {
    final matrix = Float64List.fromList([
      rect.width,
      0,
      0,
      0,
      0,
      rect.height,
      0,
      0,
      0,
      0,
      1,
      0,
      rect.left,
      rect.top,
      0,
      1,
    ]);
    final region = area(blue).transform(matrix);
    canvas.saveLayer(
      rect,
      Paint()..color = Colors.white.withValues(alpha: opacity),
    );
    canvas.clipPath(region);
    canvas.drawImageRect(
      clean,
      Offset.zero & Size(clean.width.toDouble(), clean.height.toDouble()),
      rect,
      Paint()..filterQuality = FilterQuality.high,
    );
    const cols = 64, rows = 48;
    final vertices = <Offset>[], uv = <Offset>[], indices = <int>[];
    for (int y = 0; y <= rows; y++) {
      for (int x = 0; x <= cols; x++) {
        final u = x / cols, v = y / rows;
        final p = point(u, v, rect.size, time, blue: blue, enabled: motion);
        vertices.add(rect.topLeft + p);
        uv.add(Offset(u * hair.width, v * hair.height));
        if (x < cols && y < rows) {
          final i = y * (cols + 1) + x;
          indices.addAll([
            i,
            i + 1,
            i + cols + 1,
            i + 1,
            i + cols + 2,
            i + cols + 1,
          ]);
        }
      }
    }
    final shader = ImageShader(
      hair,
      TileMode.clamp,
      TileMode.clamp,
      Float64List.fromList([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]),
      filterQuality: FilterQuality.high,
    );
    final mesh = ui.Vertices(
      ui.VertexMode.triangles,
      vertices,
      textureCoordinates: uv,
      indices: indices,
    );
    try {
      canvas.drawVertices(mesh, BlendMode.modulate, Paint()..shader = shader);
    } finally {
      mesh.dispose();
      shader.dispose();
    }
    // Keep the original hanging ornament in front of the detached hair.
    if (!blue) {
      final ornament = Path()
        ..moveTo(.493, .30)
        ..lineTo(.506, .30)
        ..lineTo(.493, .612)
        ..lineTo(.481, .592)
        ..close();
      canvas.save();
      canvas.clipPath(ornament.transform(matrix));
      canvas.drawImageRect(
        original,
        Offset.zero &
            Size(original.width.toDouble(), original.height.toDouble()),
        rect,
        Paint()..filterQuality = FilterQuality.high,
      );
      canvas.restore();
    }
    if (blue) {
      final bow = Path()
        ..moveTo(.49, .28)
        ..lineTo(.60, .23)
        ..lineTo(.59, .36)
        ..lineTo(.50, .45)
        ..lineTo(.398, .54)
        ..lineTo(.351, .534)
        ..lineTo(.41, .37)
        ..close();
      canvas.save();
      canvas.clipPath(bow.transform(matrix));
      canvas.drawImageRect(
        original,
        Offset.zero &
            Size(original.width.toDouble(), original.height.toDouble()),
        rect,
        Paint()..filterQuality = FilterQuality.high,
      );
      canvas.restore();
    }
    canvas.restore();
  }
}
