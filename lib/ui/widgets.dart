import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../services/profile.dart';
import 'settings_dialog.dart';
import 'theme.dart';
import 'vibi.dart';

/// Versionsnummer für alle Bildschirme.
class AppVersion extends InheritedWidget {
  final String version;
  const AppVersion({super.key, required this.version, required super.child});

  static String of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppVersion>()?.version ?? '';

  @override
  bool updateShouldNotify(AppVersion old) => old.version != version;
}

/// Grundgerüst aller Bildschirme: oben Logo, Name und Version über die ganze
/// Breite, unten bis zum Rand [bottom]. Der Inhalt bleibt eine schmale Spalte.
class Page extends StatelessWidget {
  /// Zurück zum Startbildschirm, per Tipp auf das Logo.
  final VoidCallback? onHome;
  final VoidCallback? onClose;
  final VoidCallback? onSettings;

  /// Steht oben links, wenn dort kein Schließen gebraucht wird.
  final Widget? left;
  final Widget child;
  final Widget? bottom;
  const Page({
    super.key,
    this.onHome,
    this.onClose,
    this.onSettings,
    this.left,
    required this.child,
    this.bottom,
  });

  static Widget _column(Widget child) => Center(
    heightFactor: 1,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: child,
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      bottom: false,
      child: Column(
        children: [
          SizedBox(
            height: 56,
            width: double.infinity,
            child: Stack(
              alignment: Alignment.center,
              children: [
                _home(context),
                Positioned(
                  left: 6,
                  child:
                      left ??
                      _button(Icons.close_rounded, 'Schließen', onClose),
                ),
                Positioned(
                  right: 6,
                  child: _button(
                    Icons.settings_outlined,
                    'Einstellungen',
                    onSettings,
                  ),
                ),
              ],
            ),
          ),
          Expanded(child: _column(child)),
          SafeArea(top: false, child: _column(bottom ?? const SizedBox())),
        ],
      ),
    ),
  );

  Widget _button(IconData icon, String label, VoidCallback? onPressed) =>
      onPressed == null
      ? const SizedBox()
      : IconButton(
          onPressed: onPressed,
          tooltip: label,
          icon: Icon(icon, size: 26, color: Colors.white70),
        );

  Widget _home(BuildContext context) {
    final style = textStyle(23, weight: 900);
    final title = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Logo(size: 36),
        const SizedBox(width: 10),
        Stack(
          clipBehavior: Clip.none,
          children: [
            Text('Vibess', style: style),
            // Ragt rechts heraus, damit Logo und Name mittig bleiben. Der
            // unsichtbare Name davor sorgt für dieselbe Grundlinie. Einen Punkt
            // tiefer, denn die fetten Rundungen des Namens ragen darunter.
            Positioned(
              left: 0,
              top: 1,
              child: Text.rich(
                TextSpan(
                  text: 'Vibess',
                  style: style.copyWith(color: Colors.transparent),
                  children: [
                    const WidgetSpan(child: SizedBox(width: 7)),
                    TextSpan(
                      text: 'v${AppVersion.of(context)}',
                      style: textStyle(12, weight: 500, color: Colors.white60),
                    ),
                  ],
                ),
                softWrap: false,
                semanticsLabel: 'v${AppVersion.of(context)}',
              ),
            ),
          ],
        ),
      ],
    );
    if (onHome == null) return title;
    return Tooltip(
      message: 'Zur Startseite',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onHome,
          child: title,
        ),
      ),
    );
  }
}

/// Fenster mit Auswahlknöpfen, der erste ist hervorgehoben. Liefert die Nummer
/// des gewählten oder null, wenn es ohne Wahl geschlossen wurde.
Future<int?> ask(
  BuildContext context, {
  required String title,
  required String text,
  required List<String> options,
}) => showDialog<int>(
  context: context,
  barrierColor: barrier,
  builder: (context) => Panel(
    title: title,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(text, style: textStyle(15, color: Colors.white70)),
        const SizedBox(height: 12),
        for (final (index, option) in options.indexed) ...[
          const SizedBox(height: 12),
          ChunkyButton.text(
            option,
            primary: index == 0,
            fill: Palette.green,
            onPressed: () => Navigator.of(context).pop(index),
          ),
        ],
      ],
    ),
  ),
);

