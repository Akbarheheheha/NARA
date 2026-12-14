import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../api/nara_api_client.dart';
import '../models/models.dart';

/// Handles downloading streaming tracks to local app storage so they can be
/// played offline via `AudioSource.file`.
abstract final class DownloadManager {
  static final Map<String, HttpClient> _activeClients = {};
  static final Set<String> _cancelledIds = {};

  static void cancelDownload(String trackId) {
    _cancelledIds.add(trackId);
    final client = _activeClients.remove(trackId);
    try {
      client?.close(force: true);
    } catch (_) {}
  }

  static Future<Directory> downloadsDirectory() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}${Platform.pathSeparator}nara_downloads');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  static String _safeFileName(String id) =>
      id.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');

  /// Downloads [track] to app storage and returns the updated [Track] with
  /// `isDownloaded: true` and `filePath` set, or `null` if download failed.
  static Future<Track?> downloadTrack(
    Track track, {
    void Function(double progress)? onProgress,
  }) async {
    if (track.source == TrackSource.local &&
        track.filePath != null &&
        track.filePath!.isNotEmpty) {
      return track.copyWith(isDownloaded: true);
    }

    _cancelledIds.remove(track.id);
    final url = await NaraApiClient.resolvePlayableAudioUrl(
      track.id,
      title: track.title,
      artist: track.artist,
    );
    if (url == null || url.isEmpty || _cancelledIds.contains(track.id)) {
      _cancelledIds.remove(track.id);
      return null;
    }

    final dir = await downloadsDirectory();
    if (_cancelledIds.contains(track.id)) {
      _cancelledIds.remove(track.id);
      return null;
    }
    final targetPath =
        '${dir.path}${Platform.pathSeparator}${_safeFileName(track.id)}.audio';
    final tempFile = File('$targetPath.part');
    final targetFile = File(targetPath);

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    _activeClients[track.id] = client;
    IOSink? sink;
    try {
      final req = await client.getUrl(Uri.parse(url));
      final res = await req.close();
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return null;
      }

      final total = res.contentLength;
      var received = 0;
      sink = tempFile.openWrite();
      await for (final chunk in res) {
        if (_cancelledIds.contains(track.id)) {
          throw const HttpException('Download cancelled');
        }
        sink.add(chunk);
        received += chunk.length;
        if (total > 0 && onProgress != null) {
          onProgress((received / total).clamp(0.0, 1.0));
        }
      }
      await sink.flush();
      await sink.close();
      sink = null;

      if (_cancelledIds.contains(track.id) || await tempFile.length() == 0) {
        if (await tempFile.exists()) await tempFile.delete();
        return null;
      }

      if (await targetFile.exists()) {
        await targetFile.delete();
      }
      await tempFile.rename(targetPath);

      return track.copyWith(
        isDownloaded: true,
        filePath: targetPath,
      );
    } catch (_) {
      try {
        await sink?.close();
      } catch (_) {}
      try {
        if (await tempFile.exists()) await tempFile.delete();
      } catch (_) {}
      return null;
    } finally {
      _activeClients.remove(track.id);
      _cancelledIds.remove(track.id);
      client.close();
    }
  }

  static Future<void> deleteLocalFile(String? filePath) async {
    if (filePath == null || filePath.isEmpty) return;
    try {
      final f = File(filePath);
      if (await f.exists()) {
        await f.delete();
      }
    } catch (_) {}
  }

  static List<Track> decodeTracks(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final list = <Track>[];
      for (final item in decoded) {
        if (item is Map<String, dynamic>) {
          final t = Track.fromJson(item);
          if (t.filePath != null && t.filePath!.isNotEmpty) {
            list.add(t.copyWith(isDownloaded: true));
          }
        }
      }
      return list;
    } catch (_) {
      return const [];
    }
  }

  static String encodeTracks(List<Track> tracks) =>
      jsonEncode([for (final t in tracks) t.toJson()]);
}
