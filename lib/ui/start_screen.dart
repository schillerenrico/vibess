import 'dart:async';

import 'package:material_ui/material_ui.dart' hide Page;

import '../chess/position.dart';
import '../services/brain.dart';
import '../services/live/duel.dart';
import '../services/live/network.dart';
import '../services/profile.dart';
import '../services/sounds.dart';
import 'duel_dialog.dart';
import 'game_screen.dart';
import 'live_dialogs.dart';
import 'pieces.dart';
import 'theme.dart';
import 'watch_screen.dart';
import 'widgets.dart';

/// Erster Bildschirm: Weiß oder Schwarz, ein Tipp startet die Partie.
class StartScreen extends StatefulWidget {
  final Profile profile;
  final Brain brain;
  final Sounds sounds;
  final LiveNetwork network;
  const StartScreen({
    super.key,
    required this.profile,
    required this.brain,
    required this.sounds,
    required this.network,
  });

  @override
  State<StartScreen> createState() => _StartScreenState();
}

class _StartScreenState extends State<StartScreen> {
  Profile get profile => widget.profile;
  LiveNetwork get network => widget.network;

  /// Verbindung zu einem menschlichen Mitspieler.
  Duel? _duel;
  bool get _isGuest => _duel?.isHost == false;

  @override
  void initState() {
    super.initState();
    profile.addListener(_announce);
  }

  @override
  void dispose() {
    profile.removeListener(_announce);
    _duel?.dispose();
    super.dispose();
  }

  /// Sagt dem anderen Gerät, dass hier die Startseite zu sehen ist und welche
  /// Bedenkzeiten gelten.
  void _announce() {
    final duel = _duel;
    if (duel == null || duel.game?.over == false) return;
    duel.announce(
      ready: !_playing,
      minutes: duel.isHost ? profile.minutes : null,
    );
  }

  /// Eine Partie gegen den Mitspieler ist noch auf dem Bildschirm.
  bool _playing = false;

  Future<void> _connect() async {
    final duel = await openDuelDialog(context, network);
    if (duel == null) return;
    if (!mounted) return duel.dispose();
    setState(() => _duel = duel);
    duel.onStart = _playDuel;
    unawaited(duel.ended.then((reason) => _disconnected(duel, reason)));
    _announce();
  }

  void _disconnected(Duel duel, LiveError reason) {
    if (!mounted || _duel != duel) return;
    final navigator = Navigator.of(context);
    // Eine fertige Partie darf man sich noch in Ruhe ansehen.
    if (duel.game?.over ?? true) {
      if (!_playing) navigator.popUntil((route) => route.isFirst);
    } else {
      navigator.popUntil((route) => route.isFirst);
    }
    setState(() => _duel = null);
    duel.dispose();
    tell(navigator.context, 'Verbindung beendet', duelText(reason));
  }

  void _disconnect() {
    final duel = _duel;
    setState(() => _duel = null);
    duel?.dispose();
  }

