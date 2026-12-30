import 'dart:math';
import 'dart:typed_data';

import 'piece_tables.dart';

/// Farben: 0 Weiß, 1 Schwarz.
const white = 0, black = 1;

/// Figurenarten; schwarze Figuren haben zusätzlich Bit 8 gesetzt.
const pawn = 1, knight = 2, bishop = 3, rook = 4, queen = 5, king = 6;

int kindOf(int piece) => piece & 7;
int colorOf(int piece) => piece >> 3;

/// Felder liegen im 0x88-Format vor: Reihe * 16 + Linie, a1 ist 0.
int squareOf(int file, int rank) => rank * 16 + file;
int fileOf(int square) => square & 7;
int rankOf(int square) => square >> 4;
String squareName(int square) =>
    '${'abcdefgh'[fileOf(square)]}${rankOf(square) + 1}';

/// Ein Zug steckt in einer Zahl: von (7 Bit), nach (7), Umwandlung (3), Art (3).
int moveFrom(int move) => move & 127;
int moveTo(int move) => move >> 7 & 127;
int movePromotion(int move) => move >> 14 & 7;
const _enPassant = 1 << 17, _castle = 1 << 18, _double = 1 << 19;

const knightSteps = [33, 31, 18, 14, -33, -31, -18, -14];
const diagonals = [17, 15, -17, -15];
const straights = [16, 1, -16, -1];
const allSteps = [16, 1, -16, -1, 17, 15, -17, -15];

const _phaseOf = [0, 0, 1, 1, 2, 4, 0, 0];

/// Fester Startwert: Alle Isolates brauchen dieselben Schlüssel.
final _keys = () {
  final random = Random(20261227);
  int next() => random.nextInt(1 << 32) << 32 | random.nextInt(1 << 32);
  return Int64List.fromList(
    List.generate(16 * 128 + 16 + 128 + 1, (_) => next()),
  );
}();
const _castlingKeys = 16 * 128, _epKeys = _castlingKeys + 16;
const _sideKey = _epKeys + 128;

Int32List _signedTable(List<int> values, List<List<int>> tables) {
  final result = Int32List(16 * 128);
  for (var kind = pawn; kind <= king; kind++) {
    for (var rank = 0; rank < 8; rank++) {
      for (var file = 0; file < 8; file++) {
        final square = squareOf(file, rank);
        final table = tables[kind - 1];
        result[kind * 128 + square] =
            values[kind - 1] + table[(7 - rank) * 8 + file];
        result[(kind + 8) * 128 + square] =
            -values[kind - 1] - table[rank * 8 + file];
      }
    }
  }
  return result;
}

final _mid = _signedTable(midValues, midTables);
final _end = _signedTable(endValues, endTables);

/// Welche Rochaderechte ein Zug von oder nach diesem Feld übrig lässt.
final _castlingMask = () {
  final mask = Uint8List(128)..fillRange(0, 128, 15);
  mask[squareOf(4, 0)] = 12;
  mask[squareOf(7, 0)] = 14;
  mask[squareOf(0, 0)] = 13;
  mask[squareOf(4, 7)] = 3;
  mask[squareOf(7, 7)] = 11;
  mask[squareOf(0, 7)] = 7;
  return mask;
}();

class _Undo {
  final int move, captured, castling, enPassant, halfmoves, hash;
  _Undo(
    this.move,
    this.captured,
    this.castling,
    this.enPassant,
    this.halfmoves,
    this.hash,
  );
}

/// Stellung mit allen Regeln. Züge werden gemacht und zurückgenommen.
class Position {
  static const startFen =
      'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

  final board = Uint8List(128);
  final kings = [0, 0];
  int side = white;

  /// Bits: 1 Weiß kurz, 2 Weiß lang, 4 Schwarz kurz, 8 Schwarz lang.
  int castling = 0;

  /// Zielfeld für en passant; nur gesetzt, wenn ein Bauer danebensteht.
  int enPassant = -1;
  int halfmoves = 0;
  int fullmoves = 1;
  int hash = 0;

  int _midScore = 0, _endScore = 0, _phase = 0;
  final _history = <_Undo>[];

  /// Frühere Stellungen aus der Partie, wenn diese hier aus einem FEN stammt.
  final List<int> earlier;

