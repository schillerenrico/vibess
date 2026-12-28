import 'dart:math';

import 'engine.dart';
import 'position.dart';

enum Grade { normal, excellent, slip, blunder }

/// Ergebnis der Analyse eines Spielerzugs. [better] ist nur gesetzt, wenn ein
/// anderer Zug deutlich besser gewesen wäre.
class MoveReview {
  final Grade grade;
  final int? better;
  final String comment;

  const MoveReview({this.grade = Grade.normal, this.better, this.comment = ''});
}

/// Gewinnaussicht von -1 bis 1. Ein Bauer zählt in ausgeglichener Stellung
/// viel, bei großem Vorsprung fast nichts.
double _chance(int score) => 2 / (1 + exp(-0.00368 * score)) - 1;

/// Ab diesem Verlust an Aussicht wird die Partie angehalten, gut ein halber
/// Bauer in ausgeglichener Stellung.
const _threshold = 0.12;

/// Ab hier ist es ein großer Fehler.
const _blunder = 0.3;

const _namesAccusative = [
  '', 'einen Bauern', 'einen Springer', 'einen Läufer', //
  'einen Turm', 'die Dame', '',
];
const _namesOwn = [
  '', 'dein Bauer', 'dein Springer', 'dein Läufer', //
  'dein Turm', 'deine Dame', '',
];
const _values = [0, 1, 3, 3, 5, 9, 100];

/// [recapture] ist das Feld, auf dem der Gegner gerade geschlagen hat:
/// Zurückschlagen ist selbstverständlich und bekommt kein Lob.
MoveReview reviewMove(
  String fen,
  List<int> earlier,
  int played, {
  int? recapture,
  int timeMs = 350,
  int depth = 40,
}) {
  final position = Position.fromFen(fen, earlier: earlier);
  final forced = position.legalMoves().length == 1;
  final best = Engine(position).search(timeMs: timeMs, depth: depth);

  // Der gespielte Zug wird gleich tief geprüft, sonst wäre der Vergleich schief.
  var score = best.score, reply = 0;
  position.make(played);
  final mate = position.legalMoves().isEmpty && position.inCheck;
  if (mate) {
    score = mateScore - 1;
  } else if (best.move != played) {
    score = 0;
    if (position.legalMoves().isNotEmpty &&
        position.repetitions < 2 &&
        position.halfmoves < 100 &&
        !position.insufficientMaterial) {
      final answer = Engine(position)
          .search(timeMs: timeMs * 3, depth: max(1, best.depth - 1));
      score = -answer.score;
      reply = answer.move;
    }
  }
  final replyWins = reply != 0 && _winsPiece(position, reply)
      ? kindOf(position.board[moveTo(reply)])
      : 0;
  position.unmake();

  MoveReview result(Grade grade, [String comment = '', int? better]) =>
      MoveReview(grade: grade, better: better, comment: comment);

  if (mate) return result(Grade.excellent, 'Schachmatt! Stark gespielt.');
  if (forced) return result(Grade.normal);
  final loss = _chance(best.score) - _chance(score);
  final missedMate =
      best.score > mateBound &&
      mateScore - best.score <= 5 &&
      score < mateBound;
  if (!missedMate && loss < _threshold) {
    final victim = kindOf(position.board[moveTo(played)]);
    if (loss < 0.03 &&
        moveTo(played) != recapture &&
        _winsPiece(position, played)) {
      return result(
        Grade.excellent,
        'Gut gesehen, damit gewinnst du ${_namesAccusative[victim]}!',
      );
    }
    return result(Grade.normal);
  }

  final better = position.notation(best.move);
  final comment = () {
    if (best.score > mateBound) {
      final moves = (mateScore - best.score + 1) ~/ 2;
      return moves == 1
          ? '$better wäre Matt gewesen!'
          : 'Mit $better war Matt in $moves Zügen drin.';
    }
    if (score < -mateBound) {
      return 'Vorsicht, hier droht Matt! $better hätte geholfen.';
    }
    if (_winsPiece(position, best.move)) {
      final victim = kindOf(position.board[moveTo(best.move)]);
      return 'Mit $better konntest du ${_namesAccusative[victim]} gewinnen.';
    }
    if (replyWins != 0) {
      return 'Nach deinem Zug hängt ${_namesOwn[replyWins]}. '
          'Besser war $better.';
    }
    return '$better war hier stärker als '
        '${position.notation(played)}.';
  }();
  return result(
    loss >= _blunder ? Grade.blunder : Grade.slip,
    comment,
    best.move,
  );
}

/// Schlägt der Zug etwas Ungedecktes oder etwas Wertvolleres?
bool _winsPiece(Position position, int move) {
  final victim = kindOf(position.board[moveTo(move)]);
  if (victim == 0) return false;
  final attacker = kindOf(position.board[moveFrom(move)]);
  if (_values[victim] > _values[attacker]) return true;
  position.make(move);
  final defended = position.attacked(moveTo(move), position.side);
  position.unmake();
  return !defended;
}
