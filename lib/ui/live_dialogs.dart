import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../services/live/live.dart';
import '../services/live/network.dart';
import 'theme.dart';
import 'widgets.dart';

/// Fernseher oben links in der Partie: gelb und mit Zahl der Zuschauer,
/// solange sie übertragen wird.
class LiveButton extends StatelessWidget {
  final LiveHost host;
  final VoidCallback onPressed;
  const LiveButton({super.key, required this.host, required this.onPressed});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([host, host.network.online]),
    builder: (context, _) => Row(
      children: [
        IconButton(
          onPressed: onPressed,
          tooltip: 'Zuschauer',
          icon: Container(
            width: 38,
            height: 34,
            decoration: BoxDecoration(
              color: host.active ? Palette.yellow : Palette.line,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              host.network.online.value
                  ? Icons.tv_rounded
                  : Icons.tv_off_rounded,
              size: 22,
              color: host.active ? Palette.background : Colors.white70,
            ),
          ),
        ),
        if (host.active)
          Text(
            '${host.viewers}',
            semanticsLabel: '${host.viewers} Zuschauer',
            style: textStyle(17, weight: 900, color: Palette.yellow),
          ),
      ],
    ),
  );
}

/// Zeigt den Code der eigenen Partie und lässt andere zuschauen.
Future<void> openAudience(BuildContext context, LiveHost host) {
  // Eine laufende Übertragung lässt sich auch ohne Internet beenden.
  if (!host.network.online.value && !host.active) return tellOffline(context);
  return showDialog(
    context: context,
    barrierColor: barrier,
    builder: (context) => _AudienceDialog(host),
  );
}

Future<void> tellOffline(BuildContext context) =>
    tell(context, 'Kein Internet', 'Das geht nur mit Internet.');

class _AudienceDialog extends StatelessWidget {
  final LiveHost host;
  const _AudienceDialog(this.host);

  @override
  Widget build(BuildContext context) => Panel(
    title: 'Zuschauer',
    onClose: () => Navigator.of(context).pop(),
    child: ListenableBuilder(
      listenable: host,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Mit diesem Code können andere deiner Partie zuschauen:',
            style: textStyle(15, color: Colors.white70),
          ),
          const SizedBox(height: 16),
          Semantics(
            label: 'Code ${host.code.split('').join(' ')}',
            excludeSemantics: true,
            child: CodeBoxes(host.code),
          ),
          const SizedBox(height: 20),
          MergeSemantics(
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Neue Zuschauer erlauben',
                    style: textStyle(14, color: Colors.white70),
                  ),
                ),
                const SizedBox(width: 16),
                AppSwitch(
                  value: host.admitting,
                  color: Palette.yellow,
                  onChanged: (value) => host.admitting = value,
                ),
              ],
            ),
          ),
          if (host.error case final error?) ...[
            const SizedBox(height: 12),
            CodeProblem(error.text),
          ],
          const SizedBox(height: 20),
          ChunkyButton.text(
            host.starting
                ? 'VERBINDE …'
                : host.active
                ? 'ZUSCHAUEN BEENDEN'
                : 'ZUSCHAUEN ERLAUBEN',
            primary: true,
            onPressed: host.starting
                ? null
                : host.active
                ? host.stop
                : host.start,
          ),
        ],
      ),
    ),
  );
}

/// Rote Meldung unter einem Code.
class CodeProblem extends StatelessWidget {
  final String text;
  const CodeProblem(this.text, {super.key});

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: textStyle(15, weight: 800, color: Palette.red),
    ),
  );
}

/// Fragt nach dem Code und verbindet. Liefert null, wenn abgebrochen wurde.
Future<LiveWatch?> openCodeEntry(
  BuildContext context,
  LiveNetwork network,
) async {
  if (!network.online.value) {
    await tellOffline(context);
    return null;
  }
  return showDialog<LiveWatch>(
    context: context,
    barrierColor: barrier,
    builder: (_) => _CodeDialog(network),
  );
}

class _CodeDialog extends StatelessWidget {
  final LiveNetwork network;
  const _CodeDialog(this.network);

