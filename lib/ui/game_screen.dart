import 'dart:async';

import 'package:clock/clock.dart';
import 'package:material_ui/material_ui.dart' hide Page;
import 'package:flutter/services.dart';

import '../chess/game.dart';
import '../chess/position.dart';
import '../services/brain.dart';
import '../services/live/duel.dart';
import '../services/live/live.dart';
import '../services/live/network.dart';
import '../services/profile.dart';
import '../services/sounds.dart';
import 'analysis_screen.dart';
import 'board_view.dart';
import 'game_parts.dart';
import 'live_dialogs.dart';
import 'pieces.dart';
import 'result_banner.dart';
import 'widgets.dart';

class GameScreen extends StatefulWidget {
  final Profile profile;
  final Brain brain;
  final Sounds sounds;
  final LiveNetwork network;
  final int playerColor;

  /// Partie gegen einen Menschen; sonst spielt Vibi. Sie zählt nicht für die
  /// Elo, und die Uhren laufen immer weiter.
  final DuelGame? duel;

  const GameScreen({
    super.key,
    required this.profile,
    required this.brain,
    required this.sounds,
    required this.network,
    required this.playerColor,
    this.duel,
  });

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> with WidgetsBindingObserver {
  late final _game = ChessGame(widget.playerColor);

  /// Gilt für die ganze Partie, auch wenn die Einstellungen sich ändern.
  late final int _opponentElo = widget.profile.opponentElo;
  late final Duration? _limit = switch (_duel?.minutes ??
      widget.profile.minutes[_color]) {
    0 => null,
    final minutes => Duration(minutes: minutes),
  };

  final _thinkingTime = clock.stopwatch();
  final _timeLeft = ValueNotifier(Duration.zero);

  /// Zeit des menschlichen Gegners, ab seiner letzten Meldung gerechnet.
  final _otherThinking = clock.stopwatch();
  final _otherTime = ValueNotifier(Duration.zero);
  late Duration _otherLeft = _limit ?? Duration.zero;
  StreamSubscription<DuelEvent>? _events;
  Timer? _ticker;

  int? _selected;
  Set<int> _allowed = const {}, _forbidden = const {};
  String _message = 'Viel Erfolg! Du bist am Zug.';
  int _eloChange = 0;
  bool _paused = false;

  /// Überträgt die Partie an Zuschauer.
  late final _live = LiveHost(widget.network);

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
  DuelGame? get _duel => widget.duel;
  Position get _position => _game.position;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timeLeft.value = _otherTime.value = _limit ?? Duration.zero;
    _events = _duel?.events.listen(_receive);
    if (_limit != null) {
      _ticker = Timer.periodic(
        const Duration(milliseconds: 100),
        (_) => _checkTime(),
      );
    }
    _nextTurn();
    _share();
  }

  @override
  void setState(VoidCallback change) {
    super.setState(change);
    _share();
  }

  /// Gibt Zuschauern den neuesten Stand.
  void _share() => _live.update(
    LiveState(
      moves: _game.moves,
      playerColor: _color,
      elo: widget.profile.elo,
      eloChange: _eloChange,
      vibiElo: _vibiElo,
      message: _message,
      left: _limit == null ? null : _limit - _thinkingTime.elapsed,
      ticking: _thinkingTime.isRunning,
      ending: _game.ending,
      otherLeft: _duel == null || _limit == null ? null : _otherRest,
      score: _game.playerScore,
    ),
  );

  @override
  void dispose() {
    _live.dispose();
    _events?.cancel();
    _otherTime.dispose();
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
    // Ein Mensch wartet, da gibt es keine Pause.
    if (_duel != null) return;
    if (state == AppLifecycleState.resumed) {
      // In offenen Einstellungen steht die Uhr ebenfalls.
      if (_game.playersTurn && !_paused) _thinkingTime.start();
    } else if (state != AppLifecycleState.inactive) {
      _thinkingTime.stop();
    }
    _share();
  }

  void _checkTime() {
    final left = _limit! - _thinkingTime.elapsed;
    _timeLeft.value = left.isNegative ? Duration.zero : left;
    _otherTime.value = _otherRest;
    if (left <= Duration.zero && !_game.isOver) {
      _duel?.sendTimedOut();
      _game.runOutOfTime();
      _finish();
    }
  }

  Duration get _otherRest {
    final left = _otherLeft - _otherThinking.elapsed;
    return left.isNegative ? Duration.zero : left;
  }

  /// Vibis Spielstärke, wenn es mitspielt.
  int? get _vibiElo => _duel == null ? _opponentElo : null;

  /// Meldung vom Gerät des menschlichen Gegners.
  void _receive(DuelEvent event) {
    if (_game.isOver) return;
    switch (event) {
      case DuelMove(:final ply, :final move, :final left):
        if (ply != _game.moves.length ||
            _game.playersTurn ||
            !_position.legalMoves().contains(move)) {
          return _duel!.giveUp();
        }
        if (left != null) _otherLeft = left;
        _otherThinking.reset();
        setState(() {
          final text = _position.notation(move);
          _game.play(move);
          _message = _position.inCheck
              ? '$text. Schach! Rette deinen König.'
              : 'Dein Mitspieler spielt $text. Du bist dran.';
          _nextTurn();
        });
        HapticFeedback.lightImpact();
      case DuelResigned():
        _game.resign(byOpponent: true);
        _finish();
      case DuelTimedOut():
        _otherLeft = Duration.zero;
        _otherTime.value = Duration.zero;
        _game.runOutOfTime(ofOpponent: true);
        _finish();
    }
  }

