import 'dart:math';

import 'package:flutter/foundation.dart';

import '../chess/opponent.dart';
import '../chess/position.dart';
import '../chess/review.dart';

/// Rechnet in eigenen Isolates, damit die Oberfläche flüssig bleibt.
class Brain {
  const Brain();

  Future<int> chooseReply(Position position, int elo) =>
      compute(_choose, (position.toFen(), position.pastHashes, elo));

  Future<MoveReview> review(
    String fen,
    List<int> earlier,
    int played, {
    int? recapture,
  }) => compute(_review, (fen, earlier, played, recapture));
}

int _choose((String, List<int>, int) job) {
  final (fen, earlier, elo) = job;
  return chooseMove(
    Position.fromFen(fen, earlier: earlier),
    Strength.ofElo(elo),
    Random(),
  );
}

MoveReview _review((String, List<int>, int, int?) job) =>
    reviewMove(job.$1, job.$2, job.$3, recapture: job.$4);
