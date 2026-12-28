import 'dart:math';

import 'engine.dart';
import 'position.dart';

const minElo = 100, maxElo = 2000;

/// Wie der Gegner bei einer Elo gebremst wird: Er rechnet nur [depth]
/// Halbzüge weit und verschätzt sich bei jedem Zug um etwa [noise]
/// Hundertstel eines Bauern.
class Strength {
  final int depth;
  final double noise;
  const Strength(this.depth, this.noise);

  /// Abschnitte: Elo von, bis, Tiefe, Fehler am Anfang und am Ende.
  /// Die Abstände stammen aus Partien gegeneinander (tool/calibrate.dart),
  /// die absolute Höhe ist geschätzt.
  static const _sections = [
    (100, 250, 1, 1000.0, 470.0),
    (250, 400, 1, 470.0, 300.0),
    (400, 600, 1, 300.0, 195.0),
    (600, 900, 1, 195.0, 75.0),
    (900, 1200, 1, 75.0, 15.0),
    (1200, 1450, 2, 60.0, 15.0),
    (1450, 1700, 3, 50.0, 15.0),
    (1700, 1850, 4, 40.0, 15.0),
    (1850, 2000, 5, 30.0, 8.0),
  ];

  factory Strength.ofElo(int elo) {
    final wanted = elo.clamp(minElo, maxElo);
    final (from, to, depth, start, end) = _sections.firstWhere(
      (section) => wanted <= section.$2,
    );
    return Strength(
      depth,
      start + (end - start) * (wanted - from) / (to - from),
    );
  }
}

int chooseMove(
  Position position,
  Strength strength,
  Random random, {
  int timeMs = 2500,
}) {
  final scores = Engine(position)
      .scoreAll(depth: strength.depth, timeMs: timeMs);
  var best = 0;
  var bestScore = double.negativeInfinity;
  scores.forEach((move, score) {
    // Normalverteilt nach Box und Muller.
    final error =
        sqrt(-2 * log(1 - random.nextDouble())) *
        cos(2 * pi * random.nextDouble());
    final value = score + error * strength.noise;
    if (value > bestScore) {
      bestScore = value;
      best = move;
    }
  });
  return best;
}