  @override
  Widget build(BuildContext context) => Panel(
    title: 'Partie zuschauen',
    onClose: () => Navigator.of(context).pop(),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Gib den Code der Partie ein:',
          style: textStyle(15, color: Colors.white70),
        ),
        const SizedBox(height: 16),
        CodeEntry<LiveWatch>(
          action: 'ZUSCHAUEN',
          connect: (code) => LiveWatch.join(network, code),
          onConnected: (watch) => Navigator.of(context).pop(watch),
          onLate: (watch) => watch.close(),
        ),
      ],
    ),
  );
}

/// Eingabe eines Codes, die sich nach der letzten Ziffer selbst verbindet.
class CodeEntry<T> extends StatefulWidget {
  /// Beschriftung des Knopfes.
  final String action;

  /// Wirft [LiveError].
  final Future<T> Function(String code) connect;
  final void Function(T connection) onConnected;

  /// Die Verbindung kam erst, als die Eingabe schon geschlossen war.
  final void Function(T connection) onLate;
  final String Function(LiveError error)? describe;
  const CodeEntry({
    super.key,
    required this.action,
    required this.connect,
    required this.onConnected,
    required this.onLate,
    this.describe,
  });

  @override
  State<CodeEntry<T>> createState() => _CodeEntryState<T>();
}

class _CodeEntryState<T> extends State<CodeEntry<T>> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  bool _connecting = false;
  LiveError? _error;

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _changed(String text) {
    setState(() => _error = null);
    if (text.length == codeLength) _join();
  }

  Future<void> _join() async {
    if (_connecting) return;
    setState(() => _connecting = true);
    try {
      final connection = await widget.connect(_text.text);
      if (!mounted) return widget.onLate(connection);
      widget.onConnected(connection);
    } on LiveError catch (error) {
      if (!mounted) return;
      setState(() {
        _connecting = false;
        _error = error;
        // Einen falschen Code gibt man neu ein, sonst reicht ein neuer Versuch.
        if (error == LiveError.invalidCode) _text.clear();
      });
      _focus.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Stack(
        children: [
          ListenableBuilder(
            listenable: Listenable.merge([_text, _focus]),
            builder: (context, _) => ExcludeSemantics(
              child: CodeBoxes(
                _text.text,
                active: _focus.hasFocus && !_connecting,
                wrong: _error == LiveError.invalidCode,
              ),
            ),
          ),
          // Das eigentliche Feld liegt unsichtbar über den Kästchen.
          Positioned.fill(
            child: TextField(
              controller: _text,
              focusNode: _focus,
              autofocus: true,
              readOnly: _connecting,
              expands: true,
              maxLines: null,
              showCursor: false,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(codeLength),
              ],
              style: textStyle(20, color: Colors.transparent),
              decoration: const InputDecoration(
                border: InputBorder.none,
                semanticCounterText: '',
                hintText: '',
              ),
              // Getippt wird immer am Ende.
              onTap: () => _text.selection = TextSelection.collapsed(
                offset: _text.text.length,
              ),
              onChanged: _changed,
            ),
          ),
        ],
      ),
      if (_error case final error?) ...[
        const SizedBox(height: 14),
        CodeProblem(widget.describe?.call(error) ?? error.text),
      ],
      const SizedBox(height: 20),
      ListenableBuilder(
        listenable: _text,
        builder: (context, _) => ChunkyButton.text(
          _connecting ? 'VERBINDE …' : widget.action,
          primary: true,
          onPressed: _connecting || _text.text.length < codeLength
              ? null
              : _join,
        ),
      ),
    ],
  );
}

/// Ein Code in großen, getrennten Kästchen.
class CodeBoxes extends StatelessWidget {
  final String code;

  /// Hebt das Kästchen der nächsten Ziffer hervor.
  final bool active;
  final bool wrong;
  const CodeBoxes(
    this.code, {
    super.key,
    this.active = false,
    this.wrong = false,
  });

  @override
  Widget build(BuildContext context) {
    final next = math.min(code.length, codeLength - 1);
    return Row(
      children: [
        for (var i = 0; i < codeLength; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: Container(
              height: 72,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: Palette.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  width: 2,
                  color: wrong
                      ? Palette.red
                      : active && i == next
                      ? Palette.yellow
                      : Palette.line,
                ),
              ),
              child: Text(
                i < code.length ? code[i] : '',
                style: textStyle(36, weight: 900),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
