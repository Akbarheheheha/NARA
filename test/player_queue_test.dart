import 'dart:async';

import 'package:apk_musik/core/state/app_state.dart';
import 'package:apk_musik/data/audio/audio_controller.dart';
import 'package:apk_musik/data/models/models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakePlayer extends Fake implements AudioPlayer {
  final StreamController<PlaybackEvent> _eventCtrl =
      StreamController<PlaybackEvent>.broadcast();
  final StreamController<ProcessingState> _procCtrl =
      StreamController<ProcessingState>.broadcast();

  @override
  bool get playing => false;

  @override
  ProcessingState get processingState => ProcessingState.idle;

  @override
  Duration get position => Duration.zero;

  @override
  Duration get bufferedPosition => Duration.zero;

  @override
  double get speed => 1.0;

  @override
  Stream<PlaybackEvent> get playbackEventStream => _eventCtrl.stream;

  @override
  Stream<bool> get playingStream => const Stream.empty();

  @override
  Stream<ProcessingState> get processingStateStream => _procCtrl.stream;

  @override
  Stream<Duration> get positionStream => const Stream.empty();

  @override
  Stream<Duration?> get durationStream => const Stream.empty();

  @override
  Future<Duration?> setAudioSource(
    AudioSource audioSource, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
  }) async =>
      const Duration(minutes: 3);

  @override
  Future<void> play() async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> stop() async {}
}

class _RecordingAudioController extends Fake implements AudioController {
  final _FakePlayer _player = _FakePlayer();
  List<Track> lastQueue = const [];
  int lastStartIndex = -1;

  @override
  AudioPlayer get player => _player;

  @override
  Stream<void> get changes => const Stream.empty();

  @override
  List<Track> get manualQueue => const [];

  @override
  Future<void> playQueue(
    List<Track> tracks,
    int startIndex, {
    bool loopQueue = false,
  }) async {
    lastQueue = tracks;
    lastStartIndex = startIndex;
  }
}

Track _track(String id, {TrackSource source = TrackSource.streaming}) => Track(
      id: id,
      title: 'Lagu $id',
      artist: 'Artis $id',
      album: 'Album',
      duration: const Duration(minutes: 3),
      source: source,
      filePath: source == TrackSource.local ? '/tmp/$id.mp3' : null,
    );

void main() {
  test('PlayerNotifier.play keeps streaming queue separate from local imported tracks', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final controller = _RecordingAudioController();

    final localNote = _track('local-aud20231018', source: TrackSource.local);
    final stream1 = _track('st-1');
    final heroTrack = _track('st-hero');

    final container = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        audioHandlerProvider.overrideWithValue(controller),
      ],
    );
    addTearDown(container.dispose);

    container.read(importedTracksProvider.notifier).state = [localNote];
    container.read(backendTracksProvider.notifier).state = [stream1];
    container.read(backendCatalogLoadingProvider.notifier).setLoading(false);

    await container.read(playerProvider.notifier).play(heroTrack);

    expect(controller.lastStartIndex, 0);
    expect(controller.lastQueue.map((t) => t.id), ['st-hero', 'st-1']);
    expect(controller.lastQueue.any((t) => t.id == localNote.id), isFalse);
  });

  test('AudioController prioritizes manualQueue over nextUp, and triggers autoplay at end of context', () async {
    final fakePlayer = _FakePlayer();
    final controller = AudioController(
      player: fakePlayer,
      resolveStreamUrl: (id) async => 'https://example.com/$id.mp3',
      initAudioSession: false,
    );
    addTearDown(controller.stop);

    final autoplayPick = _track('auto-1');
    controller.onResolveAutoplayNext = (current, queue) async => autoplayPick;

    final t1 = _track('t1');
    final t2 = _track('t2');
    final queuedTrack = _track('manual-1');

    // Start playing context [t1, t2]
    await controller.playQueue([t1, t2], 0);
    expect(controller.currentTrack?.id, 't1');

    // Layer 1: Add to Queue -> plays before t2 (nextUp)
    await controller.addToQueue(queuedTrack);
    expect(controller.manualQueue.map((t) => t.id), ['manual-1']);

    await controller.skipToNext();
    expect(controller.currentTrack?.id, 'manual-1');
    expect(controller.manualQueue, isEmpty);

    // Layer 2: Next plays t2 (nextUp)
    await controller.skipToNext();
    expect(controller.currentTrack?.id, 't2');

    // Layer 3: End of context with loopQueue: false -> triggers Autoplay
    await controller.skipToNext();
    expect(controller.currentTrack?.id, 'auto-1');
  });

  test('AudioController with loopQueue: true (playlist) restarts from first track instead of autoplay', () async {
    final fakePlayer = _FakePlayer();
    final controller = AudioController(
      player: fakePlayer,
      resolveStreamUrl: (id) async => 'https://example.com/$id.mp3',
      initAudioSession: false,
    );
    addTearDown(controller.stop);

    controller.onResolveAutoplayNext = (current, queue) async => _track('auto-1');

    final t1 = _track('t1');
    final t2 = _track('t2');

    await controller.playQueue([t1, t2], 1, loopQueue: true);
    expect(controller.currentTrack?.id, 't2');

    await controller.skipToNext();
    expect(controller.currentTrack?.id, 't1');
  });

  test('AudioController prefetches next streaming track URL while current plays', () async {
    final fakePlayer = _FakePlayer();
    final resolvedIds = <String>[];
    final controller = AudioController(
      player: fakePlayer,
      resolveStreamUrl: (id) async {
        resolvedIds.add(id);
        return 'https://example.com/$id.mp3';
      },
      initAudioSession: false,
    );
    addTearDown(controller.stop);

    await controller.playQueue([_track('p1'), _track('p2')], 0);
    await Future<void>.delayed(Duration.zero);

    expect(resolvedIds, ['p1', 'p2']);
  });

  test('AudioController prefetches Autoplay track and its stream URL before track finishes', () async {
    final fakePlayer = _FakePlayer();
    final resolvedIds = <String>[];
    final resolvedAutoplayFor = <String>[];

    final controller = AudioController(
      player: fakePlayer,
      resolveStreamUrl: (id) async {
        resolvedIds.add(id);
        return 'https://example.com/$id.mp3';
      },
      initAudioSession: false,
    );
    addTearDown(controller.stop);

    controller.onResolveAutoplayNext = (current, queue) async {
      resolvedAutoplayFor.add(current?.id ?? '');
      return _track('auto-prefetched-${resolvedAutoplayFor.length}');
    };

    // Single-track queue -> already at end of context, so Autoplay prefetches immediately
    await controller.playQueue([_track('only-1')], 0);
    await Future<void>.delayed(const Duration(milliseconds: 10));

    expect(resolvedAutoplayFor, ['only-1']);
    expect(resolvedIds, ['only-1', 'auto-prefetched-1']);

    // Next consumes prefetched Autoplay and immediately prefetches the next one
    await controller.skipToNext();
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(controller.currentTrack?.id, 'auto-prefetched-1');
    expect(resolvedAutoplayFor, ['only-1', 'auto-prefetched-1']);
  });
}
