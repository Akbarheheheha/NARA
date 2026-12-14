import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:just_audio/just_audio.dart';

import '../api/nara_api_client.dart';
import '../models/models.dart';
import 'audio_sources.dart';
import 'nara_equalizer.dart';

enum NaraRepeat { off, all, one }

/// Single center of playback. Also the audio_service handler, so the
/// notification, lock screen and headphone buttons drive this same player.
class AudioController extends BaseAudioHandler with SeekHandler {
  AudioController({
    this._sources = const [
      LocalAudioSource(),
      StreamingAudioSource(),
    ],
    AudioPlayer? player,
    Future<String?> Function(String trackId)? resolveStreamUrl,
    this._initAudioSession = true,
  }) : _resolveStreamUrl = resolveStreamUrl != null
            ? ((track) => resolveStreamUrl(track.id))
            : ((track) => NaraApiClient.resolvePlayableAudioUrl(
                  track.id,
                  title: track.title,
                  artist: track.artist,
                )),
       _refreshStreamUrl = resolveStreamUrl != null
            ? null
            : ((track) => NaraApiClient.resolvePlayableAudioUrl(
                  track.id,
                  title: track.title,
                  artist: track.artist,
                  forceRefresh: true,
                )) {
    _player = player ?? AudioPlayer(audioPipeline: equalizer.pipeline);
    _init();
  }

  final List<TrackAudioSource> _sources;
  final Future<String?> Function(Track track) _resolveStreamUrl;
  final Future<String?> Function(Track track)? _refreshStreamUrl;
  final bool _initAudioSession;

  /// Equalizer (Android only); dipasang ke pipeline player yang sama.
  final NaraEqualizer equalizer = NaraEqualizer();
  late final AudioPlayer _player;

  List<Track> _queueTracks = [];
  final List<Track> _manualQueue = [];
  int _index = -1;
  bool _shuffle = false;
  NaraRepeat _repeat = NaraRepeat.all;
  String? _error;
  bool _preparing = false;
  Track? _prefetchedAutoplay;
  String? _prefetchedAutoplayForId;
  bool _autoplayPrefetching = false;

  /// True when the queue is a user playlist: repeat-all restarts it at the end
  /// instead of handing over to autoplay.
  bool _loopQueue = false;

  /// Optional Spotify-style autoplay resolver called when manual queue and
  /// active context (`nextUp`) are exhausted.
  Future<Track?> Function(Track? currentTrack, List<Track> queueTracks)?
      onResolveAutoplayNext;

  /// Bumped on every new playback request and on stop(). A playback that
  /// finds a different value after an await has been superseded and must not
  /// start audio (prevents audio resuming after the user dismissed it).
  int _playToken = 0;
  Future<void> _playerSerial = Future<void>.value();

  final StreamController<void> _changes = StreamController.broadcast();

  /// Emits whenever queue, index, shuffle, repeat or error change.
  Stream<void> get changes => _changes.stream;

  AudioPlayer get player => _player;
  int? get androidAudioSessionId => _player.androidAudioSessionId;
  List<Track> get tracks => List.unmodifiable(_queueTracks);
  List<Track> get manualQueue => List.unmodifiable(_manualQueue);
  int get currentIndex => _index;
  Track? get currentTrack =>
      _index >= 0 && _index < _queueTracks.length ? _queueTracks[_index] : null;
  bool get shuffleEnabled => _shuffle;
  NaraRepeat get repeat => _repeat;
  String? get error => _error;
  bool get isPreparing => _preparing;

  /// Id sesi playback saat ini. Naik setiap permintaan playback baru (termasuk
  /// repeat-one dan replay lagu yang sama) dan saat stop(). Dipakai Listening
  /// History untuk membedakan satu sesi dengar dari sesi berikutnya.
  int get playbackSession => _playToken;

  Future<T> _runSerializedPlayerOp<T>(Future<T> Function() op) {
    final next = _playerSerial.then((_) => op());
    _playerSerial = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return next;
  }

  Future<void> _init() async {
    if (_initAudioSession) {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
      await equalizer.load();

      // Audio interruption: calls, other apps, unplugged headphones.
      session.interruptionEventStream.listen((event) {
        if (event.begin) {
          switch (event.type) {
            case AudioInterruptionType.duck:
              _player.setVolume(0.4);
            case AudioInterruptionType.pause:
            case AudioInterruptionType.unknown:
              _player.pause();
          }
        } else {
          switch (event.type) {
            case AudioInterruptionType.duck:
              _player.setVolume(1.0);
            case AudioInterruptionType.pause:
              _player.play();
            case AudioInterruptionType.unknown:
              break;
          }
        }
      });
      session.becomingNoisyEventStream.listen((_) => _player.pause());
    }

    _player.playbackEventStream.listen(
      (_) {
        if (_error != null &&
            _player.playing &&
            _player.processingState == ProcessingState.ready) {
          _error = null;
          _changes.add(null);
        }
        _broadcastState();
      },
      onError: (Object e, StackTrace _) {
        if (_player.playing) return;
        _error = 'Lagu tidak bisa diputar.';
        _preparing = false;
        _changes.add(null);
      },
    );

    _player.processingStateStream.listen((state) {
      if (state == ProcessingState.completed) _onCompleted();
    });
  }

