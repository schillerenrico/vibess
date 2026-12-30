import 'dart:math';

import 'engine.dart';
import 'game.dart';
import 'position.dart';
import 'tactics.dart';

enum Grade {
  normal,

  /// Eine gute Idee, die noch nichts gewinnt.
  good,

  /// Eine Taktik, die etwas einbringt.
  excellent,

  /// Der Zug schadet nicht, ließ aber etwas liegen.
  missed,
  slip,
  blunder;

  bool get praised => this == good || this == excellent;
}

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

/// Eine übersehene Taktik ist schon früher einen Hinweis wert.
const _tacticThreshold = 0.07;

/// Ab hier ist es ein großer Fehler.
const _blunder = 0.3;

/// Bis hier ist ein Zug praktisch so gut wie der beste.
const _asGood = 0.03;

const _namesAccusative = [
  '', 'einen Bauern', 'einen Springer', 'einen Läufer', //
  'einen Turm', 'die Dame', '',
];
const _namesOwn = [
  '', 'dein Bauer', 'dein Springer', 'dein Läufer', //
  'dein Turm', 'deine Dame', '',
];
const _values = [0, 1, 3, 3, 5, 9, 100];

MoveReview reviewMove(
  String fen,
  List<int> earlier,
  int played, {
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
  position.unmake();

  if (mate) {
    return const MoveReview(
      grade: Grade.excellent,
      comment: 'Schachmatt! Stark gespielt.',
    );
  }
  if (forced) return const MoveReview();

  final look = _Look(position, max(40, timeMs ~/ 5), depth);
  final loss = _chance(best.score) - _chance(score);
  final missedMate =
      best.score > mateBound &&
      mateScore - best.score <= 5 &&
      score < mateBound;
  if (!missedMate) {
    if (loss < _asGood) return _praise(look, played, score);
    if (loss < _tacticThreshold) return _praiseIdea(look, played);
  }

  final found = look.tactic(best.move);
  if (!missedMate && loss < _threshold && found == null) {
    return const MoveReview();
  }

  // Was der beste Zug gebracht und was der gespielte gekostet hätte.
  final won = look.line(best.move).gain;
  var lost = 0, hanging = 0;
  Tactic? threat;
  var threatMove = '';
  if (reply != 0) {
    final taken = look.victim(played);
    position.make(played);
    lost = look.line(reply).gain - pieceValues[taken];
    if (_winsPiece(position, reply)) hanging = look.victim(reply);
    threat = look.tactic(reply);
    threatMove = position.notation(reply);
    position.unmake();
  }

  final better = position.notation(best.move);
  final harmless = lost < 2 && score > -mateBound && _chance(score) > -0.25;
  final threatened = hanging != 0
      ? 'Nach deinem Zug hängt ${_namesOwn[hanging]}. Besser war $better.'
      : threat != null
      ? 'Vorsicht, jetzt droht ${threat.motif.label} mit $threatMove! '
            'Besser war $better.'
      : null;
  MoveReview result(String comment, {bool chance = false}) => MoveReview(
    grade: chance && harmless
        ? Grade.missed
        : (loss >= _blunder ? Grade.blunder : Grade.slip),
    better: best.move,
    comment: comment,
  );

  if (best.score > mateBound) {
    final moves = (mateScore - best.score + 1) ~/ 2;
    return result(
      moves == 1
          ? '$better wäre Matt gewesen!'
          : 'Mit $better war Matt in $moves Zügen drin.',
      chance: true,
    );
  }
  if (score < -mateBound) {
    return result('Vorsicht, hier droht Matt! $better hätte geholfen.');
  }
  // Der größere Schaden ist die wichtigere Nachricht.
  if (threatened != null && lost >= 2 && lost > won) return result(threatened);
  if (found != null) return result(found.missed(better), chance: true);
  if (_winsPiece(position, best.move)) {
    final victim = look.victim(best.move);
    return result(
      'Mit $better konntest du ${_namesAccusative[victim]} gewinnen.',
      chance: true,
    );
  }
  if (threatened != null) return result(threatened);
  final own = position.notation(played);
  if (lost >= 2 && lost > won) {
    return result('Nach $own verlierst du Material. Besser war $better.');
  }
  if (won >= 2) {
    return result('Mit $better konntest du Material gewinnen.', chance: true);
  }
  return result('$better war hier stärker als $own.');
}

/// Lob gibt es für Ideen, nicht fürs bloße Schlagen.
MoveReview _praise(_Look look, int move, int score) {
  if (look.tactic(move) case final tactic?) {
    final quiet =
        tactic.motif == Motif.enPassant || tactic.motif == Motif.promotion;
    return MoveReview(
      grade: quiet ? Grade.good : Grade.excellent,
      comment: tactic.praise,
    );
  }
  if (score > mateBound && mateScore - score <= 5) {
    final moves = (mateScore - score + 1) ~/ 2;
    return MoveReview(
      grade: Grade.excellent,
      comment: 'Sehr stark, das führt zum Matt in $moves Zügen!',
    );
  }
  return _praiseIdea(look, move);
}

/// Eine Fesselung ist auch dann erwähnenswert, wenn ein anderer Zug eine Spur
/// besser war.
MoveReview _praiseIdea(_Look look, int move) => switch (look.quietPin(move)) {
  null => const MoveReview(),
  final pin => MoveReview(grade: Grade.good, comment: pin.praise),
};

/// Wie es nach einem Zug bei bestem Spiel weitergeht.
class _Line {
  /// Gewonnene Punkte insgesamt und davon gleich mit dem ersten Zug.
  final int gain, first;

  /// Arten der Figuren, die danach noch geschlagen wurden.
  final Set<int> taken;
  final bool mate;
  const _Line(this.gain, this.first, this.taken, this.mate);
}

class _Look {
  final Position position;
  final int timeMs, depth;
  _Look(this.position, this.timeMs, this.depth);

  final _lines = <(int, int), _Line>{};

  int victim(int move) =>
      position.isEnPassant(move) ? pawn : kindOf(position.board[moveTo(move)]);

  /// Spielt weiter, bis nach zwei eigenen Zügen Ruhe einkehrt.
  _Line line(int move) => _lines[(position.hash, move)] ??= _follow(move);

  _Line _follow(int move) {
    final side = position.side, count = position.movesMade;
    final start = materialLead(position, side);
    position.make(move);
    final first = materialLead(position, side) - start;
    final taken = <int>{};
    var mate = false;
    for (var ply = 1; ply <= 10; ply++) {
      if (position.legalMoves().isEmpty) {
        mate = position.inCheck && position.side != side;
        break;
      }
      final next = Engine(position).search(timeMs: timeMs, depth: depth).move;
      if (ply > 4 && !position.isCapture(next)) break;
      if (position.side == side && position.isCapture(next)) {
        taken.add(victim(next));
      }
      position.make(next);
    }
    final gain = materialLead(position, side) - start;
    position.unmakeTo(count);
    return _Line(gain, first, taken, mate);
  }

  /// Das stärkste Motiv, das [move] wirklich etwas einbringt.
  Tactic? tactic(int move) {
    for (final tactic in tacticsOf(position, move)) {
      if (tactic.motif == Motif.sacrifice) {
        final line = this.line(move);
        if (line.mate || line.gain >= 1) return tactic;
      } else if (tactic.needsProfit) {
        final line = this.line(move);
        // Der Gewinn muss vom Motiv kommen, nicht vom ersten Schlagen. Nur den
        // Verteidiger zu nehmen gehört selbst dazu.
        final later = tactic.motif == Motif.removal
            ? line.gain
            : line.gain - line.first;
        if (line.mate && tactic.targets.contains(king) ||
            line.gain >= 2 &&
                later >= 2 &&
                tactic.prey.any(line.taken.contains)) {
          return tactic;
        }
      } else {
        return tactic;
      }
    }
    return null;
  }

  /// Eine Fesselung, die nur lästig ist: eine Leichtfigur oder ein Turm vor
  /// König oder Dame, der den Angreifer nicht selbst schlagen kann.
  Tactic? quietPin(int move) {
    for (final tactic in tacticsOf(position, move)) {
      if (tactic.motif != Motif.pin || tactic.targets[1] < queen) continue;
      if (tactic.by != queen && tactic.targets[0] != tactic.by) return tactic;
    }
    return null;
  }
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
