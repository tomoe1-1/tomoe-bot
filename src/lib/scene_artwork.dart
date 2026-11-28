import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'character_idle_rig.dart';
import 'tomoe_effects.dart';
import 'character_outlines.dart';
import 'layered_hair.dart';

class SceneArtwork extends StatefulWidget {
  final bool motion;
  final String variant;
  final double progress, time;
  const SceneArtwork({
    super.key,
    required this.progress,
    required this.time,
    this.motion = true,
    this.variant = 'hologram',
  });
  @override
  State<SceneArtwork> createState() => _SceneArtworkState();
}

class _Stroke {
  final Path path;
  final ui.PathMetric metric;
  final double start, duration;
  _Stroke(this.path, this.metric, this.start, this.duration);
}

class _SceneArtworkState extends State<SceneArtwork> {
  ui.Image? solid, closed, halfClosed, hairClean, hairLayer;
  String get prefix => widget.variant == 'tomoe'
      ? 'tomoe-ink-jade'
      : widget.variant == 'blue'
      ? 'scene-blue'
      : widget.variant == 'portrait'
      ? 'scene-original'
      : 'scene-hero';
  Future<ui.Image> decode(String asset) async {
    final data = await rootBundle.load(asset);
    final codec = await ui.instantiateImageCodec(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    );
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }

  List<_Stroke> strokes = [];
  bool failed = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    ui.Image? image, eyelids, half, clean, hair;
    try {
      image = await decode('assets/$prefix.png');
      eyelids = await decode('assets/$prefix-blink.png');
      if (widget.variant == 'tomoe' || widget.variant == 'blue')
        half = await decode('assets/$prefix-half.png');
      if (widget.variant == 'tomoe' || widget.variant == 'blue') {
        final name = widget.variant == 'tomoe' ? 'tomoe' : 'blue';
        clean = await decode('assets/$name-hair-clean.png');
        hair = await decode('assets/$name-hair-layer.png');
      }
      final paths = CharacterOutlines.paths(widget.variant);
      final parsed = <_Stroke>[];
      for (int i = 0; i < paths.length; i++) {
        final metrics = paths[i].computeMetrics().toList();
        if (metrics.isNotEmpty)
          parsed.add(
            _Stroke(
              paths[i],
              metrics.first,
              .02 + i * .032,
              .28 + (i == 0 ? .18 : 0),
            ),
          );
      }
      if (!mounted) {
        image.dispose();
        eyelids.dispose();
        half?.dispose();
        clean?.dispose();
        hair?.dispose();
        return;
      }
      setState(() {
        solid = image;
        closed = eyelids;
        halfClosed = half;
        hairClean = clean;
        hairLayer = hair;
        strokes = parsed;
      });
    } catch (_) {
      image?.dispose();
      eyelids?.dispose();
      half?.dispose();
      clean?.dispose();
      hair?.dispose();
      if (mounted) setState(() => failed = true);
    }
  }

  @override
  void dispose() {
    solid?.dispose();
    closed?.dispose();
    halfClosed?.dispose();
    hairClean?.dispose();
    hairLayer?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => solid == null
      ? (failed
            ? Image.asset(
                'assets/$prefix.png',
                fit: BoxFit.cover,
                filterQuality: FilterQuality.high,
              )
            : const SizedBox.expand())
      : CustomPaint(
          painter: _Formation(
            solid!,
            closed!,
            strokes,
            widget.progress,
            widget.time,
            widget.variant == 'portrait',
            widget.motion,
            half: halfClosed,
            clean: hairClean,
            hair: hairLayer,
            tomoe: widget.variant == 'tomoe',
            blue: widget.variant == 'blue',
          ),
        );
}

