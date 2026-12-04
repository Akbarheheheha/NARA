import 'dart:math' as math;
import 'dart:typed_data';

/// Generates an in-memory WAV byte array for built-in demo tracks
/// so the user can immediately test playback on Android / Windows without needing MP3 files first.
Uint8List generateDemoWav({
  required List<Map<String, double>> notes,
  double tempo = 110,
  String style = 'warm',
}) {
  const int sampleRate = 44100;
  final double beatDuration = 60.0 / tempo;

  double totalSeconds = 0;
  for (final n in notes) {
    totalSeconds += (n['beats'] ?? 1.0) * beatDuration;
  }

  final int numSamples = (sampleRate * totalSeconds).floor();
  final int dataSize = numSamples * 2;
  final ByteData buffer = ByteData(44 + dataSize);

  void writeString(int offset, String s) {
    for (int i = 0; i < s.length; i++) {
      buffer.setUint8(offset + i, s.codeUnitAt(i));
    }
  }

  // RIFF Header
  writeString(0, 'RIFF');
  buffer.setUint32(4, 36 + dataSize, Endian.little);
  writeString(8, 'WAVE');
  writeString(12, 'fmt ');
  buffer.setUint32(16, 16, Endian.little);
  buffer.setUint16(20, 1, Endian.little); // PCM
  buffer.setUint16(22, 1, Endian.little); // Mono
  buffer.setUint32(24, sampleRate, Endian.little);
  buffer.setUint32(28, sampleRate * 2, Endian.little);
  buffer.setUint16(32, 2, Endian.little);
  buffer.setUint16(34, 16, Endian.little);
  writeString(36, 'data');
  buffer.setUint32(40, dataSize, Endian.little);

  int currentSample = 0;
  for (final note in notes) {
    final double freq = note['freq'] ?? 261.63;
    final double beats = note['beats'] ?? 1.0;
    final int noteSamples = (beats * beatDuration * sampleRate).floor();
    final double noteTime = noteSamples / sampleRate;

    for (int i = 0; i < noteSamples && currentSample < numSamples; i++) {
      final double t = i / sampleRate;
      final double attack = math.min(1.0, t / 0.04);
      final double release = math.min(1.0, (noteTime - t) / 0.08);
      final double env = attack * release * math.exp(-t * 1.3);

      double osc = 0;
      if (freq > 0) {
        if (style == 'warm') {
          osc = math.sin(2 * math.pi * freq * t) * 0.7 +
              math.sin(2 * math.pi * (freq * 2) * t) * 0.2 +
              math.sin(2 * math.pi * (freq * 0.5) * t) * 0.3;
        } else if (style == 'chill') {
          osc = math.sin(2 * math.pi * freq * t) * 0.8 +
              math.sin(2 * math.pi * (freq * 1.5) * t) * 0.15;
        } else {
          osc = math.sin(2 * math.pi * freq * t) * 0.75 +
              math.sin(2 * math.pi * (freq * 3) * t) * 0.12;
        }
      }

      final double sampleVal = (osc * env * 0.5).clamp(-1.0, 1.0);
      buffer.setInt16(
        44 + currentSample * 2,
        (sampleVal * 32767).round(),
        Endian.little,
      );
      currentSample++;
    }
  }

  return buffer.buffer.asUint8List();
}
