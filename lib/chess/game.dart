import 'dart:typed_data';

import 'position.dart';

enum Ending {
  checkmate,
  stalemate,
  repetition,
  fiftyMoves,
  material,
  timeout,
  timeoutMaterial,
  resigned,
}

/// Eine Partie zwischen Spieler und Computer.
class ChessGame {
  final int playerColor;
  final Position position = Position.start();
  final List<int> moves = [];

  Ending? ending;

  /// Punkte des Spielers: 1 Sieg, 0,5 Remis, 0 Niederlage.
  double? playerScore;

  ChessGame(this.playerColor);

  bool get isOver => ending != null;
  bool get playersTurn => !isOver && position.side == playerColor;

  void play(int move) {
    assert(!isOver);
    position.make(move);
    moves.add(move);
    if (position.legalMoves().isEmpty) {
      if (position.inCheck) {
        _finish(Ending.checkmate, position.side == playerColor ? 0 : 1);
      } else {
        _finish(Ending.stalemate, 0.5);
      }
    } else if (position.insufficientMaterial) {
      _finish(Ending.material, 0.5);
    } else if (position.repetitions >= 2) {
      _finish(Ending.repetition, 0.5);
    } else if (position.halfmoves >= 100) {
      _finish(Ending.fiftyMoves, 0.5);
    }
  }

  /// Der Spieler gibt auf oder, gegen einen Menschen, [byOpponent] der Gegner.
  void resign({bool byOpponent = false}) =>
      _finish(Ending.resigned, byOpponent ? 1 : 0);

  /// Die Zeit des Spielers oder [ofOpponent] ist um. Mit blankem König kann
  /// die andere Seite nicht mehr gewinnen, dann ist es Remis.
  void runOutOfTime({bool ofOpponent = false}) {
    final winner = ofOpponent ? playerColor : playerColor ^ 1;
    position.hasBareKing(winner)
        ? _finish(Ending.timeoutMaterial, 0.5)
        : _finish(Ending.timeout, ofOpponent ? 1 : 0);
  }

  void _finish(Ending how, double score) {
    ending = how;
    playerScore = score;
  }
}

/// Übliche Punkte je Figurenart.
const pieceValues = [0, 1, 3, 3, 5, 9, 0];

/// Materialvorsprung einer Farbe in Punkten.
int materialLead(Position position, int color) {
  var lead = 0;
  for (final piece in position.board) {
    if (piece == 0) continue;
    lead += pieceValues[kindOf(piece)] * (colorOf(piece) == color ? 1 : -1);
  }
  return lead;
}

/// Wohin die Figur ziehen darf und wohin sie nur nach ihrer Gangart könnte.
({Set<int> allowed, Set<int> forbidden}) targetsOf(
  Position position,
  int from,
) {
  final allowed = <int>{}, forbidden = <int>{};
  for (final move in position.pseudoMoves()) {
    if (moveFrom(move) != from) continue;
    (position.make(move) ? allowed : forbidden).add(moveTo(move));
    position.unmake();
  }
  return (allowed: allowed, forbidden: forbidden);
}

Uint8List boardOf(Position position) => Uint8List.fromList(position.board);