  Position.fromFen(String fen, {this.earlier = const []}) {
    final parts = fen.split(' ');
    var rank = 7, file = 0;
    for (final char in parts[0].split('')) {
      if (char == '/') {
        rank--;
        file = 0;
      } else if (int.tryParse(char) case final skip?) {
        file += skip;
      } else {
        final kind = ' pnbrqk'.indexOf(char.toLowerCase());
        final piece = char == char.toLowerCase() ? kind + 8 : kind;
        _put(piece, squareOf(file++, rank));
      }
    }
    if (parts[1] == 'b') {
      side = black;
      hash ^= _keys[_sideKey];
    }
    for (var i = 0; i < 4; i++) {
      if (parts[2].contains('KQkq'[i])) castling |= 1 << i;
    }
    hash ^= _keys[_castlingKeys + castling];
    if (parts[3] != '-') {
      _setEnPassant(
        squareOf('abcdefgh'.indexOf(parts[3][0]), int.parse(parts[3][1]) - 1),
      );
    }
    halfmoves = int.parse(parts[4]);
    fullmoves = int.parse(parts[5]);
  }

  Position.start() : this.fromFen(startFen);

  String toFen() {
    final rows = <String>[];
    for (var rank = 7; rank >= 0; rank--) {
      final row = StringBuffer();
      var empty = 0;
      for (var file = 0; file < 8; file++) {
        final piece = board[squareOf(file, rank)];
        if (piece == 0) {
          empty++;
          continue;
        }
        if (empty > 0) row.write(empty);
        empty = 0;
        final letter = ' pnbrqk'[kindOf(piece)];
        row.write(colorOf(piece) == white ? letter.toUpperCase() : letter);
      }
      if (empty > 0) row.write(empty);
      rows.add('$row');
    }
    final rights = [
      for (var i = 0; i < 4; i++)
        if (castling & 1 << i != 0) 'KQkq'[i],
    ].join();
    return '${rows.join('/')} ${side == white ? 'w' : 'b'} '
        '${rights.isEmpty ? '-' : rights} '
        '${enPassant < 0 ? '-' : squareName(enPassant)} $halfmoves $fullmoves';
  }

  /// Alle bisherigen Stellungen, für Wiederholungen in einem anderen Isolate.
  List<int> get pastHashes => [...earlier, for (final u in _history) u.hash];

  /// Bewertung aus Sicht der Seite am Zug, in Hundertstel eines Bauern.
  int evaluate() {
    final phase = min(_phase, 24);
    final score = (_midScore * phase + _endScore * (24 - phase)) ~/ 24;
    return side == white ? score : -score;
  }

  /// Hat die Seite noch mehr als König und Bauern?
  bool hasPieces(int color) {
    for (var s = 0; s < 120; s++) {
      if (s & 0x88 != 0) continue;
      final kind = kindOf(board[s]);
      if (kind > pawn && kind < king && colorOf(board[s]) == color) return true;
    }
    return false;
  }

  void _put(int piece, int square) {
    board[square] = piece;
    final index = piece * 128 + square;
    hash ^= _keys[index];
    _midScore += _mid[index];
    _endScore += _end[index];
    _phase += _phaseOf[kindOf(piece)];
    if (kindOf(piece) == king) kings[colorOf(piece)] = square;
  }

  void _remove(int square) {
    final piece = board[square];
    board[square] = 0;
    final index = piece * 128 + square;
    hash ^= _keys[index];
    _midScore -= _mid[index];
    _endScore -= _end[index];
    _phase -= _phaseOf[kindOf(piece)];
  }

  void _setEnPassant(int square) {
    if (enPassant >= 0) hash ^= _keys[_epKeys + enPassant];
    enPassant = -1;
    if (square < 0) return;
    // Bauern der Seite am Zug, die dorthin schlagen könnten.
    final back = side == white ? -16 : 16;
    final own = pawn + side * 8;
    for (final step in const [-1, 1]) {
      final from = square + back + step;
      if (from & 0x88 == 0 && board[from] == own) {
        enPassant = square;
        hash ^= _keys[_epKeys + square];
        return;
      }
    }
  }

  bool attacked(int square, int by) {
    final offset = by * 8;
    final back = by == white ? -16 : 16;
    for (final step in const [-1, 1]) {
      final from = square + back + step;
      if (from & 0x88 == 0 && board[from] == pawn + offset) return true;
    }
    for (final step in knightSteps) {
      final from = square + step;
      if (from & 0x88 == 0 && board[from] == knight + offset) return true;
    }
    for (var i = 0; i < 8; i++) {
      final step = allSteps[i];
      final slider = (i < 4 ? rook : bishop) + offset;
      var from = square + step;
      if (from & 0x88 == 0 && board[from] == king + offset) return true;
      while (from & 0x88 == 0) {
        final piece = board[from];
        if (piece != 0) {
          if (piece == slider || piece == queen + offset) return true;
          break;
        }
        from += step;
      }
    }
    return false;
  }

  /// Felder, die die Figur auf [from] angreift oder deckt.
  List<int> reach(int from) {
    final piece = board[from], kind = kindOf(piece);
    final up = colorOf(piece) == white ? 16 : -16;
    final steps = switch (kind) {
      pawn => [up - 1, up + 1],
      knight => knightSteps,
      bishop => diagonals,
      rook => straights,
      _ => allSteps,
    };
    final slides = kind == bishop || kind == rook || kind == queen;
    final squares = <int>[];
    for (final step in steps) {
      var to = from + step;
      while (to & 0x88 == 0) {
        squares.add(to);
        if (!slides || board[to] != 0) break;
        to += step;
      }
    }
    return squares;
  }