/// Fenster mit einer Nachricht.
Future<void> tell(BuildContext context, String title, String text) =>
    ask(context, title: title, text: text, options: const ['OK']);

/// Dunkelt den Bildschirm hinter Fenstern deutlich ab.
const barrier = Color(0xD0000000);

Future<void> openSettings(BuildContext context, Profile profile) => showDialog(
  context: context,
  barrierColor: barrier,
  builder: (_) => SettingsDialog(profile: profile),
);

class Logo extends StatelessWidget {
  final double size;
  const Logo({super.key, required this.size});

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/logo.png',
    width: size,
    height: size,
    cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).ceil(),
    filterQuality: FilterQuality.medium,
    excludeFromSemantics: true,
  );
}

/// Fenster über dem Bildschirm; zu hoher Inhalt lässt sich scrollen.
class Panel extends StatelessWidget {
  final String title;
  final Widget child;
  final double maxWidth;
  final VoidCallback? onClose;
  const Panel({
    super.key,
    required this.title,
    required this.child,
    this.maxWidth = 360,
    this.onClose,
  });

  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: Palette.panel,
    insetPadding: const EdgeInsets.all(16),
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 18, 13, 10),
            child: Row(
              children: [
                Expanded(child: Text(title, style: textStyle(25, weight: 900))),
                if (onClose != null)
                  IconButton(
                    onPressed: onClose,
                    tooltip: 'Schließen',
                    icon: const Icon(Icons.close, color: Colors.white70),
                  ),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
              child: child,
            ),
          ),
        ],
      ),
    ),
  );
}

/// Vibi mit Sprechblase; steht direkt auf dem, was darunter folgt. Angetippt
/// ekelt es sich kurz.
class VibiSays extends StatefulWidget {
  final String text;

  /// Vibis Spielstärke, steht neben dem Namen; null, wenn es nicht mitspielt.
  final int? elo;

  /// Anmerkung in der Zeile darunter.
  final String? note;
  final VibiMood mood;
  final double size;

  /// Steckt im Sack; angetippt nuschelt es etwas anderes als [text].
  final bool muted;

  /// Die Sprechblase reicht immer bis zum rechten Rand und wächst mit dem
  /// Text nach oben.
  final bool wide;
  const VibiSays(
    this.text, {
    super.key,
    required this.elo,
    this.mood = VibiMood.idle,
    this.size = 108,
    this.muted = false,
    this.note,
    this.wide = false,
  });

  /// Platz für drei Zeilen über Vibis Kopf, damit das Brett nicht springt.
  static double heightFor(double size) => 90 + size * _raise;

  /// Unterkante der Blase im Verhältnis zu Vibis Größe, dicht unter dem
  /// Scheitel.
  static const _raise = 0.45;

  @override
  State<VibiSays> createState() => _VibiSaysState();
}

class _VibiSaysState extends State<VibiSays> {
  static const _mumbles = [
    'Mh mmmmh.. mhhh!',
    'Mmmh! Mh-mh mmmh!!',
    'Hmpf... mmh mhmm.',
    'Mhhh?! Mmmh mh...',
    'Mmmmmmmh!',
    'Mh. Mh. Mmmh-mhh.',
    'Mhm-mhm... hmmmpf!',
    'Mmh mmmh mh mmmmh?',
  ];

  Timer? _disgust;

  /// Zuletzt Genuscheltes; bleibt stehen, solange Vibi stumm ist.
  String? _mumble;

  String get _text => widget.muted
      ? _mumble ?? widget.text
      : (_disgust == null ? widget.text : 'Eww... Brother ewww...');

