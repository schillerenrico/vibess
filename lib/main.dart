import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'services/brain.dart';
import 'services/live/network.dart';
import 'services/live/peer_network.dart';
import 'services/profile.dart';
import 'services/sounds.dart';
import 'ui/start_screen.dart';
import 'ui/theme.dart';
import 'ui/widgets.dart' show AppVersion;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.light);
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'Nunito',
    ], await rootBundle.loadString('assets/fonts/OFL.txt'));
  });
  final profile = await Profile.load();
  final sounds = Sounds(isOn: () => profile.soundOn);
  // Ohne Tonausgabe startet die App trotzdem.
  unawaited(sounds.load().catchError((_) {}));
  runApp(
    VibessApp(
      profile: profile,
      sounds: sounds,
      network: PeerNetwork(),
      version: await loadAppVersion(),
    ),
  );
}

/// Version aus der mitgelieferten `pubspec.yaml`, ohne Baunummer.
Future<String> loadAppVersion() async {
  final pubspec = await rootBundle.loadString('pubspec.yaml');
  return RegExp(
        r'^version:\s*([^+\s]+)',
        multiLine: true,
      ).firstMatch(pubspec)?.group(1) ??
      '';
}

class VibessApp extends StatelessWidget {
  final Profile profile;
  final Brain brain;
  final Sounds sounds;
  final LiveNetwork network;
  final String version;
  VibessApp({
    super.key,
    required this.profile,
    this.brain = const Brain(),
    Sounds? sounds,
    required this.network,
    this.version = '',
  }) : sounds = sounds ?? Sounds(isOn: () => profile.soundOn);

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Vibess',
    debugShowCheckedModeBanner: false,
    theme: buildTheme(),
    builder: (context, child) => AppVersion(version: version, child: child!),
    home: StartScreen(
      profile: profile,
      brain: brain,
      sounds: sounds,
      network: network,
    ),
  );
}