  bool get inCheck => attacked(kings[side], side ^ 1);

  /// Züge nach Gangart der Figuren. Ob der König dabei im Schach stünde,
  /// zeigt sich erst bei [make].
  List<int> pseudoMoves({bool capturesOnly = false}) {
    final moves = <int>[];
    for (var from = 0; from < 120; from++) {
      if (from & 0x88 != 0) continue;
      final piece = board[from];
      if (piece == 0 || colorOf(piece) != side) continue;
      switch (kindOf(piece)) {
        case pawn:
          _pawnMoves(moves, from, capturesOnly);
        case knight:
          _stepMoves(moves, from, knightSteps, false, capturesOnly);
        case bishop:
          _stepMoves(moves, from, diagonals, true, capturesOnly);
        case rook:
          _stepMoves(moves, from, straights, true, capturesOnly);
        case queen:
          _stepMoves(moves, from, allSteps, true, capturesOnly);
        case king:
          _stepMoves(moves, from, allSteps, false, capturesOnly);
          if (!capturesOnly) _castlingMoves(moves, from);
      }
    }
    return moves;
  }

  void _stepMoves(
    List<int> moves,
    int from,
    List<int> steps,
    bool slides,
    bool capturesOnly,
  ) {
    for (final step in steps) {
      var to = from + step;
      while (to & 0x88 == 0) {
        final target = board[to];
        if (target != 0) {
          if (colorOf(target) != side) moves.add(from | to << 7);
          break;
        }
        if (!capturesOnly) moves.add(from | to << 7);
        if (!slides) break;
        to += step;
      }
    }
  }

  void _pawnMoves(List<int> moves, int from, bool capturesOnly) {
    final up = side == white ? 16 : -16;
    final lastRank = side == white ? 7 : 0;
    void add(int to, [int flag = 0]) {
      if (rankOf(to) == lastRank) {
        for (final kind in const [queen, rook, bishop, knight]) {
          moves.add(from | to << 7 | kind << 14);
        }
      } else {
        moves.add(from | to << 7 | flag);
      }
    }

    for (final step in const [-1, 1]) {
      final to = from + up + step;
      if (to & 0x88 != 0) continue;
      if (board[to] != 0 && colorOf(board[to]) != side) add(to);
      if (to == enPassant) add(to, _enPassant);
    }
    final one = from + up;
    if (board[one] != 0) return;
    if (!capturesOnly || rankOf(one) == lastRank) add(one);
    if (capturesOnly || rankOf(from) != (side == white ? 1 : 6)) return;
    if (board[one + up] == 0) add(one + up, _double);
  }

  void _castlingMoves(List<int> moves, int from) {
    final rights = castling >> side * 2;
    if (rights & 1 != 0 && board[from + 1] == 0 && board[from + 2] == 0) {
      moves.add(from | from + 2 << 7 | _castle);
    }
    if (rights & 2 != 0 &&
        board[from - 1] == 0 &&
        board[from - 2] == 0 &&
        board[from - 3] == 0) {
      moves.add(from | from - 2 << 7 | _castle);
    }
  }

  /// Führt den Zug aus und meldet, ob er erlaubt war. Zurückgenommen werden
  /// muss er in jedem Fall mit [unmake].
  bool make(int move) {
    final from = moveFrom(move), to = moveTo(move);
    final mover = side, piece = board[from];
    var legal = true;
    if (move & _castle != 0) {
      legal =
          !attacked(from, mover ^ 1) && !attacked((from + to) >> 1, mover ^ 1);
    }
    final victim = move & _enPassant != 0
        ? to + (mover == white ? -16 : 16)
        : to;
    final captured = board[victim];
    _history.add(_Undo(move, captured, castling, enPassant, halfmoves, hash));

    if (captured != 0) _remove(victim);
    _remove(from);
    final promotion = movePromotion(move);
    _put(promotion == 0 ? piece : promotion + mover * 8, to);
    if (move & _castle != 0) {
      final short = to > from;
      _remove(short ? from + 3 : from - 4);
      _put(rook + mover * 8, short ? from + 1 : from - 1);
    }

    hash ^= _keys[_castlingKeys + castling];
    castling &= _castlingMask[from] & _castlingMask[to];
    hash ^= _keys[_castlingKeys + castling];
    halfmoves = captured != 0 || kindOf(piece) == pawn ? 0 : halfmoves + 1;
    if (mover == black) fullmoves++;
    side ^= 1;
    hash ^= _keys[_sideKey];
    _setEnPassant(move & _double != 0 ? (from + to) >> 1 : -1);
    return legal && !attacked(kings[mover], side);
  }

