import 'dart:async';

import 'package:apk_musik/data/audio/audio_controller.dart';
import 'package:apk_musik/data/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';

class _FakeAudioPlayer extends Fake implements AudioPlayer {
  final StreamController<PlaybackEvent> _eventCtrl =
      StreamController<PlaybackEvent>.broadcast();
  final StreamController<ProcessingState> _procCtrl =
      StreamController<ProcessingState>.broadcast();

  bool _playing = false;
  ProcessingState _processingState = ProcessingState.idle;
  Duration _position = Duration.zero;
  Duration? _duration;

  final List<String> events = [];
  final List<String> loadedUris = [];
  Completer<void>? nextSetSourceCompleter;

  @override
  bool get playing => _playing;

  @override
  ProcessingState get processingState => _processingState;

  @override
  Duration get position => _position;

  @override
  Duration get bufferedPosition => _position;

  @override
  Duration? get duration => _duration;

  @override
  double get speed => 1.0;

  @override
  Stream<PlaybackEvent> get playbackEventStream => _eventCtrl.stream;

  @override
  Stream<ProcessingState> get processingStateStream => _procCtrl.stream;

  void emitPlayingReady({Duration? duration, Duration position = Duration.zero}) {
    _duration = duration;
    _position = position;
    _processingState = ProcessingState.ready;
    _playing = true;
    _eventCtrl.add(PlaybackEvent(processingState: _processingState));
  }

  void emitPlaybackError(Object error) {
    _eventCtrl.addError(error);
  }

  @override
  Future<Duration?> setAudioSource(
    AudioSource source, {
    bool preload = true,
    Duration? initialPosition,
    int? initialIndex,
  }) async {
    final uri = source is UriAudioSource ? source.uri.toString() : source.toString();
    events.add('setAudioSource:$uri');
    loadedUris.add(uri);
    final pending = nextSetSourceCompleter;
    if (pending != null) {
      nextSetSourceCompleter = null;
      await pending.future;
    }
    _processingState = ProcessingState.ready;
    _duration = const Duration(minutes: 3);
    _position = Duration.zero;
    _eventCtrl.add(PlaybackEvent(processingState: _processingState));
    return _duration;
  }

  @override
  Future<void> play() async {
    events.add('play');
    _playing = true;
    if (_processingState == ProcessingState.idle) {
      _processingState = ProcessingState.ready;
    }
    _eventCtrl.add(PlaybackEvent(processingState: _processingState));
  }

  @override
  Future<void> pause() async {
    events.add('pause');
    _playing = false;
    _eventCtrl.add(PlaybackEvent(processingState: _processingState));
  }

  @override
  Future<void> stop() async {
    events.add('stop');
    _playing = false;
    _processingState = ProcessingState.idle;
    _position = Duration.zero;
    _duration = null;
    _eventCtrl.add(PlaybackEvent(processingState: _processingState));
  }

  @override
  Future<void> seek(Duration? position, {int? index}) async {
    _position = position ?? Duration.zero;
    _eventCtrl.add(PlaybackEvent(processingState: _processingState));
  }

  Future<void> close() async {
    await _eventCtrl.close();
    await _procCtrl.close();
  }
}

Track _streamingTrack(String id, String title) => Track(
      id: id,
      title: title,
      artist: 'Tenxi',
      album: 'Album',
      source: TrackSource.streaming,
      duration: const Duration(minutes: 3),
    );