class _Formation extends CustomPainter {
  final ui.Image image, closed;
  final ui.Image? half, clean, hair;
  final bool tomoe, blue;
  final bool portrait, motion;
  final List<_Stroke> strokes;
  final double progress, time;
  _Formation(
    this.image,
    this.closed,
    this.strokes,
    this.progress,
    this.time,
    this.portrait,
    this.motion, {
    this.half,
    this.clean,
    this.hair,
    this.tomoe = false,
    this.blue = false,
  });
  // Base portrait and eye patches are rigid. Wind is applied only to the
  // independent transparent hair texture in LayeredHair.paint.
  Offset mapped(double u, double v, Size size) =>
      Offset(u * size.width, v * size.height);
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final scale = math.max(
      size.width / image.width,
      size.height / image.height,
    );
    final width = image.width * scale, height = image.height * scale;
    final left = size.width - width, top = (size.height - height) / 2;
    // Every contour grows from its own endpoint. No full-frame wire image,
    // rectangular reveal, or animated opacity can substitute for these paths.
    if (progress < 1) {
      final alpha = (1 - ((progress - .80) / .20).clamp(0.0, 1.0));
      final core = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .85 / width
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = Color.fromRGBO(151, 225, 255, alpha * .85);
      final glow = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.8 / width
        ..color = Color.fromRGBO(68, 150, 225, alpha * .16);
      final tip = Paint()..color = Color.fromRGBO(218, 251, 255, alpha);
      canvas.save();
      canvas.translate(left, top);
      canvas.scale(width, height);
      for (final stroke in strokes) {
        final t = ((progress - stroke.start) / stroke.duration).clamp(0.0, 1.0);
        if (t <= 0) continue;
        final path = t >= 1
            ? stroke.path
            : stroke.metric.extractPath(0, stroke.metric.length * t);
        canvas.drawPath(path, glow);
        canvas.drawPath(path, core);
        if (t < 1) {
          final tangent = stroke.metric.getTangentForOffset(
            stroke.metric.length * t,
          );
          if (tangent != null)
            canvas.drawCircle(tangent.position, 1.6 / width, tip);
        }
      }
      canvas.restore();
    }
    if (progress > .62) {
      const cols = 64, rows = 48;
      final points = <Offset>[],
          uv = <Offset>[],
          indices = <int>[],
          colors = <Color>[];

      for (int y = 0; y <= rows; y++) {
        final v = y / rows;
        for (int x = 0; x <= cols; x++) {
          final u = x / cols;
          final warped = mapped(u, v, Size(width, height));
          points.add(Offset(left + warped.dx, top + warped.dy));
          uv.add(Offset(u * image.width, v * image.height));
          // Material develops cell by cell with a moving specular ridge.
          // Vertex alpha and texture are multiplied, rather than fading the whole picture.
          final seed = (math.sin(x * 12.9898 + y * 78.233) * 43758.5453) % 1;
          final start = .62 + .13 * v + .09 * seed;
          final fill = ((progress - start) / .16).clamp(0.0, 1.0);
          final ridge = (1 - (fill - .48).abs() * 6).clamp(0.0, 1.0);
          colors.add(
            Color.fromRGBO((255 - ridge * 35).round(), 255, 255, fill),
          );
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
        image,
        TileMode.clamp,
        TileMode.clamp,
        Float64List.fromList([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]),
        filterQuality: FilterQuality.high,
      );
      final vertices = ui.Vertices(
        ui.VertexMode.triangles,
        points,
        textureCoordinates: uv,
        colors: colors,
        indices: indices,
      );
      try {
        canvas.drawVertices(
          vertices,
          BlendMode.modulate,
          Paint()..shader = shader,
        );
      } finally {
        vertices.dispose();
        shader.dispose();
      }
    }
    if ((tomoe || blue) && clean != null && hair != null && progress > .82) {
      LayeredHair.paint(
        canvas,
        Rect.fromLTWH(left, top, width, height),
        image,
        clean!,
        hair!,
        time,
        blue: blue,
        motion: motion && progress >= 1,
        opacity: ((progress - .82) / .18).clamp(0.0, 1.0),
      );
    }
    if (progress >= 1 && motion) {
      final frame = (tomoe || blue) ? TomoeEffects.blinkFrame(time) : 0;
      final eyeFrame = (tomoe || blue) && frame == 1
          ? (half ?? closed)
          : closed;
      final amount = (tomoe || blue)
          ? (frame > 0 ? 1.0 : 0.0)
          : CharacterIdleRig.blink(time);
      if (amount > 0) {
        final regions = blue
            ? const [Rect.fromLTWH(.785, .38, .215, .32)]
            : tomoe
            ? const [
                Rect.fromLTWH(.697, .289, .142, .148),
                Rect.fromLTWH(.881, .397, .119, .151),
              ]
            : portrait
            ? const [
                Rect.fromLTWH(.644, .162, .052, .069),
                Rect.fromLTWH(.688, .113, .059, .071),
              ]
            : const [
                Rect.fromLTWH(.616, .242, .057, .073),
                Rect.fromLTWH(.678, .196, .063, .076),
              ];
        for (final region in regions) {
          final points = <Offset>[],
              uv = <Offset>[],
              colors = <Color>[],
              indices = <int>[];
          const nx = 14, ny = 10;
          for (int y = 0; y <= ny; y++) {
            for (int x = 0; x <= nx; x++) {
              final fx = x / nx,
                  fy = y / ny,
                  u = region.left + fx * region.width,
                  v = region.top + fy * region.height;
              final warped = mapped(u, v, Size(width, height));
              points.add(Offset(left + warped.dx, top + warped.dy));
              uv.add(Offset(u * eyeFrame.width, v * eyeFrame.height));
              final d = math.sqrt(
                math.pow((fx - .5) * 2, 2) + math.pow((fy - .5) * 2, 2),
              );
              final edge = ((1 - d) / .3).clamp(0.0, 1.0);
              colors.add(Colors.white.withValues(alpha: amount * edge));
              if (x < nx && y < ny) {
                final i = y * (nx + 1) + x;
                indices.addAll([
                  i,
                  i + 1,
                  i + nx + 1,
                  i + 1,
                  i + nx + 2,
                  i + nx + 1,
                ]);
              }
            }
          }
          final shader = ImageShader(
            eyeFrame,
            TileMode.clamp,
            TileMode.clamp,
            Float64List.fromList([
              1,
              0,
              0,
              0,
              0,
              1,
              0,
              0,
              0,
              0,
              1,
              0,
              0,
              0,
              0,
              1,
            ]),
            filterQuality: FilterQuality.high,
          );
          final vertices = ui.Vertices(
            ui.VertexMode.triangles,
            points,
            textureCoordinates: uv,
            colors: colors,
            indices: indices,
          );
          try {
            canvas.drawVertices(
              vertices,
              BlendMode.modulate,
              Paint()..shader = shader,
            );
          } finally {
            vertices.dispose();
            shader.dispose();
          }
        }
      }
    }
    if ((tomoe || blue) && motion && progress >= 1)
      TomoeEffects.paint(
        canvas,
        Rect.fromLTWH(left, top, width, height),
        time,
        blue: blue,
      );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Formation oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.time != time ||
      oldDelegate.image != image ||
      oldDelegate.strokes != strokes ||
      oldDelegate.motion != motion ||
      oldDelegate.portrait != portrait ||
      oldDelegate.tomoe != tomoe ||
      oldDelegate.half != half ||
      oldDelegate.blue != blue ||
      oldDelegate.clean != clean ||
      oldDelegate.hair != hair;
}
