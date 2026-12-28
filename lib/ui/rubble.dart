import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Brocken des zerfallenen Königs, Maße in Feldbreiten.
class _Rock {
  final Offset from, to;
  final double size, turn;

  /// Zeigt der Brocken seine dunkle Oberseite?
  final bool dark;
  final int shape;
  const _Rock(
    this.from,
    this.to,
    this.size, {
    this.turn = 0,
    this.dark = false,
    this.shape = 0,
  });
}

/// Hinten liegende zuerst.
const _rocks = [
  _Rock(Offset(.36, .17), Offset(.17, .34), .12, turn: -1.4, dark: true),
  _Rock(
    Offset(.57, .06),
    Offset(.83, .34),
    .125,
    turn: 2,
    dark: true,
    shape: 1,
  ),
  _Rock(
    Offset(.45, .32),
    Offset(.24, .5),
    .07,
    turn: 1.6,
    dark: true,
    shape: 2,
  ),
  _Rock(Offset(.72, .31), Offset(.78, .52), .09, turn: -2, dark: true),
  _Rock(Offset(.58, .2), Offset(.8, .7), .1, turn: 2.6, shape: 1),
  _Rock(Offset(.76, .19), Offset(.93, .58), .075, turn: 1.8, shape: 2),
  _Rock(Offset(.66, .42), Offset(.15, .7), .03, turn: 3),
  _Rock(
    Offset(.3, .3),
    Offset(.16, .89),
    .085,
    turn: -2.4,
    dark: true,
    shape: 1,
  ),
  _Rock(Offset(.8, .33), Offset(.82, .92), .1, turn: 2.2, dark: true, shape: 2),
  _Rock(Offset(.48, .46), Offset(.4, .86), .055, turn: -1.8, dark: true),
  _Rock(Offset(.52, 0), Offset(.05, .84), .018, turn: 2),
  _Rock(Offset(.7, .1), Offset(.66, .94), .03, turn: 2, shape: 1),
];

/// Kantige Umrisse, Ecken als Abstand von der Mitte.
const _outlines = [
  [1.0, .82, 1.05, .9, 1.0, .85],
  [.9, 1.1, .8, 1.0, .95, .78, 1.0],
  [1.05, .85, .95, 1.1, .8],
];

Path _polygon(_Rock rock) {
  final radii = _outlines[rock.shape];
  return Path()..addPolygon([
    for (var i = 0; i < radii.length; i++)
      Offset.fromDirection(
        i * 2 * math.pi / radii.length + 0.3,
        radii[i] * rock.size,
      ).scale(1.05, 0.85),
  ], true);
}

/// Oben zerspringt die Figur sofort in Brocken, die rund um den stehen
/// gebliebenen Sockel auf das Feld fallen. [time] läuft von 0 bis 1.
void paintRubble(
  Canvas canvas,
  Rect cell,
  double time, {
  required Color light,
  required Color dark,
}) {
  final face = Paint()..color = light, side = Paint()..color = dark;
  canvas
    ..save()
    ..translate(cell.left, cell.top)
    ..scale(cell.width)
    ..drawOval(
      const Rect.fromLTRB(.27, .66, .75, .93),
      Paint()..color = const Color(0x40000000),
    );

  // Sockel mit abgebrochener, rissiger Oberkante.
  final stump = Path()
    ..moveTo(.3, .68)
    ..lineTo(.34, .58)
    ..lineTo(.4, .6)
    ..lineTo(.46, .53)
    ..lineTo(.54, .58)
    ..lineTo(.6, .54)
    ..lineTo(.68, .61)
    ..lineTo(.7, .7)
    ..cubicTo(.71, .96, .29, .96, .3, .68)
    ..close();
  Path chip(List<Offset> corners) => Path()..addPolygon(corners, true);
  canvas
    ..drawPath(stump, face)
    ..drawPath(
      chip(const [Offset(.36, .68), Offset(.42, .62), Offset(.44, .68)]),
      side,
    )
    ..drawPath(
      chip(const [Offset(.5, .64), Offset(.56, .66), Offset(.52, .73)]),
      side,
    )
    ..drawPath(
      chip(const [Offset(.61, .62), Offset(.66, .68), Offset(.6, .69)]),
      side,
    );

  for (final (index, rock) in _rocks.indexed) {
    // Was tiefer landet, ist früher unten.
    final start = 0.04 * (index % 3);
    final length = 0.55 + 0.35 * (rock.to.dy - rock.from.dy);
    final t = ((time - start) / length).clamp(0.0, 1.0);
    final x = rock.from.dx + (rock.to.dx - rock.from.dx) * t;
    final y = rock.from.dy + (rock.to.dy - rock.from.dy) * t * t;
    final shape = _polygon(rock);
    canvas
      ..save()
      ..translate(x, y);
    // Die Dicke zeigt immer nach unten, egal wie der Brocken liegt.
    final turned = shape.transform(Matrix4.rotationZ(rock.turn * t).storage);
    if (rock.dark) {
      canvas
        ..drawPath(turned.shift(Offset(0, rock.size * .45)), face)
        ..drawPath(turned, side);
    } else {
      // Helle Bruchfläche mit einer dunklen Kante.
      canvas
        ..drawPath(turned.shift(Offset(0, rock.size * .4)), side)
        ..drawPath(turned, face);
    }
    canvas.restore();
  }
  canvas.restore();
}
