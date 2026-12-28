import 'dart:math';
import 'dart:typed_data';

import 'position.dart';

const mateScore = 30000;

/// Ab hier bedeutet eine Bewertung ein erzwungenes Matt.
const mateBound = mateScore - 500;

class SearchResult {
  final int move, score, depth;
  const SearchResult(this.move, this.score, this.depth);
}

class _OutOfTime implements Exception {}

/// Alpha-Beta-Suche mit Hashtabelle.
class Engine {
  static const _tableBits = 18;
  static const _exact = 1, _lower = 2, _upper = 3;

  final Position position;
  final _tableKeys = Int64List(1 << _tableBits);

  /// Zug (20 Bit), Bewertung (17), Tiefe (7), Art (2).
  final _tableData = Int64List(1 << _tableBits);
  final _killers = Int32List(256);
  final _quietHistory = Int32List(16 * 128);
  final _clock = Stopwatch();
  int _limitMs = 0;
  int _nodes = 0;

  /// Zugzahl der Ausgangsstellung, zu der ein Abbruch zurückkehrt.
  int _root = 0;

  Engine(this.position);

  /// Bester Zug; hört nach [depth] Halbzügen oder [timeMs] auf.
  SearchResult search({int depth = 40, required int timeMs}) {
    final moves = position.legalMoves();
    _start(timeMs);
    var best = SearchResult(moves.first, position.evaluate(), 0);
    try {
      for (var d = 1; d <= depth; d++) {
        var alpha = -mateScore, bestMove = 0;
        _order(moves, best.move, 0);
        for (var i = 0; i < moves.length; i++) {
          position.make(moves[i]);
          int score;
          if (i == 0) {
            score = -_negamax(d - 1, -mateScore, mateScore, 1);
          } else {
            score = -_negamax(d - 1, -alpha - 1, -alpha, 1);
            if (score > alpha) {
              score = -_negamax(d - 1, -mateScore, -alpha, 1);
            }
          }
          position.unmake();
          if (score > alpha || bestMove == 0) {
            alpha = score;
            bestMove = moves[i];
          }
        }
        best = SearchResult(bestMove, alpha, d);
        if (alpha.abs() > mateBound && mateScore - alpha.abs() <= d) break;
      }
    } on _OutOfTime {
      // Das Ergebnis der letzten vollständigen Tiefe gilt.
      position.unmakeTo(_root);
    }
    return best;
  }

  /// Genaue Bewertung jedes erlaubten Zuges, für die gebremsten Spielstärken.
  Map<int, int> scoreAll({required int depth, required int timeMs}) {
    final moves = position.legalMoves();
    var result = <int, int>{};
    _start(timeMs);
    try {
      for (var d = 1; d <= depth; d++) {
        final scores = <int, int>{};
        for (final move in moves) {
          position.make(move);
          scores[move] = -_negamax(d - 1, -mateScore, mateScore, 1);
          position.unmake();
        }
        result = scores;
      }
    } on _OutOfTime {
      position.unmakeTo(_root);
    }
    return result.isEmpty ? {for (final move in moves) move: 0} : result;
  }

  void _start(int timeMs) {
    _limitMs = timeMs;
    _nodes = 0;
    _root = position.movesMade;
    _clock
      ..reset()
      ..start();
  }

