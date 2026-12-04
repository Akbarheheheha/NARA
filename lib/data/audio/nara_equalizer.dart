import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Urutan enum = urutan item pada ring (searah jarum jam dari atas).
enum EqPreset {
  bassBoost,
  trebleBoost,
  vocal,
  rock,
  electronic,
  pop,
  jazz,
  classical,
  flat,
}

extension EqPresetInfo on EqPreset {
  String get label => switch (this) {
        EqPreset.bassBoost => 'Bass Boost',
        EqPreset.trebleBoost => 'Treble Boost',
        EqPreset.vocal => 'Vocal',
        EqPreset.rock => 'Rock',
        EqPreset.electronic => 'Electronic',
        EqPreset.pop => 'Pop',
        EqPreset.jazz => 'Jazz',
        EqPreset.classical => 'Classical',
        EqPreset.flat => 'Flat',
      };

  /// Gain (dB) pada titik anchor 60 Hz, 230 Hz, 910 Hz, 3.6 kHz, 14 kHz.
  List<double> get curve => switch (this) {
        EqPreset.bassBoost => const [6, 4.5, 1, 0, 0],
        EqPreset.trebleBoost => const [0, 0, 0, 3.5, 6],
        EqPreset.vocal => const [-2, -1, 3, 4, 2],
        EqPreset.rock => const [4, 2, -1, 2.5, 4],
        EqPreset.electronic => const [5, 3, 0, 2, 5],
        EqPreset.pop => const [-1, 2, 3, 2, -1],
        EqPreset.jazz => const [2, 3, 1, -1, -2],
        EqPreset.classical => const [0, 0, 0, 2, 3],
        EqPreset.flat => const [0, 0, 0, 0, 0],
      };
}

/// Membungkus [AndroidEqualizer] milik just_audio. Hanya aktif di Android;
/// di platform lain [supported] = false dan semua method menjadi no-op.
class NaraEqualizer {
  NaraEqualizer() {
    if (!kIsWeb && Platform.isAndroid) {
      _eq = AndroidEqualizer();
    }
  }

  static const _prefKey = 'nara_eq_preset';
  static const _anchorsHz = [60.0, 230.0, 910.0, 3600.0, 14000.0];

  AndroidEqualizer? _eq;

  /// Preset yang sedang dipilih (dibaca UI).
  final ValueNotifier<EqPreset> preset = ValueNotifier(EqPreset.flat);

  bool get supported => _eq != null;

  /// Dipasang ke AudioPlayer. Null jika platform tidak mendukung.
  AudioPipeline? get pipeline =>
      _eq == null ? null : AudioPipeline(androidAudioEffects: [_eq!]);

  /// Memuat preset tersimpan.
  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final i = prefs.getInt(_prefKey);
      if (i != null && i >= 0 && i < EqPreset.values.length) {
        preset.value = EqPreset.values[i];
      }
    } catch (_) {}
  }

  Future<void> select(EqPreset next) async {
    preset.value = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_prefKey, next.index);
    } catch (_) {}
    await reapply();
  }

  /// Menerapkan preset aktif ke band perangkat. Aman dipanggil berulang;
  /// parameter band baru tersedia setelah audio source dimuat.
  Future<void> reapply() async {
    final eq = _eq;
    if (eq == null) return;
    try {
      await eq.setEnabled(true);
      final params = await eq.parameters;
      final curve = preset.value.curve;
      for (final band in params.bands) {
        final gain = _gainAt(band.centerFrequency, curve)
            .clamp(params.minDecibels, params.maxDecibels)
            .toDouble();
        await band.setGain(gain);
      }
    } catch (_) {
      // Parameter belum siap (belum ada audio source) â€” dicoba lagi saat
      // lagu berikutnya dimuat.
    }
  }

  /// Interpolasi linear pada skala logaritmik frekuensi.
  static double _gainAt(double hz, List<double> curve) {
    if (hz <= _anchorsHz.first) return curve.first;
    if (hz >= _anchorsHz.last) return curve.last;
    for (var i = 0; i < _anchorsHz.length - 1; i++) {
      final lo = _anchorsHz[i];
      final hi = _anchorsHz[i + 1];
      if (hz >= lo && hz <= hi) {
        final t = (math.log(hz) - math.log(lo)) / (math.log(hi) - math.log(lo));
        return curve[i] + (curve[i + 1] - curve[i]) * t;
      }
    }
    return 0;
  }
}
