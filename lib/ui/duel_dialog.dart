import 'package:material_ui/material_ui.dart';

import '../services/live/duel.dart';
import '../services/live/network.dart';
import 'live_dialogs.dart';
import 'theme.dart';
import 'widgets.dart';

/// Verbindet mit einem Mitspieler: den eigenen Code zeigen oder einen
/// eingeben. Liefert null, wenn abgebrochen wurde.
Future<Duel?> openDuelDialog(BuildContext context, LiveNetwork network) async {
  if (!network.online.value) {
    await tellOffline(context);
    return null;
  }
  return showDialog<Duel>(
    context: context,
    barrierColor: barrier,
    builder: (_) => _DuelDialog(network),
  );
}

class _DuelDialog extends StatefulWidget {
  final LiveNetwork network;
  const _DuelDialog(this.network);

  @override
  State<_DuelDialog> createState() => _DuelDialogState();
}

class _DuelDialogState extends State<_DuelDialog> {
  late final _lobby = DuelLobby(widget.network, _connected)..start();
  bool _entering = false;

  void _connected(Duel duel) =>
      mounted ? Navigator.of(context).pop(duel) : duel.leave();

  /// Wer einen Code eingibt, ist unter dem eigenen nicht mehr zu erreichen.
  void _switch(bool entering) {
    if (entering == _entering) return;
    setState(() => _entering = entering);
    entering ? _lobby.stop() : _lobby.start();
  }

  @override
  void initState() {
    super.initState();
    _lobby;
  }

  @override
  void dispose() {
    _lobby.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Panel(
    title: 'Gegen Menschen',
    onClose: () => Navigator.of(context).pop(),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          _entering
              ? 'Gib den Code deines Mitspielers ein:'
              : 'Gib diesen Code deinem Mitspieler:',
          style: textStyle(15, color: Colors.white70),
        ),
        const SizedBox(height: 16),
        if (_entering)
          CodeEntry<Duel>(
            action: 'VERBINDEN',
            connect: (code) => Duel.join(widget.network, code),
            onConnected: _connected,
            onLate: (duel) => duel.leave(),
            describe: duelText,
          )
        else
          ListenableBuilder(listenable: _lobby, builder: (_, _) => _own()),
        const SizedBox(height: 20),
        _Choice(
          options: const ['Mein Code', 'Code eingeben'],
          selected: _entering ? 1 : 0,
          onSelected: (index) => _switch(index == 1),
        ),
      ],
    ),
  );

  Widget _own() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Semantics(
        label: 'Code ${_lobby.code.split('').join(' ')}',
        excludeSemantics: true,
        child: Opacity(
          // Erst wenn er gilt, lohnt sich das Weitersagen.
          opacity: _lobby.open ? 1 : 0.4,
          child: CodeBoxes(_lobby.code),
        ),
      ),
      const SizedBox(height: 20),
      if (_lobby.error case final error?) ...[
        CodeProblem(duelText(error)),
        const SizedBox(height: 16),
        ChunkyButton.text(
          'NOCH EINMAL',
          primary: true,
          onPressed: _lobby.start,
        ),
      ] else
        SizedBox(
          height: 54,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 3,
                  color: Palette.yellow,
                ),
              ),
              const SizedBox(width: 12),
              Flexible(
                child: Text(
                  _lobby.open ? 'Warte auf Mitspieler …' : 'Verbinde …',
                  style: textStyle(16, weight: 800),
                ),
              ),
            ],
          ),
        ),
    ],
  );
}

/// Umschalter zwischen zwei Möglichkeiten.
class _Choice extends StatelessWidget {
  final List<String> options;
  final int selected;
  final ValueChanged<int> onSelected;
  const _Choice({
    required this.options,
    required this.selected,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) => Container(
    height: 46,
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(
      color: Palette.surface,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(
      children: [
        for (final (index, option) in options.indexed)
          Expanded(
            child: Semantics(
              button: true,
              selected: index == selected,
              child: Material(
                color: index == selected ? Palette.yellow : Colors.transparent,
                borderRadius: BorderRadius.circular(10),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => onSelected(index),
                  child: Center(
                    child: Text(
                      option,
                      style: textStyle(
                        14,
                        weight: 800,
                        color: index == selected
                            ? Palette.background
                            : Colors.white70,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}
