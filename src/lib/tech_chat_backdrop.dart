import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'theme.dart';
import 'scene_artwork.dart';

class TechChatBackdrop extends StatefulWidget {
  final Widget child;
  final bool motion;
  final String background;
  final int formToken;
  const TechChatBackdrop({
    super.key,
    required this.child,
    this.formToken = 0,
    this.motion = true,
    this.background = 'tomoe',
  });
  @override
  State<TechChatBackdrop> createState() => _TechChatBackdropState();
}

class _TechChatBackdropState extends State<TechChatBackdrop>
    with TickerProviderStateMixin {
  late final AnimationController drift = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 24),
  );
  late final AnimationController form = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 4500),
    animationBehavior: AnimationBehavior.preserve,
  );
  bool reduced = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    reduced = MediaQuery.disableAnimationsOf(context);
    if (widget.motion && widget.background != 'minimal') {
      if (!drift.isAnimating) drift.repeat();
    } else {
      drift.stop();
    }
    if (reduced) {
      form.value = 1;
    } else {
      if (form.value == 0) form.forward();
    }
  }

  @override
  void didUpdateWidget(covariant TechChatBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.motion && widget.background != 'minimal') {
      if (!drift.isAnimating) drift.repeat();
    } else {
      drift.stop();
    }
    if (oldWidget.formToken != widget.formToken) {
      form.forward(from: 0);
    } else if (oldWidget.background != widget.background) {
      // A preference update is not a new page entry. Show its finished artwork.
      form.value = 1;
    }
  }

  @override
  void dispose() {
    drift.dispose();
    form.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.background == 'minimal'
      ? ColoredBox(color: kTomoeBg, child: widget.child)
      : Stack(
          fit: StackFit.expand,
          children: [
            const ColoredBox(color: kTomoeBg),
            Positioned.fill(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: AnimatedBuilder(
                    animation: Listenable.merge([drift, form]),
                    builder: (context, _) {
                      final reveal = Curves.easeInOutCubic.transform(
                        form.value,
                      );
                      return Stack(
                        fit: StackFit.expand,
                        children: [
                          SceneArtwork(
                            key: ValueKey(widget.background),
                            motion: widget.motion,
                            variant: widget.background,
                            progress: form.value,
                            time: drift.value,
                          ),
                          CustomPaint(
                            painter: _Atmosphere(drift.value, reveal),
                          ),
                          if (widget.background != 'tomoe' &&
                              widget.background != 'blue')
                            Align(
                              alignment: const Alignment(.75, -.05),
                              child: Opacity(
                                opacity: (.3 + .7 * reveal),
                                child: Transform.rotate(
                                  angle: drift.value * math.pi * 2,
                                  child: Container(
                                    width: 76,
                                    height: 76,
                                    padding: const EdgeInsets.all(7),
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: const Color(0x665EC8E8),
                                      ),
                                      boxShadow: const [
                                        BoxShadow(
                                          color: Color(0x305EC8E8),
                                          blurRadius: 25,
                                        ),
                                      ],
                                    ),
                                    child: Image.asset(
                                      'assets/brand-mark.png',
                                      filterQuality: FilterQuality.high,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
            const Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Color(0xB0080F18),
                        Color(0x40080F18),
                        Colors.transparent,
                      ],
                      stops: [0, .25, .48],
                    ),
                  ),
                ),
              ),
            ),
            widget.child,
          ],
        );
}

class _Atmosphere extends CustomPainter {
  final double time, reveal;
  _Atmosphere(this.time, this.reveal);
  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = const Color(0x0C8ED7EE)
      ..strokeWidth = .6;
    for (double x = size.width * .45; x < size.width; x += 82) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), line);
    }
    for (int i = 0; i < 40; i++) {
      final x = size.width * (.3 + ((i * .618033) % .7));
      final y = ((i * .173 + time) % 1) * size.height;
      final alpha =
          (.12 + .25 * math.sin(i + time * math.pi * 2).abs()) * reveal;
      canvas.drawCircle(
        Offset(x, y),
        i % 5 == 0 ? 1.8 : .8,
        Paint()..color = kTomoeCyanSoft.withValues(alpha: alpha),
      );
      if (i % 4 == 0)
        canvas.drawLine(
          Offset(x, y - 20),
          Offset(x, y),
          Paint()
            ..color = kTomoeCyan.withValues(alpha: alpha * .5)
            ..strokeWidth = .6,
        );
    }
  }

  @override
  bool shouldRepaint(_Atmosphere oldDelegate) =>
      time != oldDelegate.time || reveal != oldDelegate.reveal;
}
