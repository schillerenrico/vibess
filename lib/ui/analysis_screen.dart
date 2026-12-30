import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart' hide Page;

import '../chess/game.dart';
import '../chess/position.dart';
import '../chess/review.dart';
import '../services/brain.dart';
import '../services/sounds.dart';
import 'board_view.dart';
import 'theme.dart';
import 'vibi.dart';
import 'widgets.dart';

/// Stand vor einem Zug.
class _Moment {
  final Uint8List board;
  final String fen;
  final List<int> earlier;
  final int side;
  final int? check;

  _Moment(Position p)
    : board = boardOf(p),
      fen = p.toFen(),
      earlier = p.pastHashes,
      side = p.side,
      check = p.inCheck ? p.kings[p.side] : null;
}

/// Spielt die Partie noch einmal ab und hält an, wo der Spieler einen
/// deutlich besseren Zug hatte.
class AnalysisScreen extends StatefulWidget {
  final List<int> moves;
  final int playerColor;
  final Brain brain;
  final Sounds sounds;
  final bool vibiMuted;
  final int? vibiElo;

  /// Ausgang der Partie für den Spieler.
  final double playerScore;
  final Ending ending;

  const AnalysisScreen({
    super.key,
    required this.moves,
    required this.playerColor,
    required this.brain,
    required this.sounds,
    this.vibiMuted = false,
    required this.vibiElo,
    required this.playerScore,
    required this.ending,
  });

  @override
  State<AnalysisScreen> createState() => _AnalysisScreenState();
}

class _AnalysisScreenState extends State<AnalysisScreen> {
  static const _pace = Duration(milliseconds: 1000);

  /// So lange bleibt ein gelobter Zug stehen.
  static const _praisePause = Duration(milliseconds: 2500);

  final _moments = <_Moment>[];
  final _notations = <String>[];
  final _reviews = <int, MoveReview>{};

  /// So viele Züge sind auf dem Brett schon gespielt.
  int _ply = 0;
  bool _running = true;
  Timer? _timer;

  /// Der letzte Schritt nahm einen Zug zurück.
  bool _backwards = false;

  /// Urteil, dessen Klang schon zu hören war.
  (int, String)? _announced;
  Timer? _cue;

  /// Feld des besiegten Königs, sobald er am Ende zerbröckelt.
  int? _fallen;

  int get _end => widget.moves.length;
  bool _isPlayers(int ply) =>
      ply < _end && _moments[ply].side == widget.playerColor;

  /// Verbesserung an dieser Stelle, solange die Wiedergabe steht.
  MoveReview? get _hint {
    final review = _running ? null : _reviews[_ply];
    return review?.better == null ? null : review;
  }

  /// Der eben gespielte Zug des Spielers, wenn er ein Lob verdient.
  MoveReview? get _praise {
    if (_hint != null || _ply == 0) return null;
    final review = _reviews[_ply - 1];
    return review?.grade.praised ?? false ? review : null;
  }

  /// Die Wiedergabe hat die Berechnung eingeholt.
  bool get _waiting => _running && _isPlayers(_ply) && _reviews[_ply] == null;

  @override
  void initState() {
    super.initState();
    final position = Position.start();
    for (final move in widget.moves) {
      _moments.add(_Moment(position));
      _notations.add(position.notation(move));
      position.make(move);
    }
    _moments.add(_Moment(position));
    _reviewAll();
    _schedule();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _cue?.cancel();
    super.dispose();
  }

  /// Rechnet im Hintergrund voraus, während die Partie schon läuft.
  Future<void> _reviewAll() async {
    for (var ply = 0; ply < _end; ply++) {
      if (!_isPlayers(ply)) continue;
      final moment = _moments[ply];
      final review = await widget.brain.review(
        moment.fen,
        moment.earlier,
        widget.moves[ply],
      );
      if (!mounted) return;
      final awaited = _waiting && ply == _ply;
      setState(() => _reviews[ply] = review);
      awaited ? _step() : _announce();
    }
  }

  /// Lässt ein neu erschienenes Urteil kurz nach dem Zug erklingen.
  void _announce() {
    final verdict = _verdict;
    final current = verdict == null ? null : (_ply, verdict.$1);
    if (current == _announced) return;
    _announced = current;
    _cue?.cancel();
    if (verdict == null) return;
    final good = verdict.$2 == Palette.green;
    _cue = Timer(
      const Duration(milliseconds: 250),
      () => widget.sounds.play(good ? Sound.correct : Sound.wrong),
    );
  }

