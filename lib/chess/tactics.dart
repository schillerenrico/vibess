import 'game.dart';
import 'position.dart';

enum Motif {
  doubleCheck('ein Doppelschach'),
  discovery('ein Abzug'),
  fork('eine Gabel'),
  skewer('ein Spieß'),
  pin('eine Fesselung'),
  removal('das Schlagen des Verteidigers'),
  sacrifice('ein Opfer'),
  underpromotion('eine Unterverwandlung'),
  promotion('eine Umwandlung'),
  enPassant('en passant');

  final String label;
  const Motif(this.label);
}

const _names = ['', 'Bauer', 'Springer', 'Läufer', 'Turm', 'Dame', 'König'];

/// „der Turm“, „den Turm“, „dem Turm“, „des Turms“.
String theNominative(int kind) =>
    '${kind == queen ? 'die' : 'der'} ${_names[kind]}';
String theAccusative(int kind) =>
    '${kind == queen ? 'die' : 'den'} ${kind == pawn ? 'Bauern' : _names[kind]}';
String _theDative(int kind) =>
    '${kind == queen ? 'der' : 'dem'} ${kind == pawn ? 'Bauern' : _names[kind]}';
String _theGenitive(int kind) => switch (kind) {
  queen => 'der Dame',
  pawn => 'des Bauern',
  _ => 'des ${_names[kind]}s',
};
String _your(int kind) => 'dein${kind == queen ? 'e' : ''} ${_names[kind]}';

/// „König und Turm“, „König, Dame und Turm“, „beide Türme“.
String _list(List<int> kinds) {
  if (kinds.length == 2 && kinds[0] == kinds[1]) {
    const both = ['', 'Bauern', 'Springer', 'Läufer', 'Türme', 'Damen'];
    return 'beide ${both[kinds[0]]}';
  }
  final names = [for (final kind in kinds) _names[kind]];
  return '${names.take(names.length - 1).join(', ')} und ${names.last}';
}

/// Ein taktisches Motiv, das ein Zug auf das Brett bringt.
class Tactic {
  final Motif motif;

  /// Art der Figur, die es ausführt.
  final int by;

  /// Arten der angegriffenen Figuren, bei Fesselung und Spieß die vordere
  /// zuerst.
  final List<int> targets;

  /// Beim Abzug: Er gibt Schach.
  final bool check;

  /// Beim Abzug: Arten, die die ziehende Figur dabei selbst angreift.
  final List<int> alsoHit;

  const Tactic(
    this.motif,
    this.by, [
    this.targets = const [],
    this.check = false,
    this.alsoHit = const [],
  ]);

  /// Arten, von denen das Motiv eine gewinnen soll.
  Iterable<int> get prey => targets.followedBy(alsoHit);

  /// Lohnt sich erst, wenn es danach etwas zu holen gibt.
  bool get needsProfit => switch (motif) {
    Motif.fork ||
    Motif.skewer ||
    Motif.pin ||
    Motif.discovery ||
    Motif.doubleCheck ||
    Motif.removal => true,
    _ => false,
  };

  /// Lob für den, der den Zug gefunden hat.
  String get praise => switch (motif) {
    Motif.doubleCheck => 'Doppelschach! Da hilft nur ein Zug mit dem König.',
    Motif.discovery =>
      '${check ? 'Abzugsschach' : 'Abzugsangriff'}! Jetzt greift '
          '${_your(by)} ${theAccusative(targets.first)} an.',
    Motif.fork =>
      'Gabel! ${_capital(_your(by))} greift ${_list(targets)} '
          'gleichzeitig an.',
    Motif.skewer =>
      'Spieß! Weicht ${theNominative(targets[0])} aus, fällt '
          '${theNominative(targets[1])} dahinter.',
    Motif.pin =>
      targets[1] == king
          ? 'Fesselung! ${_capital(theNominative(targets[0]))} darf nicht '
                'weg, dahinter steht der König.'
          : 'Fesselung! Zieht ${theNominative(targets[0])} weg, fällt '
                '${theNominative(targets[1])}.',
    Motif.removal =>
      'Verteidiger geschlagen! Jetzt hängt ${theNominative(targets.first)}.',
    Motif.sacrifice =>
      'Starkes Opfer! ${_capital(theAccusative(by))} zu nehmen, wird teuer.',
    Motif.underpromotion => 'Klasse, hier ist die Dame nicht die beste Wahl!',
    Motif.promotion => 'Umgewandelt! Aus dem Bauern wird eine Dame.',
    Motif.enPassant => 'En passant! Diesen Schlag übersehen viele.',
  };