  int _negamax(
    int depth,
    int alpha,
    int beta,
    int ply, {
    bool allowNull = true,
  }) {
    if (position.halfmoves >= 100 ||
        position.repetitions > 0 ||
        position.insufficientMaterial && ply > 0) {
      // Ein Matt im hundertsten Halbzug geht vor.
      if (position.inCheck && position.legalMoves().isEmpty) {
        return ply - mateScore;
      }
      return 0;
    }
    final check = position.inCheck;
    if (check && ply < 60) depth++;
    if (depth <= 0) return _quiesce(alpha, beta, ply);
    _tick();

    final slot = position.hash & (1 << _tableBits) - 1;
    var tableMove = 0;
    if (_tableKeys[slot] == position.hash) {
      final data = _tableData[slot];
      tableMove = data & 0xFFFFF;
      if ((data >> 37 & 127) >= depth) {
        var score = (data >> 20 & 0x1FFFF) - 65536;
        if (score > mateBound) score -= ply;
        if (score < -mateBound) score += ply;
        final kind = data >> 44 & 3;
        if (kind == _exact ||
            kind == _lower && score >= beta ||
            kind == _upper && score <= alpha) {
          return score;
        }
      }
    }

    final zeroWindow = beta - alpha == 1;
    if (allowNull &&
        zeroWindow &&
        !check &&
        depth >= 3 &&
        beta.abs() < mateBound &&
        position.evaluate() >= beta &&
        position.hasPieces(position.side)) {
      position.makeNull();
      final score = -_negamax(
        depth - 3,
        -beta,
        -beta + 1,
        ply + 1,
        allowNull: false,
      );
      position.unmake();
      if (score >= beta) return beta;
    }

    final moves = position.pseudoMoves();
    _order(moves, tableMove, ply);
    final before = alpha;
    var best = -mateScore, bestMove = 0, played = 0;
    for (final move in moves) {
      final quiet = !position.isCapture(move) && movePromotion(move) == 0;
      final historyIndex = position.board[moveFrom(move)] * 128 + moveTo(move);
      if (!position.make(move)) {
        position.unmake();
        continue;
      }
      played++;
      int score;
      if (played == 1) {
        score = -_negamax(depth - 1, -beta, -alpha, ply + 1);
      } else {
        // Späte ruhige Züge erst einmal flacher prüfen.
        final less = quiet && !check && depth >= 3 && played > 4
            ? (played > 12 ? 2 : 1)
            : 0;
        score = -_negamax(depth - 1 - less, -alpha - 1, -alpha, ply + 1);
        if (score > alpha && (less > 0 || score < beta)) {
          score = -_negamax(depth - 1, -beta, -alpha, ply + 1);
        }
      }
      position.unmake();
      if (score > best) {
        best = score;
        bestMove = move;
      }
      if (score > alpha) alpha = score;
      if (alpha >= beta) {
        if (quiet) {
          final k = min(ply, 127) * 2;
          if (_killers[k] != move) {
            _killers[k + 1] = _killers[k];
            _killers[k] = move;
          }
          _quietHistory[historyIndex] = min(
            _quietHistory[historyIndex] + depth * depth,
            80000,
          );
        }
        break;
      }
    }
    if (played == 0) return check ? ply - mateScore : 0;

    final kind = best >= beta ? _lower : (best > before ? _exact : _upper);
    var stored = best;
    if (stored > mateBound) stored += ply;
    if (stored < -mateBound) stored -= ply;
    _tableKeys[slot] = position.hash;
    _tableData[slot] =
        bestMove | (stored + 65536) << 20 | min(depth, 127) << 37 | kind << 44;
    return best;
  }

  /// Rechnet Schlagabtausche zu Ende, damit keine Figur scheinbar hängt.
  int _quiesce(int alpha, int beta, int ply) {
    _tick();
    final rest = position.evaluate();
    if (rest >= beta || ply > 100) return rest;
    var best = rest;
    if (rest > alpha) alpha = rest;
    final moves = position.pseudoMoves(capturesOnly: true);
    _order(moves, 0, ply);
    for (final move in moves) {
      const values = [0, 100, 320, 330, 500, 950, 0, 0];
      final gain = values[kindOf(position.board[moveTo(move)])];
      if (movePromotion(move) == 0 && gain > 0 && rest + gain + 200 < alpha) {
        continue;
      }
      if (!position.make(move)) {
        position.unmake();
        continue;
      }
      final score = -_quiesce(-beta, -alpha, ply + 1);
      position.unmake();
      if (score > best) best = score;
      if (score > alpha) alpha = score;
      if (alpha >= beta) break;
    }
    return best;
  }

  /// Aussichtsreiche Züge zuerst: Hashtabelle, Schlagen, Killer, Statistik.
  void _order(List<int> moves, int first, int ply) {
    final k = min(ply, 127) * 2;
    final board = position.board;
    int rate(int move) {
      if (move == first) return 1 << 30;
      final victim = kindOf(board[moveTo(move)]);
      final promotion = movePromotion(move);
      if (victim != 0 || promotion != 0) {
        return 1000000 +
            (victim + promotion) * 100 -
            kindOf(board[moveFrom(move)]);
      }
      if (move == _killers[k]) return 90001;
      if (move == _killers[k + 1]) return 90000;
      return _quietHistory[board[moveFrom(move)] * 128 + moveTo(move)];
    }

    final rates = [for (final move in moves) rate(move)];
    for (var i = 1; i < moves.length; i++) {
      final move = moves[i], value = rates[i];
      var j = i - 1;
      for (; j >= 0 && rates[j] < value; j--) {
        moves[j + 1] = moves[j];
        rates[j + 1] = rates[j];
      }
      moves[j + 1] = move;
      rates[j + 1] = value;
    }
  }

  void _tick() {
    if (++_nodes & 1023 == 0 && _clock.elapsedMilliseconds >= _limitMs) {
      throw _OutOfTime();
    }
  }
}
