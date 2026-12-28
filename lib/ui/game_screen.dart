import 'dart:async';
import 'dart:math' as math;

import 'package:clock/clock.dart';
import 'package:material_ui/material_ui.dart' hide Page;
import 'package:flutter/services.dart';

import '../chess/game.dart';
import '../chess/position.dart';
import '../services/brain.dart';
import '../services/profile.dart';
import '../services/sounds.dart';
import 'analysis_screen.dart';
import 'board_view.dart';
import 'pieces.dart';
import 'result_banner.dart';
import 'theme.dart';
import 'vibi.dart';
import 'widgets.dart';

class GameScreen extends StatefulWidget {
  final Profile profile;
  final Brain brain;
  final Sounds sounds;
  final int playerColor;

  const GameScreen({
    super.key,
    required this.profile,
    required this.brain,
    required this.sounds,
    required this.playerColor,
  });

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> with WidgetsBindingObserver {
  late final _game = ChessGame(widget.playerColor);

  /// Gilt für die ganze Partie, auch wenn die Einstellungen sich ändern.
  late final int _opponentElo = widget.profile.opponentElo;
  late final Duration? _limit = switch (widget.profile.minutes[_color]) {
    0 => null,
    final minutes => Duration(minutes: minutes),
  };

  final _thinkingTime = clock.stopwatch();
  final _timeLeft = ValueNotifier(Duration.zero);
  Timer? _ticker;

  int? _selected;
  Set<int> _allowed = const {}, _forbidden = const {};
  String _message = 'Viel Erfolg! Du bist am Zug.';
  int _eloChange = 0;
  bool _inSettings = false;

  /// Ohne Wertung verlassen; Vibis letzte Antwort zählt nicht mehr.
  bool _discarded = false;

  /// Vibi staunt kurz über eine geschlagene Figur.
  Timer? _surprise;

  /// Lässt den Ausgang erscheinen, sobald der letzte Zug zu sehen war.
  Timer? _reveal;
  bool _showResult = false;

  /// Feld des besiegten Königs, sobald er zerbröckelt.
  int? _fallen;

  int get _color => widget.playerColor;
  Position get _position => _game.position;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timeLeft.value = _limit ?? Duration.zero;
    if (_limit != null) {
      _ticker = Timer.periodic(
        const Duration(milliseconds: 100),
        (_) => _checkTime(),
      );
    }
    _nextTurn();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.cancel();
    _surprise?.cancel();
    _reveal?.cancel();
    _timeLeft.dispose();
    super.dispose();
  }