  void _schedule() {
    _announce();
    _timer?.cancel();
    if (_running) _timer = Timer(_praise == null ? _pace : _praisePause, _step);
  }

  void _moved(int captured) {
    // Beim Zurückgehen klingt jeder Zug gleich.
    widget.sounds.playMove(
      capture: captured != 0,
      check: !_backwards && _moments[_ply].check != null,
      promotion: !_backwards && movePromotion(widget.moves[_ply - 1]) != 0,
    );
    if (_ply != _end || widget.playerScore == 0.5) return;
    final loser = widget.playerScore == 1
        ? widget.playerColor ^ 1
        : widget.playerColor;
    final fallen = _moments[_end].board.indexOf(king + loser * 8);
    setState(() => _fallen = fallen);
  }

  /// Nächster Schritt der Wiedergabe: weiterspielen, warten oder anhalten.
  void _step() {
    if (!_running || _waiting) return;
    _backwards = false;
    setState(() {
      if (_ply == _end || _reviews[_ply]?.better != null) {
        _running = false;
      } else {
        _ply++;
        if (_ply == _end) _running = false;
      }
    });
    _schedule();
  }

  void _goTo(int ply) {
    _timer?.cancel();
    setState(() {
      _running = false;
      _backwards = ply < _ply;
      _ply = ply;
      _fallen = null;
    });
    _announce();
  }

  void _toggle() {
    _backwards = false;
    setState(() {
      if (_running) {
        _running = false;
      } else {
        _running = true;
        // An einer besprochenen Stelle geht es mit dem gespielten Zug weiter.
        if (_reviews[_ply]?.better != null) _ply++;
        if (_ply == _end) _running = false;
      }
    });
    _schedule();
  }

