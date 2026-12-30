import 'dart:async';

import 'package:clock/clock.dart';
import 'package:material_ui/material_ui.dart' hide Page;

import '../chess/game.dart';
import '../chess/position.dart';
import '../services/live/live.dart';
import '../services/live/network.dart';
import '../services/profile.dart';
import '../services/sounds.dart';
import 'board_view.dart';
import 'game_parts.dart';
import 'result_banner.dart';
import 'widgets.dart';

/// Eine fremde Partie aus Sicht ihres Spielers, zum Zuschauen.
class WatchScreen extends StatefulWidget {
  final LiveWatch watch;
  final Profile profile;
  final Sounds sounds;
  const WatchScreen({
    super.key,
    required this.watch,
    required this.profile,
    required this.sounds,
  });

  @override
  State<WatchScreen> createState() => _WatchScreenState();
}

class _WatchScreenState extends State<WatchScreen> {
  late LiveState _state;
  late Position _position;

  final _timeLeft = ValueNotifier(Duration.zero);
  final _otherTime = ValueNotifier(Duration.zero);

  /// Seit dem letzten Stand vergangene Bedenkzeit, erst die des Spielers.
  var _since = clock.stopwatch(), _otherSince = clock.stopwatch();
  late final Timer _ticker;

  /// Vibi staunt kurz über eine geschlagene Figur.
  Timer? _surprise;
  Timer? _reveal;
  bool _showResult = false;

  double? get _score => _state.scoreFor(_position);

  @override
  void initState() {
    super.initState();
    _show(widget.watch.state.value);
    widget.watch.state.addListener(_update);
    widget.watch.ended.then(_lost);
    _ticker = Timer.periodic(
      const Duration(milliseconds: 100),
      (_) => _showTime(),
    );
  }

  @override
  void dispose() {
    widget.watch.state.removeListener(_update);
    widget.watch.close();
    _ticker.cancel();
    _surprise?.cancel();
    _reveal?.cancel();
    _timeLeft.dispose();
    _otherTime.dispose();
    super.dispose();
  }

  void _update() => setState(() => _show(widget.watch.state.value));

  void _show(LiveState state) {
    _state = state;
    _position = Position.start();
    state.moves.forEach(_position.make);
    _since = clock.stopwatch();
    if (state.ticking) _since.start();
    _otherSince = clock.stopwatch();
    if (!state.ticking && state.ending == null) _otherSince.start();
    _showTime();
    if (state.ending == null || _reveal != null) return;
    _reveal = Timer(const Duration(milliseconds: 1000), () {
      setState(() => _showResult = true);
      widget.sounds.play(_score == 1 ? Sound.win : Sound.wrong);
    });
  }

  void _showTime() {
    Duration rest(Duration? left, Stopwatch since) {
      final rest = (left ?? Duration.zero) - since.elapsed;
      return rest.isNegative ? Duration.zero : rest;
    }

    _timeLeft.value = rest(_state.left, _since);
    _otherTime.value = rest(_state.otherLeft, _otherSince);
  }

  void _lost(LiveError reason) {
    if (!mounted) return;
    final navigator = Navigator.of(context);
    navigator.popUntil((route) => route.isFirst);
    tell(navigator.context, 'Zuschauen beendet', reason.text);
  }

  void _leave() => Navigator.of(context).pop();

  void _moved(int captured) {
    widget.sounds.playMove(
      capture: captured != 0,
      check: _position.inCheck,
      promotion:
          _state.moves.isNotEmpty && movePromotion(_state.moves.last) != 0,
    );
    if (captured == 0 || colorOf(captured) == _state.playerColor) return;
    _surprise?.cancel();
    setState(() {
      _surprise = Timer(
        const Duration(milliseconds: 1400),
        () => setState(() => _surprise = null),
      );
    });
  }

  Future<void> _settings() async {
    await openSettings(context, widget.profile);
    // Vibi kann jetzt stumm sein.
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final color = _state.playerColor, score = _score;
    final last = _state.moves.lastOrNull;
    final fallen = score == null || score == 0.5
        ? null
        : _position.kings[score == 1 ? color ^ 1 : color];
    final result = _showResult && score != null
        ? resultOf(score, _state.ending!)
        : null;
    return Page(
      onHome: _leave,
      onSettings: _settings,
      bottom: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: Row(
          children: [
            Expanded(
              child: ChunkyButton.text(
                'ZUSCHAUEN BEENDEN',
                primary: true,
                onPressed: _leave,
              ),
            ),
          ],
        ),
      ),
      child: BoardArea(
        text: widget.profile.vibiMuted ? null : _state.message,
        vibiElo: _state.vibiElo,
        mood: gameMood(
          surprised: _surprise != null,
          score: score,
          playersTurn: _position.side == color,
        ),
        below: StatusBar(
          elo: _state.elo,
          eloChange: _state.ending == null ? null : _state.eloChange,
          lead: materialLead(_position, color),
          limited: _state.left != null,
          timeLeft: _timeLeft,
          otherTime: _state.vibiElo == null ? _otherTime : null,
          playersClock: _state.vibiElo != null || _state.ending != null
              ? null
              : _state.ticking,
          name: 'SPIELER',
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
          flipped: color == black,
          marked: last == null ? const {} : {moveFrom(last), moveTo(last)},
          fallen: fallen,
          showGains: true,
          onMoved: _moved,
          check: _position.inCheck && fallen == null
              ? _position.kings[_position.side]
              : null,
        ),
      ),
    );
  }
}