  /// Hinweis für den, der [move] übersehen hat.
  String missed(String move) => switch (motif) {
    Motif.doubleCheck => 'Mit $move war ein Doppelschach möglich.',
    Motif.discovery =>
      check
          ? 'Mit $move war ein Abzugsschach möglich.'
          : 'Mit $move war ein Abzugsangriff auf '
                '${theAccusative(targets.first)} möglich.',
    Motif.fork => 'Mit $move konntest du ${_list(targets)} gabeln.',
    Motif.skewer =>
      'Mit $move war ein Spieß drin: Hinter ${_theDative(targets[0])} steht '
          '${theNominative(targets[1])}.',
    Motif.pin =>
      'Mit $move konntest du ${theAccusative(targets[0])} an '
          '${theAccusative(targets[1])} fesseln.',
    Motif.removal =>
      'Mit $move konntest du den Verteidiger '
          '${_theGenitive(targets.first)} schlagen.',
    Motif.sacrifice => 'Mit $move war ein starkes Opfer möglich.',
    Motif.underpromotion => '$move wäre die bessere Umwandlung gewesen.',
    Motif.promotion => 'Mit $move konntest du den Bauern umwandeln.',
    Motif.enPassant => 'Hier ging en passant: $move war stärker.',
  };
}

String _capital(String text) => text[0].toUpperCase() + text.substring(1);