  void _broadcastState() {
    if (_queueTracks.isEmpty) {
      // No active track (stopped): never re-publish controls, so a late
      // player event cannot revive the media notification.
      playbackState.add(PlaybackState());
      return;
    }
    final playing = _player.playing;
    playbackState.add(
      PlaybackState(
        controls: [
          MediaControl.skipToPrevious,
          if (playing) MediaControl.pause else MediaControl.play,
          MediaControl.skipToNext,
        ],
        systemActions: const {MediaAction.seek},
        androidCompactActionIndices: const [0, 1, 2],
        processingState: const {
          ProcessingState.idle: AudioProcessingState.idle,
          ProcessingState.loading: AudioProcessingState.loading,
          ProcessingState.buffering: AudioProcessingState.buffering,
          ProcessingState.ready: AudioProcessingState.ready,
          ProcessingState.completed: AudioProcessingState.completed,
        }[_player.processingState]!,
        playing: playing,
        updatePosition: _player.position,
        bufferedPosition: _player.bufferedPosition,
        speed: _player.speed,
        queueIndex: _index < 0 ? null : _index,
      ),
    );
  }

  TrackAudioSource? _sourceFor(Track track) {
    for (final s in _sources) {
      if (s.supports(track)) return s;
    }
    return null;
  }

  /// Replace the queue and start playing [startIndex].
  Future<void> playQueue(
    List<Track> tracks,
    int startIndex, {
    bool loopQueue = false,
  }) async {
    if (tracks.isEmpty) return;
    _prefetchedAutoplay = null;
    _prefetchedAutoplayForId = null;
    _loopQueue = loopQueue;
    _queueTracks = List.of(tracks);
    queue.add([for (final t in tracks) mediaItemFor(t)]);
    await _playIndex(startIndex.clamp(0, tracks.length - 1));
  }

  /// Spotify-style "Add to Queue": plays right after the current song finishes
  /// (before `nextUp` context tracks and before `autoplay`).
  Future<void> addToQueue(Track track) async {
    if (_queueTracks.isEmpty || _index < 0) {
      await playQueue([track], 0);
      return;
    }
    _manualQueue.add(track);
    _changes.add(null);
  }

  void clearManualQueue() {
    if (_manualQueue.isEmpty) return;
    _manualQueue.clear();
    _changes.add(null);
  }