  /// Zahl der gemachten Züge, um mit [unmakeTo] dorthin zurückzukehren.
  int get movesMade => _history.length;

  void unmakeTo(int count) {
    while (_history.length > count) {
      unmake();
    }
  }

  void unmake() {
    final undo = _history.removeLast();
    final move = undo.move;
    side ^= 1;
    if (side == black) fullmoves--;
    if (move != 0) {
      final from = moveFrom(move), to = moveTo(move);
      final piece = movePromotion(move) != 0 ? pawn + side * 8 : board[to];
      _remove(to);
      _put(piece, from);
      if (undo.captured != 0) {
        _put(
          undo.captured,
          move & _enPassant != 0 ? to + (side == white ? -16 : 16) : to,
        );
      }
      if (move & _castle != 0) {
        final short = to > from;
        _remove(short ? from + 1 : from - 1);
        _put(rook + side * 8, short ? from + 3 : from - 4);
      }
    }
    castling = undo.castling;
    enPassant = undo.enPassant;
    halfmoves = undo.halfmoves;
    hash = undo.hash;
  }

  /// Nullzug für die Suche: Die andere Seite ist am Zug. Rückgängig wie sonst.
  void makeNull() {
    _history.add(_Undo(0, 0, castling, enPassant, halfmoves, hash));
    if (side == black) fullmoves++;
    halfmoves++;
    side ^= 1;
    hash ^= _keys[_sideKey];
    _setEnPassant(-1);
  }

  List<int> legalMoves() => pseudoMoves().where((move) {
    final legal = make(move);
    unmake();
    return legal;
  }).toList();

  bool isEnPassant(int move) => move & _enPassant != 0;

  bool isCapture(int move) =>
      board[moveTo(move)] != 0 || move & _enPassant != 0;

  /// Wie oft diese Stellung schon da war, die jetzige nicht mitgezählt.
  int get repetitions {
    var count = 0;
    final own = _history.length;
    for (var back = 2; back <= halfmoves; back += 2) {
      final index = own - back;
      if (index >= 0) {
        if (_history[index].hash == hash) count++;
      } else {
        final before = earlier.length + index;
        if (before < 0) break;
        if (earlier[before] == hash) count++;
      }
    }
    return count;
  }

  /// Kann keine Seite mehr mattsetzen? König gegen König, dazu höchstens eine
  /// Leichtfigur oder nur Läufer auf Feldern einer Farbe.
  bool get insufficientMaterial {
    var knights = 0;
    final bishops = [0, 0];
    for (var s = 0; s < 120; s++) {
      if (s & 0x88 != 0) continue;
      switch (kindOf(board[s])) {
        case pawn || rook || queen:
          return false;
        case knight:
          knights++;
        case bishop:
          bishops[(fileOf(s) + rankOf(s)) & 1]++;
      }
    }
    if (knights == 0) return bishops[0] == 0 || bishops[1] == 0;
    return knights == 1 && bishops[0] + bishops[1] == 0;
  }

  /// Hat die Seite nur noch ihren König?
  bool hasBareKing(int color) {
    for (var s = 0; s < 120; s++) {
      if (s & 0x88 == 0 &&
          board[s] != 0 &&
          colorOf(board[s]) == color &&
          kindOf(board[s]) != king) {
        return false;
      }
    }
    return true;
  }

  /// Deutsche Kurznotation, z. B. „Sf3“ oder „exd8D#“.
  String notation(int move) {
    const letters = ['', '', 'S', 'L', 'T', 'D', 'K'];
    final from = moveFrom(move), to = moveTo(move);
    final kind = kindOf(board[from]);
    final text = StringBuffer();
    if (move & _castle != 0) {
      text.write(to > from ? 'O-O' : 'O-O-O');
    } else {
      text.write(letters[kind]);
      final capture = isCapture(move);
      if (kind == pawn) {
        if (capture) text.write(squareName(from)[0]);
      } else {
        final rivals = legalMoves()
            .where((other) => moveTo(other) == to)
            .map(moveFrom)
            .where((other) => other != from && board[other] == board[from]);
        if (rivals.isNotEmpty) {
          if (rivals.every((other) => fileOf(other) != fileOf(from))) {
            text.write(squareName(from)[0]);
          } else if (rivals.every((other) => rankOf(other) != rankOf(from))) {
            text.write(squareName(from)[1]);
          } else {
            text.write(squareName(from));
          }
        }
      }
      if (capture) text.write('x');
      text.write(squareName(to));
      text.write(letters[movePromotion(move)]);
    }
    make(move);
    if (inCheck) text.write(legalMoves().isEmpty ? '#' : '+');
    unmake();
    return '$text';
  }
}
