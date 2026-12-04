import '../models/models.dart';

/// Satu lagu di Listening History. Identitas = source + trackId; tidak pernah
/// ada dua entry untuk lagu yang sama.
class ListeningEntry {
  const ListeningEntry({
    required this.trackId,
    required this.source,
    required this.title,
    required this.artist,
    required this.album,
    required this.playCount,
    required this.lastPlayedAt,
  });

  final String trackId;
  final TrackSource source;
  final String title;
  final String artist;
  final String album;

  /// Jumlah sesi dengar valid (lihat [ListeningSessionTracker]).
  final int playCount;

  /// Waktu (UTC) sesi dengar valid terakhir tercatat.
  final DateTime lastPlayedAt;

  static String keyOf(TrackSource source, String trackId) =>
      '${source.name}:$trackId';

  String get key => keyOf(source, trackId);

  Map<String, dynamic> toJson() => {
        'trackId': trackId,
        'source': source.name,
        'title': title,
        'artist': artist,
        'album': album,
        'playCount': playCount,
        'lastPlayedAt': lastPlayedAt.millisecondsSinceEpoch,
      };

  factory ListeningEntry.fromJson(Map<String, dynamic> json) => ListeningEntry(
        trackId: json['trackId'] as String,
        source: json['source'] == 'streaming'
            ? TrackSource.streaming
            : TrackSource.local,
        title: json['title'] as String,
        artist: json['artist'] as String,
        album: (json['album'] as String?) ?? '',
        playCount: (json['playCount'] as int?) ?? 1,
        lastPlayedAt: DateTime.fromMillisecondsSinceEpoch(
          json['lastPlayedAt'] as int,
          isUtc: true,
        ),
      );
}

/// Menentukan kapan sebuah sesi dengar dianggap valid. Murni logika (tanpa
/// Riverpod/just_audio) supaya mudah diuji.
///
/// Satu sesi = satu permintaan playback (token dari AudioController). Repeat
/// one, skip, dan replay lagu yang sama semuanya membuka sesi baru.
///
/// Sesi valid jika waktu dengar nyata mencapai yang lebih dulu antara 30 detik
/// atau 50% durasi lagu. Waktu dengar dihitung dari pergerakan posisi saat
/// `playing`, jadi seek jauh, jeda, dan error tidak dihitung. Setiap sesi
/// paling banyak memanggil [onValidPlay] satu kali.
class ListeningSessionTracker {
  ListeningSessionTracker({required this.onValidPlay});

  final void Function(Track track) onValidPlay;

  static const Duration minListen = Duration(seconds: 30);
  static const double minFraction = 0.5;

  /// Sesi baru baru dianggap benar-benar mulai setelah posisi terbaca di
  /// awal lagu. Ini mencegah sisa audio lagu sebelumnya (saat URL streaming
  /// masih di-resolve) dihitung untuk lagu yang baru dipilih.
  static const Duration startWindow = Duration(seconds: 2);

  /// Loncatan posisi lebih besar dari ini dianggap seek, bukan waktu dengar.
  static const Duration maxStep = Duration(seconds: 2);

  int? _session;
  Track? _track;
  bool _started = false;
  bool _counted = false;
  Duration _listened = Duration.zero;
  Duration? _lastPosition;

  /// Ambang untuk lagu berdurasi [duration]: yang lebih kecil antara 30 detik
  /// dan 50% durasi. Durasi tidak diketahui memakai 30 detik saja.
  static Duration thresholdFor(Duration duration) {
    if (duration <= Duration.zero) return minListen;
    final half = duration * minFraction;
    return half < minListen ? half : minListen;
  }

  /// Dipanggil setiap ada perubahan playback. [session] berubah setiap kali
  /// ada permintaan playback baru atau stop.
  void update({
    required int session,
    required Track? track,
    required Duration position,
    required Duration duration,
    required bool playing,
    required bool hasError,
  }) {
    if (session != _session) {
      _session = session;
      _track = track;
      _started = false;
      _counted = false;
      _listened = Duration.zero;
      _lastPosition = null;
    }
    final current = _track;
    if (current == null || _counted) return;
    if (hasError || !playing) {
      _lastPosition = position;
      return;
    }
    if (!_started) {
      if (position <= startWindow) {
        _started = true;
        _lastPosition = position;
      }
      return;
    }
    final last = _lastPosition;
    _lastPosition = position;
    if (last != null) {
      final step = position - last;
      if (step > Duration.zero && step <= maxStep) _listened += step;
    }
    if (_listened >= thresholdFor(duration)) {
      _counted = true;
      onValidPlay(current);
    }
  }
}