  Future<void> _playDuel(DuelGame game) async {
    final navigator = Navigator.of(context)..popUntil((route) => route.isFirst);
    _playing = true;
    await navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => GameScreen(
          profile: profile,
          brain: widget.brain,
          sounds: widget.sounds,
          network: network,
          playerColor: game.playerColor,
          duel: game,
        ),
      ),
    );
    // Inzwischen kann schon die nächste Partie laufen.
    if (!mounted || _duel?.game != game && _duel != null) return;
    _playing = false;
    _announce();
  }

  /// Nennt vor dem Start, wie stark Vibi spielt.
  Future<void> _start(int color, String name) async {
    final duel = _duel;
    if (duel != null && !duel.partnerReady) {
      return tell(
        context,
        'Noch einen Moment',
        'Dein Mitspieler ist noch nicht zurück auf der Startseite.',
      );
    }
    final time = minutesText(profile.minutes[color]);
    final start = await ask(
      context,
      title: 'Du spielst $name',
      text: duel == null
          ? 'Vibi spielt mit einer Elo von ${profile.opponentElo}.\n'
                'Deine Bedenkzeit: $time'
          : 'Dein Mitspieler spielt ${color == white ? 'Schwarz' : 'Weiß'}.\n'
                'Bedenkzeit für jeden: $time',
      options: const ['STARTEN', 'ZURÜCK'],
    );
    if (start != 0 || !mounted || duel != _duel) return;
    if (duel != null) {
      return _playDuel(duel.start(color, profile.minutes[color]));
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => GameScreen(
          profile: profile,
          brain: widget.brain,
          sounds: widget.sounds,
          network: network,
          playerColor: color,
        ),
      ),
    );
  }

  Future<void> _watch() async {
    final watch = await openCodeEntry(context, network);
    if (watch == null) return;
    if (!mounted) return watch.close();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            WatchScreen(watch: watch, profile: profile, sounds: widget.sounds),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([profile, network.online, _duel]),
    builder: (context, _) => _page(),
  );

  Widget _page() => Page(
    // Der Gast richtet sich nach dem Host.
    onSettings: _isGuest ? null : () => openSettings(context, profile),
    bottom: Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: _duel == null ? _offers() : _connection(_duel!),
      ),
    ),
    child: Column(
      children: [
        Expanded(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Column(
                children: [
                  _host(),
                  const SizedBox(height: 44),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Row(
                      children: [
                        Expanded(child: _choice(white, 'Weiß')),
                        const SizedBox(width: 16),
                        Expanded(child: _choice(black, 'Schwarz')),
                      ],
                    ),
                  ),
                  const SizedBox(height: 36),
                  Container(
                    constraints: const BoxConstraints(maxWidth: 340),
                    margin: const EdgeInsets.symmetric(horizontal: 36),
                    child: IntrinsicHeight(
                      child: Row(
                        children: [
                          _figure('Dein Elo', profile.elo),
                          _divider,
                          _figure('Siege', profile.wins),
                          _divider,
                          _figure('Spiele', profile.games),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    ),
  );

  /// Womit man sich mit anderen Geräten verbindet.
  List<Widget> _offers() {
    final online = network.online.value;
    return [
      _offer(
        'Gegen Menschen spielen',
        online ? Icons.people_alt_rounded : Icons.wifi_off_rounded,
        _connect,
      ),
      const SizedBox(height: 12),
      _offer(
        'Partie zuschauen',
        online ? Icons.tv_rounded : Icons.tv_off_rounded,
        _watch,
      ),
    ];
  }

  Widget _offer(String label, IconData icon, VoidCallback onPressed) =>
      ChunkyButton(
        primary: true,
        label: label,
        onPressed: onPressed,
        child: ExcludeSemantics(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              children: [
                Icon(icon, color: Palette.background),
                const SizedBox(width: 10),
                Text(
                  label.toUpperCase(),
                  style: textStyle(16, weight: 900, color: Palette.background),
                ),
              ],
            ),
          ),
        ),
      );

  List<Widget> _connection(Duel duel) => [
    Semantics(
      liveRegion: true,
      // Zeigt nur den Stand an.
      child: ChunkyButton.text(
        !duel.isHost
            ? 'WARTE AUF HOST …'
            : duel.partnerReady
            ? 'MIT SPIELER VERBUNDEN'
            : 'WARTE AUF MITSPIELER …',
        onPressed: null,
      ),
    ),
    const SizedBox(height: 12),
    ChunkyButton.text(
      'VERBINDUNG TRENNEN',
      primary: true,
      fill: Palette.red,
      onPressed: _disconnect,
    ),
  ];

  Widget _host() => LayoutBuilder(
    builder: (context, box) => Padding(
      padding: EdgeInsets.only(left: 4 + box.maxWidth * 0.04),
      child: VibiSays(
        profile.vibiMuted
            ? 'Mmh-mmh mmmh Mh...'
            : _isGuest
            ? 'Dein Mitspieler stellt die Partie ein.'
            : _duel == null
            ? 'Möchtest du Weiß oder Schwarz spielen?'
            : _duel!.partnerReady
            ? 'Heute spielst du gegen einen echten Spieler. Wähle deine '
                  'Farbe, damit die Partie losgehen kann!'
            : 'Einen Moment noch, dein Mitspieler ist gleich so weit.',
        elo: profile.opponentElo,
        note: profile.vibiMuted ? 'Vibi ist stumm geschaltet' : null,
        muted: profile.vibiMuted,
        wide: true,
      ),
    ),
  );

  Widget _choice(int color, String name) => ChunkyButton(
    height: 216,
    onPressed: _isGuest ? null : () => _start(color, name),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Flexible(
          child: FittedBox(child: PieceView(king + color * 8, size: 112)),
        ),
        const SizedBox(height: 8),
        Text(name, style: textStyle(20, weight: 800)),
        Text(
          minutesText((_duel?.hostMinutes ?? profile.minutes)[color]),
          style: textStyle(14, color: Palette.muted),
        ),
      ],
    ),
  );

  static const _divider = VerticalDivider(
    width: 2,
    thickness: 2,
    indent: 5,
    endIndent: 5,
    color: Palette.line,
  );

  Widget _figure(String label, int value) => Expanded(
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Column(
        children: [
          Text(label, style: textStyle(14, color: Palette.muted)),
          Text('$value', style: textStyle(24, weight: 800)),
        ],
      ),
    ),
  );
}