void main() {
  test('stops previous track immediately and ignores stale stream URLs on rapid skip',
      () async {
    final fakePlayer = _FakeAudioPlayer();
    final completers = <String, Completer<String?>>{
      't1': Completer<String?>(),
      't2': Completer<String?>(),
      't3': Completer<String?>(),
    };
    final controller = AudioController(
      player: fakePlayer,
      initAudioSession: false,
      resolveStreamUrl: (id) => completers[id]!.future,
    );

    final queue = [
      _streamingTrack('t0', 'Track 0'),
      _streamingTrack('t1', 'Track 1'),
      _streamingTrack('t2', 'Track 2'),
      _streamingTrack('t3', 'Track 3'),
    ];

    // Simulate Track 0 currently playing mid-song.
    fakePlayer.emitPlayingReady(
      duration: const Duration(minutes: 2, seconds: 19),
      position: const Duration(seconds: 68),
    );

    // Rapid skip: t0 -> t1 -> t2 -> t3
    unawaited(controller.playQueue(queue, 1));
    unawaited(controller.skipToNext());
    unawaited(controller.skipToNext());

    await Future<void>.delayed(Duration.zero);

    // Old playback must have stopped immediately and controller stays preparing.
    expect(controller.currentTrack?.id, 't3');
    expect(controller.isPreparing, isTrue);
    expect(fakePlayer.playing, isFalse);

    // Stale t1 resolves first, stale t2 fails with null -> both must be ignored.
    completers['t1']!.complete('https://example.com/t1.m4a');
    completers['t2']!.complete(null);
    await Future<void>.delayed(const Duration(milliseconds: 10));

    expect(fakePlayer.loadedUris, isEmpty);
    expect(controller.error, isNull);
    expect(controller.isPreparing, isTrue);

    // Final target t3 resolves -> only t3 loads and plays.
    completers['t3']!.complete('https://example.com/t3.m4a');
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(fakePlayer.loadedUris, ['https://example.com/t3.m4a']);
    expect(controller.isPreparing, isFalse);
    expect(fakePlayer.playing, isTrue);
    expect(controller.currentTrack?.id, 't3');

    await fakePlayer.close();
  });

  test('in-flight setAudioSource is superseded cleanly without playing stale source',
      () async {
    final fakePlayer = _FakeAudioPlayer();
    final setSourceGate = Completer<void>();
    fakePlayer.nextSetSourceCompleter = setSourceGate;

    final controller = AudioController(
      player: fakePlayer,
      initAudioSession: false,
      resolveStreamUrl: (id) async => 'https://example.com/$id.m4a',
    );

    final queue = [
      _streamingTrack('t1', 'Track 1'),
      _streamingTrack('t2', 'Track 2'),
    ];

    final f1 = controller.playQueue(queue, 0);
    // Let t1 enter setAudioSource and pause on setSourceGate.
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(fakePlayer.loadedUris, ['https://example.com/t1.m4a']);

    // Rapidly skip to t2 while t1 is inside setAudioSource.
    final f2 = controller.skipToNext();
    setSourceGate.complete();
    await Future.wait([f1, f2]);
    await Future<void>.delayed(const Duration(milliseconds: 10));

    expect(fakePlayer.loadedUris, [
      'https://example.com/t1.m4a',
      'https://example.com/t2.m4a',
    ]);
    // t1 must never trigger play() after being superseded; t2 plays at the end.
    final lastSetT1 = fakePlayer.events.indexOf('setAudioSource:https://example.com/t1.m4a');
    final stopAfterT1 = fakePlayer.events.indexOf('stop', lastSetT1);
    final setT2 = fakePlayer.events.indexOf('setAudioSource:https://example.com/t2.m4a');
    expect(stopAfterT1, greaterThan(lastSetT1));
    expect(setT2, greaterThan(stopAfterT1));
    expect(fakePlayer.events.last, 'play');

    await fakePlayer.close();
  });

  test('clears error when playback is active and play() retries failed track',
      () async {
    final fakePlayer = _FakeAudioPlayer();
    var shouldFail = true;
    final controller = AudioController(
      player: fakePlayer,
      initAudioSession: false,
      resolveStreamUrl: (id) async =>
          shouldFail ? null : 'https://example.com/$id.m4a',
    );

    final queue = [_streamingTrack('t1', 'Berubah')];
    await controller.playQueue(queue, 0);

    expect(
      controller.error,
      'Format audio tidak tersedia di server untuk "Berubah".',
    );
    expect(controller.isPreparing, isFalse);
    expect(fakePlayer.playing, isFalse);

    // Retrying via play() clears error and reloads track.
    shouldFail = false;
    await controller.play();
    expect(controller.error, isNull);
    expect(fakePlayer.playing, isTrue);
    expect(fakePlayer.loadedUris, ['https://example.com/t1.m4a']);

    // Simulate a late/transient error after active playback -> error clears when
    // player emits ready+playing event, and onError while playing is ignored.
    fakePlayer.emitPlaybackError(Exception('transient'));
    expect(controller.error, isNull);

    await fakePlayer.close();
  });
}