  @override
  void didUpdateWidget(VibiSays oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.muted) _mumble = null;
  }

  void _poke() {
    _disgust?.cancel();
    setState(() {
      if (widget.muted) {
        // Nie zweimal hintereinander dasselbe.
        _mumble =
            ([..._mumbles]
                  ..remove(_mumble)
                  ..shuffle())
                .first;
      }
      _disgust = Timer(
        const Duration(milliseconds: 2200),
        () => setState(() => _disgust = null),
      );
    });
  }

  @override
  void dispose() {
    _disgust?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Container(
    height: widget.wide ? null : VibiSays.heightFor(widget.size),
    constraints: widget.wide
        ? BoxConstraints(minHeight: VibiSays.heightFor(widget.size))
        : null,
    padding: const EdgeInsets.symmetric(horizontal: 14),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Semantics(
          button: true,
          label: 'Vibi',
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _poke,
              child: VibiView(
                mood: _disgust == null ? widget.mood : VibiMood.disgusted,
                size: widget.size,
                sacked: widget.muted,
              ),
            ),
          ),
        ),
        Expanded(
          child: Padding(
            padding: EdgeInsets.only(bottom: widget.size * VibiSays._raise),
            child: Align(
              alignment: Alignment.bottomLeft,
              child: CustomPaint(
                painter: const _BubblePainter(),
                child: Container(
                  width: widget.wide ? double.infinity : null,
                  padding: const EdgeInsets.fromLTRB(26, 6, 14, 8),
                  child: Semantics(
                    liveRegion: true,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.elo == null
                              ? 'Vibi:'
                              : 'Vibi (${widget.elo}):',
                          style: textStyle(11, color: Palette.muted),
                        ),
                        Flexible(
                          child: Text(
                            _text,
                            maxLines: widget.wide ? null : 3,
                            overflow: widget.wide
                                ? null
                                : TextOverflow.ellipsis,
                            style: textStyle(15),
                          ),
                        ),
                        if (widget.note case final note?)
                          Text(
                            note,
                            style: textStyle(
                              13,
                              color: Palette.muted,
                            ).copyWith(fontStyle: FontStyle.italic),
                          ),
                      ],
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

class _BubblePainter extends CustomPainter {
  const _BubblePainter();

  @override
  void paint(Canvas canvas, Size size) {
    const left = 12.0, radius = Radius.circular(14);
    // Der Zipfel sitzt unten und zeigt schräg zu Vibi.
    final tip = size.height - 14;
    final path = Path()
      ..moveTo(left, tip - 14)
      ..lineTo(left, 14)
      ..arcToPoint(const Offset(left + 14, 0), radius: radius)
      ..lineTo(size.width - 14, 0)
      ..arcToPoint(Offset(size.width, 14), radius: radius)
      ..lineTo(size.width, size.height - 14)
      ..arcToPoint(Offset(size.width - 14, size.height), radius: radius)
      ..lineTo(left + 14, size.height)
      ..arcToPoint(Offset(left, size.height - 14), radius: radius)
      ..lineTo(left, tip)
      ..lineTo(-3, tip + 13)
      ..close();
    canvas.drawPath(
      path,
      Paint()
        ..color = Palette.line
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_BubblePainter old) => false;
}

/// Schalter in den Farben der App.
class AppSwitch extends StatelessWidget {
  final bool value;
  final ValueChanged<bool> onChanged;

  /// Farbe, wenn er eingeschaltet ist.
  final Color color;
  const AppSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.color = Palette.green,
  });

  @override
  Widget build(BuildContext context) => SizedBox(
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
        activeTrackColor: color,
        inactiveTrackColor: const Color(0xFF4B535D),
      ),
    ),
  );
}

/// Knopf mit dicker Unterkante, der beim Drücken einsinkt.
class ChunkyButton extends StatefulWidget {
  final Widget child;
  final VoidCallback? onPressed;
  final bool primary;

  /// Füllfarbe eines hervorgehobenen Knopfes.
  final Color fill;
  final double height;
  final String? label;

  const ChunkyButton({
    super.key,
    required this.child,
    required this.onPressed,
    this.primary = false,
    this.fill = Palette.yellow,
    this.height = 54,
    this.label,
  });

  ChunkyButton.text(
    String text, {
    super.key,
    required this.onPressed,
    this.primary = false,
    this.fill = Palette.yellow,
    this.height = 54,
  }) : label = null,
       child = Builder(
         builder: (context) => FittedBox(
           fit: BoxFit.scaleDown,
           child: Text(
             text,
             style: textStyle(
               16,
               weight: 900,
               color: primary ? Palette.background : Palette.text,
             ),
           ),
         ),
       );

  @override
  State<ChunkyButton> createState() => _ChunkyButtonState();
}

class _ChunkyButtonState extends State<ChunkyButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    final sink = _pressed && enabled ? 3.0 : 0.0;
    final edge = widget.primary
        ? Color.lerp(widget.fill, Colors.black, 0.2)!
        : Palette.line;
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.label,
      child: Opacity(
        opacity: enabled ? 1 : 0.4,
        child: SizedBox(
          height: widget.height,
          child: Padding(
            padding: EdgeInsets.only(top: sink),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: edge,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Padding(
                padding: EdgeInsets.only(bottom: 4 - sink),
                child: Material(
                  color: widget.primary ? widget.fill : Palette.panel,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: widget.primary
                        ? BorderSide.none
                        : const BorderSide(color: Palette.line, width: 2),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: widget.onPressed,
                    onHighlightChanged: (on) => setState(() => _pressed = on),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Center(child: widget.child),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Abgerundeter Rahmen um das Brett, unten breiter.
class BoardFrame extends StatelessWidget {
  final Widget child;
  const BoardFrame({super.key, required this.child});

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Palette.lightSquare,
      borderRadius: BorderRadius.circular(13),
    ),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(3, 3, 3, 11),
      child: child,
    ),
  );
}

/// Das gerahmte Brett, so groß es passt, mit Vibi auf der Oberkante und
/// [below] in Brettbreite darunter.
class BoardArea extends StatelessWidget {
  /// Was Vibi sagt; null, wenn es stumm und damit nicht zu sehen ist.
  final String? text;
  final VibiMood mood;
  final int? vibiElo;
  final Widget board;

  /// Liegt über dem Brett.
  final Widget? overlay;
  final Widget? below;
  static const belowHeight = 54.0;
  const BoardArea({
    super.key,
    required this.text,
    required this.mood,
    required this.vibiElo,
    required this.board,
    this.overlay,
    this.below,
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final vibi = ((box.maxWidth - 16) * 0.27).clamp(76.0, 116.0);
      final around =
          (text == null ? 0 : VibiSays.heightFor(vibi)) +
          14 +
          (below == null ? 0 : belowHeight);
      // Der Rahmen ist seitlich 6 breiter als das Brett.
      final width =
          math.max(
            0.0,
            math.min(box.maxWidth - 16 - 6, box.maxHeight - around),
          ) +
          6;
      return Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (text case final text?)
            Padding(
              padding: EdgeInsets.only(left: (box.maxWidth - width) / 2 - 8),
              child: VibiSays(text, elo: vibiElo, mood: mood, size: vibi),
            ),
          SizedBox(
            width: width,
            child: BoardFrame(
              child: Stack(
                children: [
                  board,
                  if (overlay case final overlay?)
                    Positioned.fill(child: overlay),
                ],
              ),
            ),
          ),
          if (below != null)
            Container(
              width: width,
              height: belowHeight,
              padding: const EdgeInsets.only(top: 12),
              child: below,
            ),
        ],
      );
    },
  );
}

String minutesText(int minutes) =>
    minutes == 0 ? 'Kein Zeitlimit' : '$minutes Min.';
