import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Reads real-time FFT frequency bands (24 bands, normalized 0..1) from the
/// Android `Visualizer` API via platform channels, with safe fallback when
/// unavailable (permission denied, non-Android, or unit tests).
class AudioVisualizerService {
  AudioVisualizerService._();

  static final AudioVisualizerService instance = AudioVisualizerService._();

  static const int bandCount = 24;
  static const MethodChannel _method = MethodChannel(
    'com.vibeplay.apk_musik/visualizer',
  );
  static const EventChannel _stream = EventChannel(
    'com.vibeplay.apk_musik/visualizer_stream',
  );

  /// Current smoothed frequency bands (length = [bandCount], values 0..1).
  final ValueNotifier<List<double>> bands = ValueNotifier<List<double>>(
    List<double>.filled(bandCount, 0.0),
  );

  bool _hasLiveAudio = false;
  bool get hasLiveAudio => _hasLiveAudio;

  int _holders = 0;
  int? _activeSessionId;
  StreamSubscription<dynamic>? _sub;

  Future<void> acquire({int? sessionId}) async {
    _holders++;
    final targetSession = sessionId ?? 0;
    if (_holders > 1 && _activeSessionId == targetSession && _sub != null) {
      return;
    }
    _activeSessionId = targetSession;
    await _startNative(targetSession);
  }

  Future<void> release() async {
    if (_holders > 0) _holders--;
    if (_holders > 0) return;
    await _stopNative();
  }

  Future<void> _startNative(int sessionId) async {
    try {
      _sub ??= _stream.receiveBroadcastStream().listen(
        _onData,
        onError: (_) => _hasLiveAudio = false,
      );
      final ok = await _method.invokeMethod<bool>('start', {
        'sessionId': sessionId,
      });
      if (ok != true) {
        _hasLiveAudio = false;
      }
    } on MissingPluginException {
      _hasLiveAudio = false;
    } on PlatformException {
      _hasLiveAudio = false;
    } catch (_) {
      _hasLiveAudio = false;
    }
  }

  Future<void> _stopNative() async {
    _hasLiveAudio = false;
    _activeSessionId = null;
    await _sub?.cancel();
    _sub = null;
    bands.value = List<double>.filled(bandCount, 0.0);
    try {
      await _method.invokeMethod<void>('stop');
    } catch (_) {}
  }

  void _onData(dynamic raw) {
    if (raw is! List || raw.length < bandCount) return;
    final prev = bands.value;
    final next = List<double>.filled(bandCount, 0.0);
    for (var i = 0; i < bandCount; i++) {
      final v = (raw[i] as num).toDouble().clamp(0.0, 1.0);
      final p = prev[i];
      // Fast attack, smooth release for musical feel.
      next[i] = v > p ? (0.68 * v + 0.32 * p) : (0.32 * v + 0.68 * p);
    }
    _hasLiveAudio = true;
    bands.value = next;
  }
}
