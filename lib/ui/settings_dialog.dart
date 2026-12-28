import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../chess/opponent.dart';
import '../chess/position.dart';
import '../services/profile.dart';
import 'theme.dart';
import 'widgets.dart';

class SettingsDialog extends StatelessWidget {
  final Profile profile;
  const SettingsDialog({super.key, required this.profile});

  @override
  Widget build(BuildContext context) => Panel(
    title: 'Einstellungen',
    maxWidth: 480,
    onClose: () => Navigator.of(context).pop(),
    child: ListenableBuilder(
      listenable: profile,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _heading('Gegner'),
          _row(
            'Automatische Stärke',
            hint: 'Vibi spielt so stark wie du.',
            _switch(profile.autoElo, profile.setAutoElo),
          ),
          _row(
            'Vibis Elo',
            hint: profile.autoElo ? null : '$minElo bis $maxElo',
            _EloField(
              // Beim Umschalten beginnt das Feld mit dem dann gültigen Wert.
              key: ValueKey(profile.autoElo),
              value: profile.opponentElo,
              onChanged: profile.autoElo ? null : profile.setChosenElo,
            ),
          ),
          const SizedBox(height: 28),
          _heading('Deine Bedenkzeit'),
          _row('Mit Weiß', _time(white)),
          _row('Mit Schwarz', _time(black)),
          const SizedBox(height: 4),
          Text(
            'Vibi spielt ohne Uhr. Änderungen gelten ab der nächsten Partie.',
            style: textStyle(12, color: Palette.muted),
          ),
          const SizedBox(height: 28),
          _heading('Ton und Kommentare'),
          _row('Ton', _switch(profile.soundOn, profile.setSoundOn)),
          _row(
            'Vibi stumm schalten',
            hint: 'Ohne Vibi und Kommentare in Partie und Analyse.',
            _switch(profile.vibiMuted, profile.setVibiMuted),
          ),
        ],
      ),
    ),
  );

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(text, style: textStyle(16, weight: 800)),
  );

  /// Text ganz links, Bedienelement ganz rechts.
  Widget _row(String label, Widget control, {String? hint}) => MergeSemantics(
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 52),
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: textStyle(14, color: Colors.white70)),
                if (hint != null)
                  Text(hint, style: textStyle(12, color: Palette.muted)),
              ],
            ),
          ),
          const SizedBox(width: 16),
          control,
        ],
      ),
    ),
  );

  Widget _switch(bool value, ValueChanged<bool> onChanged) => SizedBox(
    height: 32,
    child: FittedBox(
      child: Switch(
        value: value,
        onChanged: onChanged,
        padding: EdgeInsets.zero,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        thumbColor: const WidgetStatePropertyAll(Colors.white),
        // Ein Icon hält den Punkt auch ausgeschaltet groß.
        thumbIcon: const WidgetStatePropertyAll(Icon(null)),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
        activeTrackColor: Palette.green,
        inactiveTrackColor: const Color(0xFF4B535D),
      ),
    ),
  );

  Widget _time(int color) {
    final current = profile.minutes[color];
    return PopupMenuButton<int>(
      tooltip: '',
      color: Palette.surface,
      position: PopupMenuPosition.under,
      constraints: const BoxConstraints(
        minWidth: _fieldWidth,
        maxWidth: 200,
        maxHeight: 340,
      ),
      initialValue: current,
      onSelected: (value) => profile.setMinutes(color, value),
      itemBuilder: (_) => [
        for (final minutes in Profile.minuteChoices)
          PopupMenuItem(
            value: minutes,
            height: 40,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    minutesText(minutes),
                    style: textStyle(
                      14,
                      color: minutes == current ? Palette.green : Palette.text,
                    ),
                  ),
                ),
                if (minutes == current)
                  const Icon(Icons.check, size: 18, color: Palette.green),
              ],
            ),
          ),
      ],
      child: Container(
        width: _fieldWidth,
        height: 40,
        padding: const EdgeInsets.only(left: 14, right: 8),
        decoration: BoxDecoration(
          color: Palette.surface,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          children: [
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(minutesText(current), style: textStyle(14)),
              ),
            ),
            const Icon(Icons.expand_more, size: 20, color: Colors.white70),
          ],
        ),
      ),
    );
  }
}

const _fieldWidth = 150.0;

/// Freie Eingabe der Elo; ohne [onChanged] nur Anzeige.
class _EloField extends StatefulWidget {
  final int value;
  final ValueChanged<int>? onChanged;
  const _EloField({super.key, required this.value, required this.onChanged});

  @override
  State<_EloField> createState() => _EloFieldState();
}

class _EloFieldState extends State<_EloField> {
  late final _text = TextEditingController(text: '${widget.value}');
  late final _focus = FocusNode()..addListener(_showValue);

  /// Beim Verlassen steht wieder da, was tatsächlich gilt.
  void _showValue() {
    if (!_focus.hasFocus) _text.text = '${widget.value}';
  }

  @override
  void dispose() {
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onChanged != null;
    const shape = BorderRadius.all(Radius.circular(6));
    return SizedBox(
      width: _fieldWidth,
      height: 40,
      child: TextField(
        controller: _text,
        focusNode: _focus,
        enabled: enabled,
        keyboardType: TextInputType.number,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(4),
        ],
        cursorColor: Palette.green,
        style: textStyle(14, color: enabled ? Palette.text : Palette.muted),
        textAlignVertical: TextAlignVertical.center,
        decoration: const InputDecoration(
          filled: true,
          fillColor: Palette.surface,
          isDense: true,
          contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          border: OutlineInputBorder(
            gapPadding: 0,
            borderRadius: shape,
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            gapPadding: 0,
            borderRadius: shape,
            borderSide: BorderSide(color: Palette.green),
          ),
        ),
        onTapOutside: (_) => _focus.unfocus(),
        onChanged: (text) {
          final value = int.tryParse(text);
          if (value != null) widget.onChanged!(value.clamp(minElo, maxElo));
        },
      ),
    );
  }
}
