import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class SceneSprite extends StatefulWidget {
  final int frame;
  const SceneSprite({super.key, required this.frame});
  @override
  State<SceneSprite> createState() => _SceneSpriteState();
}

class _SceneSpriteState extends State<SceneSprite> {
  ui.Image? atlas;
  bool failed = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
    final data = await rootBundle.load('assets/scene-mascot-atlas.png');
    final codec = await ui.instantiateImageCodec(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    );
    try {
      final image = (await codec.getNextFrame()).image;
      if (mounted) {
        setState(() => atlas = image);
      } else {
        image.dispose();
      }
    } finally {
      codec.dispose();
    }
    } catch (_) { if (mounted) setState(() => failed = true); }
  }

  @override
  void dispose() {
    atlas?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => atlas == null
      ? (failed ? Image.asset('assets/scene-mascot.png', fit: BoxFit.contain) : const SizedBox.expand())
      : CustomPaint(painter: _Sprite(atlas!, widget.frame));
}

class _Sprite extends CustomPainter {
  final ui.Image atlas;
  final int frame;
  _Sprite(this.atlas, this.frame);
  @override
  void paint(Canvas canvas, Size size) {
    final w = atlas.width / 4, h = atlas.height / 2;
    final f = frame.clamp(0, 7);
    final side = size.shortestSide;
    canvas.drawImageRect(
      atlas,
      Rect.fromLTWH((f % 4) * w, (f ~/ 4) * h, w, h),
      Rect.fromLTWH(
        (size.width - side) / 2,
        (size.height - side) / 2,
        side,
        side,
      ),
      Paint()..filterQuality = FilterQuality.medium,
    );
  }

  @override
  bool shouldRepaint(_Sprite oldDelegate) =>
      oldDelegate.frame != frame || oldDelegate.atlas != atlas;
}
