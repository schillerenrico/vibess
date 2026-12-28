// Lässt Spielstärken gegeneinander antreten und schätzt den Elo-Abstand:
//   dart run tool/calibrate.dart <Partien> <Elo> <Elo> ...
// Benachbarte Einträge spielen gegeneinander.
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:vibess/chess/opponent.dart';
import 'package:vibess/chess/position.dart';

double playGame(Strength a, Strength b, int seed) {
  final random = Random(seed);
  final position = Position.start();
  final aColor = seed & 1;
  // Zwei zufällige Züge je Seite, damit sich Partien nicht wiederholen.
  for (var ply = 0; ply < 160; ply++) {
    final moves = position.legalMoves();
    if (moves.isEmpty) {
      if (!position.inCheck) return 0.5;
      return position.side == aColor ? 0 : 1;
    }
    if (position.halfmoves >= 100 ||
        position.repetitions >= 2 ||
        position.insufficientMaterial) {
      return 0.5;
    }
    position.make(
      ply < 4
          ? moves[random.nextInt(moves.length)]
          : chooseMove(
              position,
              position.side == aColor ? a : b,
              random,
              timeMs: 300,
            ),
    );
  }
  // Zu lange Partien nach Bewertung entscheiden.
  final score = position.side == aColor
      ? position.evaluate()
      : -position.evaluate();
  return score > 200 ? 1 : (score < -200 ? 0 : 0.5);
}

Future<void> main(List<String> args) async {
  final games = int.parse(args[0]);
  final levels = [
    for (final arg in args.skip(1)) Strength.ofElo(int.parse(arg)),
  ];
  final workers = max(1, Platform.numberOfProcessors ~/ 2);
  final jobs = [
    for (var pair = 0; pair + 1 < levels.length; pair++)
      for (var g = 0; g < games; g++) (pair, g),
  ]..shuffle(Random(1));
  final deadline = DateTime.now().add(const Duration(seconds: 35));
  final results = await Future.wait([
    for (var w = 0; w < workers; w++)
      Isolate.run(() {
        final sums = [for (final _ in levels) (0.0, 0)];
        for (var i = w; i < jobs.length; i += workers) {
          if (DateTime.now().isAfter(deadline)) break;
          final (pair, g) = jobs[i];
          final points = playGame(levels[pair + 1], levels[pair], g);
          sums[pair] = (sums[pair].$1 + points, sums[pair].$2 + 1);
        }
        return sums;
      }),
  ]);
  for (var pair = 0; pair + 1 < levels.length; pair++) {
    var points = 0.0, count = 0;
    for (final r in results) {
      points += r[pair].$1;
      count += r[pair].$2;
    }
    final share = (points / max(1, count)).clamp(0.01, 0.99);
    final elo = 400 * log(share / (1 - share)) / ln10;
    stdout.writeln(
      '${args[pair + 2]} gegen ${args[pair + 1]}: '
      '${(share * 100).round()} % aus $count, ${elo.round()} Elo',
    );
  }
}