  Future<void> _playIndex(int index) async {
    if (index < 0 || index >= _queueTracks.length) return;
    final token = ++_playToken;
    _index = index;
    _error = null;
    _preparing = true;
    final track = _queueTracks[index];
    mediaItem.add(mediaItemFor(track));
    _broadcastState();
    _changes.add(null);

    // Stop any previous track immediately so its audio, position, and duration
    // cannot keep playing under the new track's metadata while resolving URL.
    await _runSerializedPlayerOp(() async {
      await _player.stop();
    });
    if (token != _playToken) return;

    var resolvedTrack = track;
    final hasValidLocalCopy = track.filePath != null &&
        track.filePath!.isNotEmpty &&
        (track.filePath!.startsWith('http') ||
            track.filePath!.startsWith('data:') ||
            track.filePath!.startsWith('blob:') ||
            File(track.filePath!).existsSync());
    if (track.source == TrackSource.streaming && !hasValidLocalCopy) {
      final playableUrl = await _resolveStreamUrl(track);
      if (token != _playToken) return;
      if (playableUrl == null) {
        await _runSerializedPlayerOp(() async {
          if (token != _playToken) return;
          await _player.stop();
        });
        if (token != _playToken) return;
        _preparing = false;
        _error = 'Format audio tidak tersedia di server untuk "${track.title}".';
        _changes.add(null);
        return;
      }
      resolvedTrack = track.copyWith(streamUrl: playableUrl, filePath: null);
    }

    final audio = _sourceFor(resolvedTrack)?.build(resolvedTrack);
    if (audio == null) {
      await _runSerializedPlayerOp(() async {
        if (token != _playToken) return;
        await _player.stop();
      });
      if (token != _playToken) return;
      _preparing = false;
      _error = 'Lagu ini belum punya sumber audio.';
      _changes.add(null);
      return;
    }

    await _runSerializedPlayerOp(() async {
      if (token != _playToken) return;
      try {
        await _player.setAudioSource(audio);
        if (token != _playToken) {
          await _player.stop();
          return;
        }
        _preparing = false;
        _error = null;
        if (_initAudioSession) unawaited(equalizer.reapply());
        _changes.add(null);
        unawaited(_player.play());
        _prefetchNext();
      } catch (_) {
        if (token != _playToken) return;
        // If a cached YouTube stream URL expired/403'd, force-refresh once before failing.
        final refreshFn = _refreshStreamUrl;
        if (refreshFn != null &&
            track.source == TrackSource.streaming &&
            !hasValidLocalCopy) {
          NaraApiClient.invalidateStreamCache(track.id);
          final refreshedUrl = await refreshFn(track);
          if (token != _playToken) return;
          if (refreshedUrl != null) {
            final retriedTrack = track.copyWith(
              streamUrl: refreshedUrl,
              filePath: null,
            );
            final retriedAudio = _sourceFor(retriedTrack)?.build(retriedTrack);
            if (retriedAudio != null) {
              try {
                await _player.setAudioSource(retriedAudio);
                if (token != _playToken) {
                  await _player.stop();
                  return;
                }
                _preparing = false;
                _error = null;
                if (_initAudioSession) unawaited(equalizer.reapply());
                _changes.add(null);
                unawaited(_player.play());
                _prefetchNext();
                return;
              } catch (_) {}
            }
          }
        }
        if (token != _playToken) return;
        await _player.stop();
        _preparing = false;
        _error = 'Lagu tidak bisa diputar.';
        _changes.add(null);
      }
    });
  }

  int _randomOther() {
    if (_queueTracks.length < 2) return _index;
    final rng = Random();
    var next = rng.nextInt(_queueTracks.length);
    if (next == _index) next = (next + 1) % _queueTracks.length;
    return next;
  }

  /// Spotify-style pre-fetch: resolve the next streaming track's URL (and even
  /// pre-resolve the next Autoplay track at the end of a queue) in the
  /// background while the current track plays so Next/auto-advance is near-instant.
  void _prefetchNext() {
    Track? candidate;
    if (_manualQueue.isNotEmpty) {
      candidate = _manualQueue.first;
    } else if (!_shuffle && _index >= 0 && _index + 1 < _queueTracks.length) {
      candidate = _queueTracks[_index + 1];
    }

    if (candidate != null) {
      if (candidate.source == TrackSource.streaming &&
          (candidate.filePath == null || candidate.filePath!.isEmpty)) {
        unawaited(_resolveStreamUrl(candidate).catchError((_) => null));
      }
      return;
    }

    // At the end of context (`nextUp` exhausted): pre-resolve Autoplay + its stream URL.
    final resolver = onResolveAutoplayNext;
    final current = currentTrack;
    if (resolver == null ||
        current == null ||
        _repeat == NaraRepeat.one ||
        (_repeat == NaraRepeat.all && _loopQueue && _queueTracks.length > 1) ||
        _autoplayPrefetching ||
        (_prefetchedAutoplay != null &&
            _prefetchedAutoplayForId == current.id)) {
      return;
    }

    _autoplayPrefetching = true;
    final tokenAtStart = _playToken;
    final forId = current.id;
    unawaited(() async {
      try {
        final nextTrack = await resolver(current, List.of(_queueTracks));
        if (tokenAtStart != _playToken || nextTrack == null) return;
        if (nextTrack.id == forId) return;
        _prefetchedAutoplay = nextTrack;
        _prefetchedAutoplayForId = forId;
        if (nextTrack.source == TrackSource.streaming &&
            (nextTrack.filePath == null || nextTrack.filePath!.isEmpty)) {
          await _resolveStreamUrl(nextTrack);
        }
      } catch (_) {
        // Ignore background prefetch errors.
      } finally {
        _autoplayPrefetching = false;
      }
    }());
  }

  Future<void> _onCompleted() async {
    // stop() may have cleared the queue just as the track completed.
    if (_queueTracks.isEmpty || _index < 0) return;
    if (_repeat == NaraRepeat.one) {
      await _playIndex(_index);
      return;
    }
    await _advanceNext(fromCompletion: true);
  }

  @override
  Future<void> skipToNext() async {
    if (_queueTracks.isEmpty) return;
    await _advanceNext(fromCompletion: false);
  }