  /// Liegt die App im Hintergrund, steht die Uhr.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // In den offenen Einstellungen steht die Uhr ebenfalls.
      if (_game.playersTurn && !_inSettings) _thinkingTime.start();
    } else if (state != AppLifecycleState.inactive) {
      _thinkingTime.stop();
    }
  }

  void _checkTime() {
    final left = _limit! - _thinkingTime.elapsed;
    _timeLeft.value = left.isNegative ? Duration.zero : left;
    if (left <= Duration.zero && !_game.isOver) {
      _game.runOutOfTime();
      _finish();
    }
  }

  void _nextTurn() {
    if (_game.isOver) return _finish();
    if (_game.playersTurn) {
      _thinkingTime.start();
    } else {
      _thinkingTime.stop();
      _reply();
    }
  }

  Future<void> _reply() async {
    _message = _position.inCheck
        ? 'Uff, ich stehe im Schach …'
        : 'Hm, lass mich überlegen …';
    // Eine Antwort ohne jede Pause wirkt gehetzt.
    final (move, _) = await (
      widget.brain.chooseReply(_position, _opponentElo),
      Future<void>.delayed(const Duration(milliseconds: 900)),
    ).wait;
    if (!mounted || _game.isOver || _discarded) return;
    setState(() {
      final text = _position.notation(move);
      _game.play(move);
      _message = _position.inCheck
          ? '$text. Schach! Rette deinen König.'
          : 'Ich spiele $text. Du bist dran.';
      _nextTurn();
    });
    HapticFeedback.lightImpact();
  }

  void _finish() {
    _thinkingTime.stop();
    _ticker?.cancel();
    _eloChange = widget.profile.recordGame(
      opponent: _opponentElo,
      score: _game.playerScore!,
    );
    final won = _game.playerScore == 1;
    _message = switch (_game.ending!) {
      Ending.checkmate =>
        won ? 'Schachmatt! Stark gespielt.' : 'Schachmatt! Ich gewinne.',
      Ending.stalemate => 'Patt! Niemand gewinnt.',
      Ending.repetition => 'Dreimal dieselbe Stellung: Remis.',
      Ending.fiftyMoves => '50 Züge ohne Schlagen und Bauernzug: Remis.',
      Ending.material => 'Damit kann niemand mattsetzen: Remis.',
      Ending.timeout => 'Deine Zeit ist um. Ich gewinne.',
      Ending.timeoutMaterial =>
        'Deine Zeit ist um, aber mir fehlen die Figuren: Remis.',
      Ending.resigned => 'Du hast aufgegeben. Nächstes Mal!',
    };
    if (mounted) setState(_clearSelection);
    if (_game.playerScore != 0.5) {
      _fallen = _position.kings[won ? _color ^ 1 : _color];
    }
    _reveal = Timer(const Duration(milliseconds: 1000), () {
      // Wer aufgibt, braucht keinen großen Schriftzug.
      setState(() => _showResult = _game.ending != Ending.resigned);
      widget.sounds.play(_game.playerScore == 1 ? Sound.win : Sound.wrong);
    });
  }

  void _moved(int captured) {
    widget.sounds.playMove(
      capture: captured != 0,
      check: _position.inCheck,
      promotion: movePromotion(_game.moves.last) != 0,
    );
    if (captured == 0 || colorOf(captured) == _color) return;
    _surprise?.cancel();
    setState(() {
      _surprise = Timer(
        const Duration(milliseconds: 1400),
        () => setState(() => _surprise = null),
      );
    });
  }

  (String, Color) get _result => switch ((_game.playerScore, _game.ending)) {
    (1, _) => ('SIEG!', Palette.green),
    (0, Ending.timeout) => ('ZEIT UM!', Palette.red),
    (0, _) => ('MATT!', Palette.red),
    _ => ('REMIS!', Palette.yellow),
  };

  void _clearSelection() {
    _selected = null;
    _allowed = _forbidden = const {};
  }

  bool _select(int square) {
    final piece = _position.board[square];
    if (!_game.playersTurn || piece == 0 || colorOf(piece) != _color) {
      return false;
    }
    final targets = targetsOf(_position, square);
    setState(() {
      _selected = square;
      _allowed = targets.allowed;
      _forbidden = targets.forbidden;
    });
    return true;
  }

  /// Ist schon eine andere Figur gewählt, wechselt Wischen nur die Auswahl.
  bool _canDrag(int square) {
    final free = _selected == null || _selected == square;
    return _select(square) && free;
  }

  void _drop(int from, int? to) {
    if (_allowed.contains(to) || _forbidden.contains(to)) {
      _tryMove(from, to!);
    } else {
      setState(_clearSelection);
    }
  }

  void _tap(int square) {
    final from = _selected;
    if (from == square) return setState(_clearSelection);
    if (from != null &&
        (_allowed.contains(square) || _forbidden.contains(square))) {
      _tryMove(from, square);
    } else if (!_select(square)) {
      setState(_clearSelection);
    }
  }

  Future<void> _tryMove(int from, int to) async {
    if (!_game.playersTurn) return;
    if (_forbidden.contains(to)) {
      setState(
        () => _message = _position.inCheck
            ? 'Das geht nicht: Dein König steht im Schach.'
            : from == _position.kings[_color]
            ? 'Das geht nicht: Dein König käme ins Schach.'
            : 'Das geht nicht: Diese Figur schützt deinen König.',
      );
      return;
    }
    final moves = _position
        .legalMoves()
        .where((move) => moveFrom(move) == from && moveTo(move) == to)
        .toList();
    if (moves.isEmpty) return;
    var move = moves.first;
    if (moves.length > 1) {
      final kind = await _askPromotion();
      if (kind == null || !mounted || !_game.playersTurn) return;
      move = moves.firstWhere((move) => movePromotion(move) == kind);
    }
    HapticFeedback.lightImpact();
    setState(() {
      _clearSelection();
      _game.play(move);
      _nextTurn();
    });
  }

  Future<int?> _askPromotion() => showDialog<int>(
    context: context,
    builder: (context) => Panel(
      title: 'Bauer umwandeln',
      child: Row(
        children: [
          for (final (kind, name) in const [
            (queen, 'Dame'),
            (rook, 'Turm'),
            (bishop, 'Läufer'),
            (knight, 'Springer'),
          ])
            Expanded(
              child: IconButton(
                tooltip: name,
                onPressed: () => Navigator.of(context).pop(kind),
                icon: AspectRatio(
                  aspectRatio: 1,
                  child: FittedBox(
                    child: PieceView(kind + _color * 8, size: 64),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );

  /// Fragt, wie die laufende Partie enden soll. Liefert false, wenn sie
  /// weitergeht.
  Future<bool> _endEarly() async {
    final choice = await ask(
      context,
      title: 'Partie beenden?',
      text:
          'Aufgeben zählt als Niederlage. Ohne Wertung bleibt deine Elo '
          'unverändert.',
      options: const ['WEITERSPIELEN', 'AUFGEBEN', 'PARTIE NICHT WERTEN'],
    );
    if (!mounted || choice == null || choice == 0) return false;
    // Inzwischen kann die Partie von selbst zu Ende sein.
    if (_game.isOver) return true;
    if (choice == 1) {
      _game.resign();
      _finish();
    } else {
      _discarded = true;
      _ticker?.cancel();
      Navigator.of(context).pop();
    }
    return true;
  }

  Future<void> _leave() async {
    if (!_game.isOver && !await _endEarly()) return;
    if (mounted && !_discarded) Navigator.of(context).pop();
  }

  Future<void> _settings() async {
    _thinkingTime.stop();
    _inSettings = true;
    await openSettings(context, widget.profile);
    _inSettings = false;
    if (!mounted) return;
    // Vibi kann jetzt stumm sein.
    setState(() {});
    if (_game.playersTurn) _thinkingTime.start();
  }

  void _analyse() => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => AnalysisScreen(
        moves: _game.moves,
        playerColor: _color,
        brain: widget.brain,
        sounds: widget.sounds,
        vibiMuted: widget.profile.vibiMuted,
        playerScore: _game.playerScore!,
        ending: _game.ending!,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final mood = _surprise != null
        ? VibiMood.surprised
        : _game.isOver
        ? switch (_game.playerScore) {
            1 => VibiMood.happy,
            0 => VibiMood.sad,
            _ => VibiMood.idle,
          }
        : (_game.playersTurn ? VibiMood.idle : VibiMood.thinking);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Page(
        onHome: _leave,
        bottom: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
          child: _game.isOver ? _afterGame() : _duringGame(),
        ),
        onSettings: _settings,
        child: BoardArea(
          text: widget.profile.vibiMuted ? null : _message,
          mood: mood,
          below: _statusBar(),
          overlay: !_showResult
              ? null
              : ResultBanner(
                  text: _result.$1,
                  color: _result.$2,
                  onClose: () => setState(() => _showResult = false),
                ),
          board: BoardView(
            board: boardOf(_position),
            flipped: _color == black,
            selected: _selected,
            allowed: _allowed,
            forbidden: _forbidden,
            fallen: _fallen,
            showGains: true,
            onMoved: _moved,
            check: _position.inCheck && _fallen == null
                ? _position.kings[_position.side]
                : null,
            onTap: _tap,
            canDrag: _canDrag,
            onDrop: _drop,
          ),
        ),
      ),
    );
  }

  /// Elo, Punkte und Zeit in einem Block.
  Widget _statusBar() {
    final lead = materialLead(_position, _color);
    final leadColor = lead < 0 ? Palette.red : Palette.green;
    const cool = Color(0xFFA3AEBB);
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: Palette.line, width: 2),
        borderRadius: BorderRadius.circular(21),
      ),
      child: Row(
        children: [
          Expanded(
            child: _status(
              null,
              'ELO ${widget.profile.elo}',
              cool,
              extra: !_game.isOver
                  ? null
                  : switch (_eloChange) {
                      0 => ('±0', Palette.muted),
                      < 0 => ('−${-_eloChange}', Palette.red),
                      _ => ('+$_eloChange', Palette.green),
                    },
            ),
          ),
          const VerticalDivider(width: 2, thickness: 2, color: Palette.line),
          Expanded(
            child: _status(
              Icon(
                lead < 0
                    ? Icons.arrow_downward_rounded
                    : Icons.arrow_upward_rounded,
                size: 19,
                color: leadColor,
              ),
              lead.abs() == 1 ? '1 PUNKT' : '${lead.abs()} PUNKTE',
              leadColor,
            ),
          ),
          const VerticalDivider(width: 2, thickness: 2, color: Palette.line),
          Expanded(
            child: ValueListenableBuilder(
              valueListenable: _timeLeft,
              builder: (context, left, _) {
                // Aufrunden, damit 0:00 erst bei abgelaufener Zeit erscheint.
                final seconds = (left.inMilliseconds / 1000).ceil();
                final color = _limit != null && seconds <= 20
                    ? Palette.red
                    : cool;
                return _status(
                  CustomPaint(
                    size: const Size.square(17),
                    painter: _DialPainter(seconds, color),
                  ),
                  _limit == null
                      ? '∞'
                      : '${seconds ~/ 60}:'
                            '${'${seconds % 60}'.padLeft(2, '0')}',
                  color,
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _status(
    Widget? icon,
    String text,
    Color color, {
    (String, Color)? extra,
  }) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 6),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        children: [
          if (icon != null) ...[icon, const SizedBox(width: 6)],
          Text(text, style: textStyle(14, weight: 800, color: color)),
          if (extra != null) ...[
            const SizedBox(width: 6),
            Text(extra.$1, style: textStyle(14, weight: 800, color: extra.$2)),
          ],
        ],
      ),
    ),
  );

  Widget _duringGame() => Row(
    children: [
      Expanded(child: ChunkyButton.text('AUFGEBEN', onPressed: _endEarly)),
    ],
  );

  Widget _afterGame() => Row(
    children: [
      Expanded(
        child: ChunkyButton.text(
          'WEITER',
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: ChunkyButton.text(
          'ANALYSE',
          primary: true,
          onPressed: _game.moves.isEmpty ? null : _analyse,
        ),
      ),
    ],
  );
}

/// Kleine Uhr mit Sekundenzeiger.
class _DialPainter extends CustomPainter {
  final int seconds;
  final Color color;
  const _DialPainter(this.seconds, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero), radius = size.width / 2;
    canvas.drawCircle(center, radius, Paint()..color = color);
    final hand = Offset.fromDirection(
      -math.pi / 2 - seconds % 60 / 60 * 2 * math.pi,
      radius * 0.62,
    );
    canvas.drawLine(
      center,
      center + hand,
      Paint()
        ..color = Palette.background
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_DialPainter old) =>
      old.seconds != seconds || old.color != color;
}
