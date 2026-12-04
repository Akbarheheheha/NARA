import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../../demo_wav.dart';

/// Writes three procedural WAV files to the app's temporary directory once
/// (or builds base64 data URIs when running in Chrome/Web)
/// so all mock tracks in NARA have a real playable audio source.
abstract final class DemoAudioInitializer {
  static const _warmNotes = [
    {'freq': 261.63, 'beats': 1.0},
    {'freq': 329.63, 'beats': 1.0},
    {'freq': 392.00, 'beats': 1.0},
    {'freq': 493.88, 'beats': 1.0},
    {'freq': 523.25, 'beats': 1.5},
    {'freq': 493.88, 'beats': 0.5},
    {'freq': 392.00, 'beats': 2.0},
    {'freq': 220.00, 'beats': 1.0},
    {'freq': 261.63, 'beats': 1.0},
    {'freq': 329.63, 'beats': 1.0},
    {'freq': 392.00, 'beats': 1.0},
    {'freq': 440.00, 'beats': 2.0},
    {'freq': 329.63, 'beats': 2.0},
  ];

  static const _chillNotes = [
    {'freq': 293.66, 'beats': 1.0},
    {'freq': 349.23, 'beats': 1.0},
    {'freq': 440.00, 'beats': 1.5},
    {'freq': 523.25, 'beats': 0.5},
    {'freq': 440.00, 'beats': 1.0},
    {'freq': 349.23, 'beats': 1.0},
    {'freq': 293.66, 'beats': 2.0},
    {'freq': 261.63, 'beats': 1.0},
    {'freq': 329.63, 'beats': 1.0},
    {'freq': 392.00, 'beats': 2.0},
    {'freq': 293.66, 'beats': 2.0},
  ];

  static const _brightNotes = [
    {'freq': 329.63, 'beats': 0.75},
    {'freq': 392.00, 'beats': 0.75},
    {'freq': 493.88, 'beats': 0.5},
    {'freq': 587.33, 'beats': 1.0},
    {'freq': 493.88, 'beats': 1.0},
    {'freq': 392.00, 'beats': 1.0},
    {'freq': 329.63, 'beats': 1.0},
    {'freq': 293.66, 'beats': 2.0},
  ];

  static Map<String, String> buildWebDataUris() {
    final warmUri =
        'data:audio/wav;base64,${base64Encode(generateDemoWav(tempo: 96, style: 'warm', notes: _warmNotes))}';
    final chillUri =
        'data:audio/wav;base64,${base64Encode(generateDemoWav(tempo: 106, style: 'chill', notes: _chillNotes))}';
    final brightUri =
        'data:audio/wav;base64,${base64Encode(generateDemoWav(tempo: 114, style: 'bright', notes: _brightNotes))}';

    final uris = [warmUri, chillUri, brightUri];
    return {
      for (var i = 1; i <= 10; i++) 't-$i': uris[(i - 1) % uris.length],
    };
  }

  static Future<Map<String, String>> ensureDemoFiles() async {
    if (kIsWeb) {
      return buildWebDataUris();
    }
    try {
      final dir = await getTemporaryDirectory();
      final warmFile = File('${dir.path}/nara_demo_warm.wav');
      final chillFile = File('${dir.path}/nara_demo_chill.wav');
      final brightFile = File('${dir.path}/nara_demo_bright.wav');

      if (!await warmFile.exists()) {
        final bytes = generateDemoWav(
          tempo: 96,
          style: 'warm',
          notes: _warmNotes,
        );
        await warmFile.writeAsBytes(bytes, flush: true);
      }

      if (!await chillFile.exists()) {
        final bytes = generateDemoWav(
          tempo: 106,
          style: 'chill',
          notes: _chillNotes,
        );
        await chillFile.writeAsBytes(bytes, flush: true);
      }

      if (!await brightFile.exists()) {
        final bytes = generateDemoWav(
          tempo: 114,
          style: 'bright',
          notes: _brightNotes,
        );
        await brightFile.writeAsBytes(bytes, flush: true);
      }

      final paths = [warmFile.path, chillFile.path, brightFile.path];
      return {
        for (var i = 1; i <= 10; i++) 't-$i': paths[(i - 1) % paths.length],
      };
    } catch (_) {
      return const {};
    }
  }
}