  /// Zurück zum Startbildschirm; vor dem Ende der Partie mit Rückfrage.
  Future<void> _leave() async {
    if (_ply != _end) {
      final resume = _running;
      _timer?.cancel();
      _running = false;
      final leave =
          await ask(
            context,
            title: 'Analyse beenden?',
            text: 'Du kommst zurück zur Startseite.',
            options: const ['WEITER ANSEHEN', 'BEENDEN'],
          ) ==
          1;
      if (!mounted) return;
      if (!leave) {
        setState(() => _running = resume);
        return _schedule();
      }
    }
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  String get _text {
    if (_hint case final hint?) return hint.comment;
    if (_waiting) return 'Einen Moment, ich rechne nach …';
    if (_ply == _end) {
      if (_reviews.length < _playerMoves) {
        return 'Das war die Partie. Ich rechne noch nach …';
      }
      final count = _mistakes.length;
      return switch (count) {
        0 => 'Das war die Partie. Ich hätte nichts besser gewusst!',
        1 => 'Das war die Partie. An einer Stelle ging es besser.',
        _ => 'Das war die Partie. An $count Stellen ging es besser.',
      };
    }
    if (_praise case final praise?) return praise.comment;
    if (_ply == 0) return 'Schauen wir uns deine Partie noch einmal an.';
    final number = (_ply + 1) ~/ 2;
    return '$number${_ply.isOdd ? '.' : ' …'} ${_notations[_ply - 1]}';
  }

  int get _playerMoves =>
      [for (var i = 0; i < _end; i++) i].where(_isPlayers).length;

  /// Überschrift und Farbe unter dem Brett.
  (String, Color)? get _verdict {
    if (_hint case final hint?) {
      return switch (hint.grade) {
        Grade.missed => ('Chance verpasst', Palette.yellow),
        Grade.blunder => ('Großer Fehler', Palette.red),
        _ => ('Kleiner Fehler', Palette.red),
      };
    }
    if (_ply == _end) {
      final color = switch (widget.playerScore) {
        1 => Palette.green,
        0 => Palette.red,
        _ => Palette.yellow,
      };
      return (
        switch (widget.ending) {
          Ending.checkmate => 'Schachmatt!',
          Ending.timeout => 'Zeit abgelaufen',
          Ending.resigned => 'Aufgegeben',
          _ => 'Remis',
        },
        color,
      );
    }
    return switch (_praise?.grade) {
      null => null,
      Grade.good => ('Guter Zug!', Palette.green),
      _ => ('Exzellenter Zug!', Palette.green),
    };
  }

  List<int> get _mistakes => [
    for (final MapEntry(:key, :value) in _reviews.entries)
      if (value.better != null) key,
  ];

  @override
  Widget build(BuildContext context) {
    final moment = _moments[_ply];
    final hint = _hint;
    // Am Halt sind Start und Ziel des gespielten Zuges markiert.
    final shown = hint != null
        ? widget.moves[_ply]
        : (_ply > 0 ? widget.moves[_ply - 1] : null);
    final atEnd = _ply == _end;
    final verdict = _verdict;
    final tint = verdict?.$2;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Page(
        onHome: _leave,
        onClose: _leave,
        bottom: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 26,
                child: verdict == null
                    ? null
                    : Text(
                        verdict.$1,
                        style: textStyle(19, weight: 800, color: verdict.$2),
                      ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  _arrowButton(
                    Icons.undo_rounded,
                    'Zug zurück',
                    tint,
                    _ply == 0 ? null : () => _goTo(_ply - 1),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ChunkyButton.text(
                      !atEnd && _running ? 'PAUSE' : 'WEITER',
                      primary: true,
                      fill: tint ?? Palette.green,
                      onPressed: atEnd ? _leave : _toggle,
                    ),
                  ),
                  const SizedBox(width: 12),
                  _arrowButton(
                    Icons.redo_rounded,
                    'Zug vor',
                    tint,
                    atEnd ? null : () => _goTo(_ply + 1),
                  ),
                ],
              ),
            ],
          ),
        ),
        child: Column(
          children: [
            Container(
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: Text('Partieanalyse', style: textStyle(24, weight: 900)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: SizedBox(
                height: 14,
                width: double.infinity,
                child: CustomPaint(
                  painter: _ProgressPainter(_ply / _end, [
                    for (final MapEntry(:key, :value) in _reviews.entries)
                      if (value.better != null)
                        key / _end
                      else if (value.grade.praised)
                        (key + 1) / _end,
                  ]),
                ),
              ),
            ),
            Expanded(
              child: BoardArea(
                text: widget.vibiMuted ? null : _text,
                mood: _mood,
                vibiElo: widget.vibiElo,
                board: BoardView(
                  board: moment.board,
                  flipped: widget.playerColor == black,
                  marked: shown == null
                      ? const {}
                      : {moveFrom(shown), moveTo(shown)},
                  markColor: switch ((hint, _praise)) {
                    (MoveReview(grade: Grade.missed), _) => const Color(
                      0x80FFB02E,
                    ),
                    (_?, _) => const Color(0x8FD9534F),
                    (_, _?) => const Color(0x803EE07A),
                    _ => const Color(0x4DE0A060),
                  },
                  fallen: _fallen,
                  onMoved: _moved,
                  check: _fallen == null ? moment.check : null,
                  arrow: hint == null
                      ? null
                      : (moveFrom(hint.better!), moveTo(hint.better!)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  VibiMood get _mood {
    if (_waiting) return VibiMood.thinking;
    if (_praise != null || _ply == _end && widget.playerScore == 1) {
      return VibiMood.happy;
    }
    return VibiMood.idle;
  }

  Widget _arrowButton(
    IconData icon,
    String label,
    Color? tint,
    VoidCallback? onPressed,
  ) => SizedBox(
    width: 58,
    child: ChunkyButton(
      label: label,
      onPressed: onPressed,
      child: Icon(icon, size: 28, color: tint ?? Palette.text),
    ),
  );
}

/// Fortschritt mit einem Punkt an jeder Stelle, an der angehalten wird.
class _ProgressPainter extends CustomPainter {
  final double progress;
  final List<double> stops;
  const _ProgressPainter(this.progress, this.stops);

  @override
  void paint(Canvas canvas, Size size) {
    final radius = Radius.circular(size.height / 2);
    void bar(double width, Color color) => canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, width, size.height), radius),
      Paint()..color = color,
    );
    bar(size.width, Palette.line);
    final length = size.width - size.height;
    if (progress > 0) bar(size.height + length * progress, Palette.green);
    for (final stop in stops) {
      canvas.drawCircle(
        Offset(size.height / 2 + length * stop, size.height / 2),
        size.height * 0.24,
        Paint()..color = stop <= progress ? Colors.white : Palette.muted,
      );
    }
  }

  @override
  bool shouldRepaint(_ProgressPainter old) => true;
}