/// Motive, die [move] auf das Brett bringt, die stärksten zuerst. Ob sie auch
/// etwas einbringen, zeigt erst die Suche.
List<Tactic> tacticsOf(Position position, int move) {
  final from = moveFrom(move), to = moveTo(move);
  final own = position.side, other = own ^ 1;
  final board = position.board;
  final captured = kindOf(board[to]);
  final enPassant = position.isEnPassant(move);

  // Vorher angegriffene Felder der eigenen Langschrittler.
  final before = <int, Set<int>>{};
  for (var s = 0; s < 120; s++) {
    if (s & 0x88 != 0 || s == from || board[s] == 0) continue;
    final kind = kindOf(board[s]);
    if (colorOf(board[s]) == own && kind >= bishop && kind <= queen) {
      before[s] = position.reach(s).toSet();
    }
  }
  final oldLines = _lines(position, from).map((line) => line.$1).toSet();
  // Was die geschlagene Figur gedeckt hat.
  final guarded = captured == 0
      ? const <int>[]
      : [
          for (final s in position.reach(to))
            if (board[s] != 0 &&
                colorOf(board[s]) == other &&
                pieceValues[kindOf(board[s])] >= 3 &&
                position.attacked(s, own))
              s,
        ];
  // Eine Figur, die ohnehin verloren war, ist kein Opfer.
  final wasHanging = _loss(position, from) >= 2;

  final result = <Tactic>[];
  position.make(move);
  final by = kindOf(board[to]);

  bool worthwhile(int square, int attacker) {
    final piece = board[square], kind = kindOf(piece);
    if (piece == 0 || colorOf(piece) != other) return false;
    return kind == king ||
        pieceValues[kind] > pieceValues[attacker] && attacker != king ||
        pieceValues[kind] >= 3 && !position.attacked(square, other);
  }

  int byValue(int a, int b) => b.compareTo(a);
  final hit = position.reach(to).where((s) => worthwhile(s, by)).toList();

  for (final MapEntry(key: s, value: seen) in before.entries) {
    // Der Turm einer Rochade steht jetzt woanders.
    if (kindOf(board[s]) < bishop || colorOf(board[s]) != own) continue;
    final slider = kindOf(board[s]);
    final opened = [
      for (final square in position.reach(s))
        if (!seen.contains(square) && worthwhile(square, slider))
          kindOf(board[square]),
    ]..sort(byValue);
    if (opened.isEmpty) continue;
    final check = opened.first == king;
    final also = [for (final square in hit) kindOf(board[square])];
    result.add(
      check && hit.any((square) => kindOf(board[square]) == king)
          ? Tactic(Motif.doubleCheck, by, opened, true, also)
          : Tactic(Motif.discovery, slider, opened, check, also),
    );
  }

  if (hit.length >= 2) {
    final kinds = [for (final square in hit) kindOf(board[square])]
      ..sort(byValue);
    result.add(Tactic(Motif.fork, by, kinds.take(3).toList()));
  }

  for (final (squares, front, back) in _lines(position, to)) {
    if (oldLines.contains(squares)) continue;
    final a = pieceValues[front], b = pieceValues[back];
    if (front == king || back != king && a > b) {
      if (b >= 3 && (front == king || a > pieceValues[by])) {
        result.add(Tactic(Motif.skewer, by, [front, back]));
      }
    } else if (a >= 3 && (back == king || b > a && b > pieceValues[by])) {
      result.add(Tactic(Motif.pin, by, [front, back]));
    }
  }

  for (final square in guarded) {
    if (board[square] != 0 &&
        position.attacked(square, own) &&
        !position.attacked(square, other)) {
      result.add(Tactic(Motif.removal, by, [kindOf(board[square])]));
    }
  }

  if (!wasHanging &&
      by != king &&
      movePromotion(move) == 0 &&
      _loss(position, to) - pieceValues[captured] >= 2) {
    result.add(Tactic(Motif.sacrifice, by));
  }
  position.unmake();

  switch (movePromotion(move)) {
    case 0:
      break;
    case queen:
      result.add(const Tactic(Motif.promotion, pawn));
    default:
      result.add(const Tactic(Motif.underpromotion, pawn));
  }
  if (enPassant) result.add(const Tactic(Motif.enPassant, pawn));
  return result..sort((a, b) => a.motif.index.compareTo(b.motif.index));
}

/// Je zwei gegnerische Figuren hintereinander in einer Wirkungslinie der Figur
/// auf [from]: ihre Felder als eine Zahl, dann die vordere und hintere Art.
List<(int, int, int)> _lines(Position position, int from) {
  final board = position.board, piece = board[from];
  final steps = switch (kindOf(piece)) {
    bishop => diagonals,
    rook => straights,
    queen => allSteps,
    _ => const <int>[],
  };
  final lines = <(int, int, int)>[];
  for (final step in steps) {
    final found = <int>[];
    for (var s = from + step; s & 0x88 == 0 && found.length < 2; s += step) {
      if (board[s] == 0) continue;
      if (colorOf(board[s]) == colorOf(piece)) break;
      found.add(s);
    }
    if (found case [final front, final back]) {
      lines.add((front << 7 | back, kindOf(board[front]), kindOf(board[back])));
    }
  }
  return lines;
}

/// So viele Punkte verliert, wer die Figur auf [square] schlagen lässt; für den
/// ersten Tausch auf dem Feld gerechnet.
int _loss(Position position, int square) {
  final piece = position.board[square];
  final owner = colorOf(piece), value = pieceValues[kindOf(piece)];
  final passed = position.side == owner;
  // Im Schach darf niemand aussetzen, dann zählt die Drohung nicht.
  if (passed && position.inCheck) return 0;
  if (passed) position.makeNull();
  var worst = 0;
  for (final move in position.legalMoves()) {
    if (moveTo(move) != square) continue;
    final attacker = pieceValues[kindOf(position.board[moveFrom(move)])];
    position.make(move);
    final back = position.legalMoves().any((m) => moveTo(m) == square);
    position.unmake();
    final loss = back ? value - attacker : value;
    if (loss > worst) worst = loss;
  }
  if (passed) position.unmake();
  return worst;
}
