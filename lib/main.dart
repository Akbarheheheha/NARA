import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'core/router/app_router.dart';
import 'core/state/app_state.dart';
import 'data/audio/audio_controller.dart';
import 'data/audio/demo_audio_initializer.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Edge-to-edge: konten digambar di belakang status bar & navigation bar.
  // Warna dan kecerahan ikon diatur per layar lewat AnnotatedRegion.
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SplashSession.resetForSplash();
  appRouter.go('/splash');

  final prefs = await SharedPreferences.getInstance();
  final demoPaths = await DemoAudioInitializer.ensureDemoFiles();

  late final AudioController handler;
  if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
    handler = await AudioService.init(
      builder: AudioController.new,
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'com.vibeplay.apk_musik.audio',
        androidNotificationChannelName: 'NARA',
        androidNotificationOngoing: false,
        androidStopForegroundOnPause: false,
      ),
    );
  } else {
    handler = AudioController();
  }

  runApp(
    ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        demoTrackPathsProvider.overrideWithValue(demoPaths),
        audioHandlerProvider.overrideWithValue(handler),
      ],
      child: const NaraApp(),
    ),
  );
}
