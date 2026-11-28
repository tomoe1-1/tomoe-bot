import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Sparse design contours, not a dense model topology overlay.
class CharacterOutlines {
  static Path curve(List<Offset> p) {
    final path = Path()..moveTo(p.first.dx, p.first.dy);
    for (int i = 1; i < p.length - 1; i++) {
      final mid = Offset(
        (p[i].dx + p[i + 1].dx) / 2,
        (p[i].dy + p[i + 1].dy) / 2,
      );
      path.quadraticBezierTo(p[i].dx, p[i].dy, mid.dx, mid.dy);
    }
    return path..lineTo(p.last.dx, p.last.dy);
  }

  static List<Path> paths(String variant) {
    final List<List<Offset>> contours;
    if (variant == 'tomoe') {
      contours = const [
        [
          Offset(.99, .01),
          Offset(.78, .0),
          Offset(.65, .12),
          Offset(.58, .35),
          Offset(.43, .54),
          Offset(.2, .68),
          Offset(.02, .85),
        ],
        [
          Offset(.74, .06),
          Offset(.64, .3),
          Offset(.61, .57),
          Offset(.45, .8),
          Offset(.21, 1),
        ],
        [
          Offset(.67, .18),
          Offset(.58, .51),
          Offset(.36, .72),
          Offset(.03, .94),
        ],
        [
          Offset(.70, .27),
          Offset(.665, .42),
          Offset(.68, .58),
          Offset(.74, .75),
          Offset(.83, .85),
          Offset(.94, .69),
        ],
        [Offset(.62, .73), Offset(.65, .88), Offset(.77, .93), Offset(.81, 1)],
        [Offset(.71, .91), Offset(.54, .81), Offset(.38, .84), Offset(.24, 1)],
      ];
    } else if (variant == 'blue') {
      contours = const [
        [
          Offset(.68, 0),
          Offset(.54, .14),
          Offset(.48, .41),
          Offset(.31, .73),
          Offset(.11, 1),
        ],
        [Offset(.78, 0), Offset(.66, .32), Offset(.64, .73), Offset(.49, 1)],
        [Offset(.9, 0), Offset(.76, .35), Offset(.73, .67), Offset(.96, .95)],
        [Offset(.79, .47), Offset(.86, .41), Offset(.94, .42), Offset(1, .48)],
        [
          Offset(.57, .17),
          Offset(.47, .19),
          Offset(.52, .29),
          Offset(.62, .32),
        ],
        [Offset(.49, .58), Offset(.37, .73), Offset(.25, .94)],
      ];
    } else if (variant == 'portrait') {
      contours = const [
        [
          Offset(.83, .02),
          Offset(.69, .0),
          Offset(.61, .12),
          Offset(.60, .30),
          Offset(.52, .57),
          Offset(.3, .9),
        ],
        [
          Offset(.66, .11),
          Offset(.65, .21),
          Offset(.70, .3),
          Offset(.76, .27),
          Offset(.79, .16),
        ],
        [Offset(.76, .01), Offset(.83, .19), Offset(.89, .39), Offset(1, .47)],
        [Offset(.64, .29), Offset(.6, .48), Offset(.5, .77), Offset(.24, 1)],
        [
          Offset(.47, .32),
          Offset(.51, .37),
          Offset(.57, .4),
          Offset(.61, .51),
          Offset(.56, .66),
        ],
        [Offset(.79, .38), Offset(.88, .48), Offset(.86, .76), Offset(.77, 1)],
      ];
    } else {
      contours = const [
        [
          Offset(.83, .02),
          Offset(.69, 0),
          Offset(.6, .13),
          Offset(.59, .34),
          Offset(.55, .57),
        ],
        [
          Offset(.65, .17),
          Offset(.62, .27),
          Offset(.67, .38),
          Offset(.73, .42),
          Offset(.78, .31),
        ],
        [Offset(.78, .03), Offset(.84, .23), Offset(.94, .43), Offset(1, .48)],
        [Offset(.8, .35), Offset(.87, .52), Offset(.95, .69), Offset(.94, 1)],
        [Offset(.58, .41), Offset(.54, .4), Offset(.5, .52), Offset(.49, .72)],
        [Offset(.66, .41), Offset(.6, .63), Offset(.65, .87), Offset(.81, 1)],
      ];
    }
    final result = contours.map(curve).toList();
    final center = variant == 'tomoe'
        ? const Offset(.535, .18)
        : variant == 'blue'
        ? const Offset(.59, .22)
        : const Offset(.79, .1);
    final rx = variant == 'tomoe' ? .07 : .025, ry = rx * 1.77;
    result.add(
      Path()..addOval(
        Rect.fromCenter(center: center, width: rx * 2, height: ry * 2),
      ),
    );
    for (int i = 0; i < 3; i++) {
      final a = i * math.pi * 2 / 3;
      Offset p(double x, double y) =>
          center +
          Offset(
            (x * math.cos(a) - y * math.sin(a)) * rx,
            (x * math.sin(a) + y * math.cos(a)) * ry,
          );
      final start = p(0, -.2),
          c1 = p(.65, -.8),
          c2 = p(.9, .4),
          end = p(0, .75);
      result.add(
        Path()
          ..moveTo(start.dx, start.dy)
          ..cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, end.dx, end.dy),
      );
    }
    return result;
  }
}
