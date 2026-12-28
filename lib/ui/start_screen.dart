import 'package:material_ui/material_ui.dart' hide Page;

import '../chess/position.dart';
import '../services/brain.dart';
import '../services/live/network.dart';
import '../services/profile.dart';
import '../services/sounds.dart';
import 'game_screen.dart';
import 'live_dialogs.dart';
import 'pieces.dart';
import 'theme.dart';
import 'watch_screen.dart';
import 'widgets.dart';

/// Erster Bildschirm: Weiß oder Schwarz, ein Tipp startet die Partie.
class StartScreen extends StatelessWidget {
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

  /// Nennt vor dem Start, wie stark Vibi spielt.
  Future<void> _start(BuildContext context, int color, String name) async {
    final start = await ask(
      context,
      title: 'Du spielst $name',
      text:
          'Vibi spielt mit einer Elo von ${profile.opponentElo}.\n'
          'Deine Bedenkzeit: ${minutesText(profile.minutes[color])}',
      options: const ['STARTEN', 'ZURÜCK'],
    );
    if (start != 0 || !context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => GameScreen(
          profile: profile,
          brain: brain,
          sounds: sounds,
          network: network,
          playerColor: color,
        ),
      ),
    );
  }

  Future<void> _watch(BuildContext context) async {
    final watch = await openCodeEntry(context, network);
    if (watch == null) return;
    if (!context.mounted) return watch.close();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            WatchScreen(watch: watch, profile: profile, sounds: sounds),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Page(
    onSettings: () => openSettings(context, profile),
    bottom: Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
      child: ValueListenableBuilder(
        valueListenable: network.online,
        builder: (context, online, _) => ChunkyButton(
          primary: true,
          label: 'Partie zuschauen',
          onPressed: () => _watch(context),
          child: ExcludeSemantics(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                children: [
                  Icon(
                    online ? Icons.tv_rounded : Icons.tv_off_rounded,
                    color: Palette.background,
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'PARTIE ZUSCHAUEN',
                    style: textStyle(
                      16,
                      weight: 900,
                      color: Palette.background,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
    child: ListenableBuilder(
      listenable: profile,
      builder: (context, _) => Column(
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
                          Expanded(child: _choice(context, white, 'Weiß')),
                          const SizedBox(width: 16),
                          Expanded(child: _choice(context, black, 'Schwarz')),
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
    ),
  );

  Widget _host() => LayoutBuilder(
    builder: (context, box) => Padding(
      padding: EdgeInsets.only(left: 4 + box.maxWidth * 0.04),
      child: VibiSays(
        profile.vibiMuted
            ? 'Mmh-mmh mmmh Mh...'
            : 'Möchtest du Weiß oder Schwarz spielen?',
        elo: profile.opponentElo,
        note: profile.vibiMuted ? 'Vibi ist stumm geschaltet' : null,
        muted: profile.vibiMuted,
        wide: true,
      ),
    ),
  );

  Widget _choice(BuildContext context, int color, String name) => ChunkyButton(
    height: 216,
    onPressed: () => _start(context, color, name),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Flexible(
          child: FittedBox(child: PieceView(king + color * 8, size: 112)),
        ),
        const SizedBox(height: 8),
        Text(name, style: textStyle(20, weight: 800)),
        Text(
          minutesText(profile.minutes[color]),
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