  /// Spotify 3-layer next-track priority:
  /// 1. `queued` (`_manualQueue` added by user)
  /// 2. `nextUp` (remaining tracks in `_queueTracks`, or random if shuffle)
  /// 3. `autoplay` (dynamic recommendation when context ends)
  Future<void> _advanceNext({required bool fromCompletion}) async {
    if (_queueTracks.isEmpty) return;

    // Layer 1: manual queue ("Next in Queue") always plays first.
    if (_manualQueue.isNotEmpty) {
      final nextManual = _manualQueue.removeAt(0);
      final insertAt = (_index + 1).clamp(0, _queueTracks.length);
      _queueTracks.insert(insertAt, nextManual);
      queue.add([for (final t in _queueTracks) mediaItemFor(t)]);
      await _playIndex(insertAt);
      return;
    }

    // Layer 2: active context (`nextUp`).
    if (_shuffle && _queueTracks.length > 1) {
      await _playIndex(_randomOther());
      return;
    }

    final isLast = _index >= _queueTracks.length - 1;
    if (!isLast) {
      await _playIndex(_index + 1);
      return;
    }

    // Repeat-all wins over autoplay: the finished playlist starts over.
    if (_repeat == NaraRepeat.all && _loopQueue && _queueTracks.length > 1) {
      await _playIndex(0);
      return;
    }

    // Layer 3: dynamic autoplay when context ends or only 1 track was queued.
    Track? autoplayTrack;
    if (_prefetchedAutoplay != null &&
        _prefetchedAutoplayForId == currentTrack?.id) {
      autoplayTrack = _prefetchedAutoplay;
      _prefetchedAutoplay = null;
      _prefetchedAutoplayForId = null;
    } else {
      final resolver = onResolveAutoplayNext;
      if (resolver != null) {
        final tokenAtStart = _playToken;
        autoplayTrack = await resolver(currentTrack, _queueTracks);
        if (tokenAtStart != _playToken) return;
      }
    }

    if (autoplayTrack != null && autoplayTrack.id != currentTrack?.id) {
      _queueTracks.add(autoplayTrack);
      queue.add([for (final t in _queueTracks) mediaItemFor(t)]);
      await _playIndex(_queueTracks.length - 1);
      return;
    }

    // Fallback when offline / no autoplay candidate: repeat-all wraps, repeat-off stops.
    if (_repeat == NaraRepeat.all) {
      await _playIndex(0);
    } else if (fromCompletion) {
      await _player.pause();
      await _player.seek(Duration.zero);
    }
  }

  @override
  Future<void> play() async {
    if (_error != null && _index >= 0 && _index < _queueTracks.length) {
      NaraApiClient.invalidateStreamCache(_queueTracks[_index].id);
      await _playIndex(_index);
      return;
    }
    if (_error != null) {
      _error = null;
      _changes.add(null);
    }
    await _player.play();
  }

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  /// Kecepatan putar (0.75x - 1.5x). Tidak disimpan: kembali ke 1.0x saat app
  /// dibuka ulang.
  @override
  Future<void> setSpeed(double speed) => _player.setSpeed(speed);

  @override
  Future<void> skipToPrevious() async {
    if (_queueTracks.isEmpty) return;
    if (_player.position.inSeconds > 3) {
      await _player.seek(Duration.zero);
      return;
    }
    await _playIndex((_index - 1 + _queueTracks.length) % _queueTracks.length);
  }

  @override
  Future<void> skipToQueueItem(int index) async {
    if (index < 0 || index >= _queueTracks.length) return;
    await _playIndex(index);
  }

  @override
  Future<void> stop() async {
    final token = ++_playToken;
    // Clear the active track first so every listener (mini player, now
    // playing) drops it immediately and stays in sync with the player.
    _queueTracks = [];
    _manualQueue.clear();
    _prefetchedAutoplay = null;
    _prefetchedAutoplayForId = null;
    _index = -1;
    _error = null;
    _preparing = false;
    _changes.add(null);

    await _runSerializedPlayerOp(() => _player.stop());
    // A new playback started while we were stopping: leave it alone.
    if (token != _playToken) return;

    queue.add(const []);
    mediaItem.add(null);
    // Explicit idle state (no controls) so the notification is removed even
    // if the base stop() does not publish one.
    playbackState.add(PlaybackState());
    // Idle state + ends the foreground service, which removes the
    // media notification.
    await super.stop();
    _changes.add(null);
  }

  void toggleShuffle() {
    _shuffle = !_shuffle;
    _changes.add(null);
  }

  void cycleRepeat() {
    _repeat = switch (_repeat) {
      NaraRepeat.off => NaraRepeat.all,
      NaraRepeat.all => NaraRepeat.one,
      NaraRepeat.one => NaraRepeat.off,
    };
    _changes.add(null);
  }
}
