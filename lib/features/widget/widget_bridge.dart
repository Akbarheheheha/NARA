import 'dart:io';

import 'package:flutter/services.dart';

/// Aksi yang tersedia untuk widget NARA Quick Actions.
/// [id] harus sama dengan id di NaraWidgetProvider.kt.
enum NaraWidgetAction {
  recognize('recognize', 'Kenali Lagu'),
  shuffleFav('shuffle_fav', 'Shuffle Favorit'),
  resume('resume', 'Lanjutkan Mendengarkan'),
  library('library', 'Koleksi'),
  mix('mix', 'NARA Mix'),
  recent('recent', 'Baru Diputar');

  const NaraWidgetAction(this.id, this.label);
  final String id;
  final String label;

  static NaraWidgetAction? fromId(String? id) {
    for (final a in values) {
      if (a.id == id) return a;
    }
    return null;
  }
}

/// Satu widget yang terpasang di homescreen beserta aksinya (berurutan).
class InstalledWidget {
  const InstalledWidget({required this.id, required this.actions});

  final int id;
  final List<NaraWidgetAction> actions;
}

/// Jembatan ke sisi native. Semua method aman dipanggil di platform non-Android
/// (hasilnya kosong / tidak melakukan apa-apa).
class WidgetBridge {
  WidgetBridge._();

  static const MethodChannel _channel =
      MethodChannel('com.vibeplay.apk_musik/widget');

  static bool get _supported =>
      !Platform.environment.containsKey('FLUTTER_TEST') && Platform.isAndroid;

  /// Dipanggil native saat ada tap widget ketika app sudah hidup.
  static void listenForPending(void Function() onPending) {
    if (!_supported) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'pendingAvailable') onPending();
      return null;
    });
  }

  /// Mengambil aksi yang tertahan (cold start atau tap saat app hidup).
  static Future<NaraWidgetAction?> takePendingAction() async {
    if (!_supported) return null;
    try {
      final id = await _channel.invokeMethod<String>('takePendingAction');
      return NaraWidgetAction.fromId(id);
    } catch (_) {
      return null;
    }
  }

  static Future<void> setTheme({required bool dark}) async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod<void>('setTheme', {
        'theme': dark ? 'dark' : 'light',
      });
    } catch (_) {}
  }

  /// Mendorong state now playing ke widget homescreen. [progress] 0..1000.
  static Future<void> setNowPlaying({
    required bool active,
    required String title,
    required String artist,
    required String artworkUrl,
    required String lyric,
    required int progress,
    required bool playing,
  }) async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod<void>('setNowPlaying', {
        'active': active,
        'title': title,
        'artist': artist,
        'artworkUrl': artworkUrl,
        'lyric': lyric,
        'progress': progress,
        'playing': playing,
      });
    } catch (_) {}
  }

  static Future<void> setActions(
    int widgetId,
    List<NaraWidgetAction> actions,
  ) async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod<void>('setActions', {
        'id': widgetId,
        'actions': [for (final a in actions) a.id],
      });
    } catch (_) {}
  }

  static Future<List<InstalledWidget>> listWidgets() async {
    if (!_supported) return const [];
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>('listWidgets');
      if (raw == null) return const [];
      return [
        for (final item in raw)
          InstalledWidget(
            id: (item as Map)['id'] as int,
            actions: [
              for (final s in (item['actions'] as List<dynamic>))
                if (NaraWidgetAction.fromId(s as String) != null)
                  NaraWidgetAction.fromId(s)!,
            ],
          ),
      ];
    } catch (_) {
      return const [];
    }
  }
}