  void _nextTurn() {
    if (_game.isOver) return _finish();
    if (_duel != null) {
      final own = _game.playersTurn;
      own ? _thinkingTime.start() : _thinkingTime.stop();
      own ? _otherThinking.stop() : _otherThinking.start();
      if (!own) {
        _message = _game.moves.isEmpty
            ? 'Viel Erfolg! Dein Mitspieler beginnt.'
            : 'Dein Mitspieler überlegt …';
      }
      return;
    }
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
    _otherThinking.stop();
    _ticker?.cancel();
    final won = _game.playerScore == 1;
    if (_duel case final duel?) {
      duel.over = true;
    } else {
      _eloChange = widget.profile.recordGame(
        opponent: _opponentElo,
        score: _game.playerScore!,
      );
    }
    final winner = _duel == null ? 'Ich gewinne' : 'Dein Mitspieler gewinnt';
    _message = switch (_game.ending!) {
      Ending.checkmate =>
        won ? 'Schachmatt! Stark gespielt.' : 'Schachmatt! $winner.',
      Ending.stalemate => 'Patt! Niemand gewinnt.',
      Ending.repetition => 'Dreimal dieselbe Stellung: Remis.',
      Ending.fiftyMoves => '50 Züge ohne Schlagen und Bauernzug: Remis.',
      Ending.material => 'Damit kann niemand mattsetzen: Remis.',
      Ending.timeout =>
        won
            ? 'Die Zeit deines Mitspielers ist um. Du gewinnst!'
            : 'Deine Zeit ist um. $winner.',
      Ending.timeoutMaterial =>
        _duel == null
            ? 'Deine Zeit ist um, aber mir fehlen die Figuren: Remis.'
            : 'Die Zeit ist um, aber zum Matt fehlen die Figuren: Remis.',
      Ending.resigned =>
        won
            ? 'Dein Mitspieler gibt auf. Du gewinnst!'
            : 'Du hast aufgegeben. Nächstes Mal!',
    };
    if (mounted) setState(_clearSelection);
    if (_game.playerScore != 0.5) {
      _fallen = _position.kings[won ? _color ^ 1 : _color];
    }
    _reveal = Timer(const Duration(milliseconds: 1000), () {
      // Wer aufgibt, braucht keinen großen Schriftzug.
      setState(() => _showResult = won || _game.ending != Ending.resigned);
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
    _duel?.sendMove(
      _game.moves.length,
      move,
      _limit == null ? null : _limit - _thinkingTime.elapsed,
    );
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
      text: _duel != null
          ? 'Dann gewinnt dein Mitspieler. Deine Elo bleibt unverändert.'
          : 'Aufgeben zählt als Niederlage. Ohne Wertung bleibt deine Elo '
                'unverändert.',
      options: [
        'WEITERSPIELEN',
        'AUFGEBEN',
        if (_duel == null) 'PARTIE NICHT WERTEN',
      ],
    );
    if (!mounted || choice == null || choice == 0) return false;
    // Inzwischen kann die Partie von selbst zu Ende sein.
    if (_game.isOver) return true;
    if (choice == 1) {
      _duel?.sendResigned();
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

  /// Hält die Uhr an, solange ein Fenster offen ist, außer gegen Menschen.
  Future<void> _pauseFor(Future<void> Function() window) async {
    if (_duel != null) {
      await window();
      if (mounted) setState(() {});
      return;
    }
    _thinkingTime.stop();
    _paused = true;
    _share();
    await window();
    _paused = false;
    if (!mounted) return;
    if (_game.playersTurn) _thinkingTime.start();
    // Vibi kann jetzt stumm sein.
    setState(() {});
  }

  Future<void> _settings() =>
      _pauseFor(() => openSettings(context, widget.profile));

  Future<void> _audience() => _pauseFor(() => openAudience(context, _live));

  void _analyse() => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => AnalysisScreen(
        moves: _game.moves,
        playerColor: _color,
        brain: widget.brain,
        sounds: widget.sounds,
        vibiMuted: widget.profile.vibiMuted,
        vibiElo: _vibiElo,
        playerScore: _game.playerScore!,
        ending: _game.ending!,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final mood = gameMood(
      surprised: _surprise != null,
      score: _game.playerScore,
      playersTurn: _game.playersTurn,
    );
    final result = _showResult
        ? resultOf(_game.playerScore!, _game.ending!)
        : null;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Page(
        onHome: _leave,
        left: LiveButton(host: _live, onPressed: _audience),
        bottom: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
          child: _game.isOver ? _afterGame() : _duringGame(),
        ),
        onSettings: _settings,
        child: BoardArea(
          text: widget.profile.vibiMuted ? null : _message,
          mood: mood,
          vibiElo: _vibiElo,
          below: StatusBar(
            elo: widget.profile.elo,
            eloChange: _game.isOver ? _eloChange : null,
            lead: materialLead(_position, _color),
            limited: _limit != null,
            timeLeft: _timeLeft,
            otherTime: _duel == null ? null : _otherTime,
            playersClock: _duel == null || _game.isOver
                ? null
                : _game.playersTurn,
          ),
          overlay: result == null
              ? null
              : ResultBanner(
                  text: result.$1,
                  color: result.$2,
                  onClose: () => setState(() => _showResult = false),
                ),
          board: BoardView(
            board: boardOf(_position),
            flipped: _color == black,
            selected: _selected,
            // Gegen Menschen zeigt das Brett, was zuletzt gespielt wurde.
            marked: _duel == null || _game.moves.isEmpty
                ? const {}
                : {moveFrom(_game.moves.last), moveTo(_game.moves.last)},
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
