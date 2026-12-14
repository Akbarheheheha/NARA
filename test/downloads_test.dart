import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:apk_musik/core/state/app_state.dart';
import 'package:apk_musik/data/downloads/download_manager.dart';
import 'package:apk_musik/data/models/models.dart';

void main() {
  test('DownloadManager encodeTracks/decodeTracks round-trips downloaded tracks', () {
    final track = const Track(
      id: 'yt-dl-1',
      title: 'Hati-Hati di Jalan',
      artist: 'Tulus',
      album: 'Manusia',
      duration: Duration(minutes: 4),
      source: TrackSource.streaming,
      isDownloaded: true,
      filePath: '/tmp/yt-dl-1.audio',
    );

    final encoded = DownloadManager.encodeTracks([track]);
    final decoded = DownloadManager.decodeTracks(encoded);
    expect(decoded.length, 1);
    expect(decoded.first.id, 'yt-dl-1');
    expect(decoded.first.isDownloaded, isTrue);
    expect(decoded.first.filePath, '/tmp/yt-dl-1.audio');
  });

  test('DownloadsNotifier loads only existing files and removes cleanly', () async {
    final tempDir = await Directory.systemTemp.createTemp('nara_dl_test_');
    addTearDown(() => tempDir.delete(recursive: true));

    final realFile = File('${tempDir.path}${Platform.pathSeparator}real.audio');
    await realFile.writeAsBytes([1, 2, 3, 4]);

    final existingTrack = Track(
      id: 'dl-real',
      title: 'Lagu Nyata',
      artist: 'Tulus',
      album: 'Album',
      duration: const Duration(minutes: 3),
      source: TrackSource.streaming,
      isDownloaded: true,
      filePath: realFile.path,
    );
    final missingTrack = Track(
      id: 'dl-missing',
      title: 'Lagu Hilang',
      artist: 'Hindia',
      album: 'Album',
      duration: const Duration(minutes: 3),
      source: TrackSource.streaming,
      isDownloaded: true,
      filePath: '${tempDir.path}${Platform.pathSeparator}missing.audio',
    );

    SharedPreferences.setMockInitialValues({
      'nara_downloaded_tracks_v1': DownloadManager.encodeTracks([
        existingTrack,
        missingTrack,
      ]),
    });
    final prefs = await SharedPreferences.getInstance();

    final container = ProviderContainer(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);

    final downloaded = container.read(downloadedTracksProvider);
    expect(downloaded.map((t) => t.id), ['dl-real']);

    await container.read(downloadsProvider.notifier).remove('dl-real');
    expect(container.read(downloadedTracksProvider), isEmpty);
    expect(await realFile.exists(), isFalse);
  });
}
