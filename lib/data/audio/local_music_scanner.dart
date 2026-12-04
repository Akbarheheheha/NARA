import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/models.dart';

/// Scans all local music files on the device automatically (like BeeMusic):
/// - On Android: queries MediaStore.Audio.Media via native MethodChannel
///   (requests READ_MEDIA_AUDIO / READ_EXTERNAL_STORAGE permission automatically).
/// - On Windows Desktop: scans the user's Music & Downloads folders for audio files.
abstract final class LocalMusicScanner {
  static const MethodChannel _channel =
      MethodChannel('com.vibeplay.apk_musik/scanner');

  static const _audioExt = {'.mp3', '.wav', '.m4a', '.aac', '.ogg', '.flac'};

  static Future<List<Track>> scanDevice() async {
    if (kIsWeb) return const [];

    if (Platform.isAndroid) {
      return _scanAndroidMediaStore();
    } else if (Platform.isWindows) {
      return _scanWindowsFolders();
    }
    return const [];
  }

  static Future<List<Track>> _scanAndroidMediaStore() async {
    try {
      final rawList =
          await _channel.invokeMethod<List<dynamic>>('scanDeviceMusic');
      if (rawList == null) return const [];

      final tracks = <Track>[];
      for (final item in rawList) {
        if (item is Map) {
          final id = (item['id']?.toString()) ?? '';
          final title = (item['title']?.toString()) ?? 'Tanpa Judul';
          final artist =
              (item['artist']?.toString()) ?? 'Artis Tidak Diketahui';
          final album = (item['album']?.toString()) ?? 'Musik Lokal';
          final durationMs = (item['durationMs'] as num?)?.toInt() ?? 0;
          final filePath = item['filePath']?.toString();

          if (filePath != null && filePath.isNotEmpty) {
            tracks.add(
              Track(
                id: id,
                title: title,
                artist: artist,
                album: album,
                duration: Duration(milliseconds: durationMs),
                source: TrackSource.local,
                filePath: filePath,
              ),
            );
          }
        }
      }
      return tracks;
    } catch (_) {
      return const [];
    }
  }

  static Future<List<Track>> _scanWindowsFolders() async {
    try {
      final userProfile = Platform.environment['USERPROFILE'];
      if (userProfile == null) return const [];

      final dirs = [
        Directory('$userProfile\\Music'),
        Directory('$userProfile\\Downloads'),
      ];

      final found = <Track>[];
      var index = 0;

      for (final dir in dirs) {
        if (!await dir.exists()) continue;
        await for (final entity
            in dir.list(recursive: true, followLinks: false)) {
          if (entity is! File) continue;
          final path = entity.path;
          final dotIdx = path.lastIndexOf('.');
          if (dotIdx < 0) continue;
          final ext = path.substring(dotIdx).toLowerCase();
          if (!_audioExt.contains(ext)) continue;

          final fileName =
              path.split(Platform.pathSeparator).last.substring(0, dotIdx);
          var artist = 'Musik Lokal';
          var title = fileName;
          if (fileName.contains(' - ')) {
            final parts = fileName.split(' - ');
            artist = parts.first.trim();
            title = parts.sublist(1).join(' - ').trim();
          }

          found.add(
            Track(
              id: 'win-scan-$index-${fileName.hashCode}',
              title: title,
              artist: artist,
              album: 'Folder Musik',
              duration: const Duration(minutes: 3, seconds: 30),
              source: TrackSource.local,
              filePath: path,
            ),
          );
          index++;
        }
      }
      return found;
    } catch (_) {
      return const [];
    }
  }
}
