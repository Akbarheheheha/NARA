import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/state/app_state.dart';
import '../../data/api/nara_api_client.dart';
import 'widget_bridge.dart';

/// Mendorong state now playing (judul, artis, baris lirik aktif, progress,
/// play/pause) ke widget homescreen NARA. Cukup di-watch sekali dari NaraApp.
///
/// Update dibatasi supaya launcher tidak kebanjiran: push langsung hanya saat
/// lagu, status play, atau baris lirik berubah. Perubahan progress saja
/// di-push paling cepat sekali per 2 detik.
final widgetNowPlayingSyncProvider = Provider<void>((ref) {
  String? trackId;
  List<LyricLine> lines = const [];
  var wasActive = false;
  var lastPlaying = false;
  var lastLyric = '';
  var lastTitle = '';
  var lastArtist = '';
  var lastArtwork = '';
  var lastProgress = -1000;
  var lastPush = DateTime.fromMillisecondsSinceEpoch(0);
  var disposed = false;

  // Argumen evaluasi terakhir, dipakai ulang saat lirik selesai dimuat.
  var curTitle = '';
  var curArtist = '';
  var curArtwork = '';
  var curPositionMs = 0;
  var curProgress = 0;
  var curPlaying = false;
  var curActive = false;

  String lyricAt(int positionMs) {
    if (lines.isEmpty) return '';
    for (var i = lines.length - 1; i >= 0; i--) {
      if (lines[i].timestamp.inMilliseconds <= positionMs) {
        return lines[i].text.trim();
      }
    }
    return '';
  }

  void evaluate({bool force = false}) {
    if (disposed) return;
    if (!curActive) {
      if (wasActive || force) {
        wasActive = false;
        lastTitle = '';
        lastArtist = '';
        lastLyric = '';
        WidgetBridge.setNowPlaying(
          active: false,
          title: '',
          artist: '',
          artworkUrl: '',
          lyric: '',
          progress: 0,
          playing: false,
        );
      }
      return;
    }

    final lyric = lyricAt(curPositionMs);
    final now = DateTime.now();
    final structural = !wasActive ||
        force ||
        curTitle != lastTitle ||
        curArtist != lastArtist ||
        curArtwork != lastArtwork ||
        curPlaying != lastPlaying ||
        lyric != lastLyric;
    final progressOnly = (curProgress - lastProgress).abs() >= 8 &&
        now.difference(lastPush) >= const Duration(seconds: 2);
    if (!structural && !progressOnly) return;

    wasActive = true;
    lastTitle = curTitle;
    lastArtist = curArtist;
    lastArtwork = curArtwork;
    lastPlaying = curPlaying;
    lastLyric = lyric;
    lastProgress = curProgress;
    lastPush = now;
    WidgetBridge.setNowPlaying(
      active: true,
      title: curTitle,
      artist: curArtist,
      artworkUrl: curArtwork,
      lyric: lyric,
      progress: curProgress,
      playing: curPlaying,
    );
  }

  Future<void> loadLyrics(
    String id,
    String title,
    String artist,
    Duration? duration,
  ) async {
    try {
      final data = await NaraApiClient.fetchLyrics(
        id,
        title: title,
        artist: artist,
        duration: duration,
      );
      if (disposed || trackId != id) return;
      lines = data?.syncedLines ?? const [];
      evaluate(force: true);
    } catch (_) {
      // Tanpa lirik, widget tetap menampilkan judul dan progress.
    }
  }

  ref.listen(playerProvider, (prev, next) {
    final current = next.current;
    if (current == null) {
      trackId = null;
      lines = const [];
      curActive = false;
      evaluate();
      return;
    }

    if (current.id != trackId) {
      trackId = current.id;
      lines = const [];
      loadLyrics(current.id, current.title, current.artist, current.duration);
    }

    curActive = true;
    curTitle = current.title;
    curArtist = current.artist.trim();
    curArtwork = current.artworkUrl ?? '';
    curPositionMs = next.position.inMilliseconds;
    curProgress = (next.progress * 1000).round().clamp(0, 1000);
    curPlaying = next.isPlaying;
    evaluate();
  }, fireImmediately: true);

  ref.onDispose(() => disposed = true);
});
