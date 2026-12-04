/// Where a track comes from. Library treats both as one collection.
enum TrackSource { local, streaming }

class Track {
  final String id;
  final String title;
  final String artist;
  final String album;
  final Duration duration;
  final TrackSource source;
  final String? artworkUrl;

  /// Absolute path for local tracks (set by the local scanner in PHASE 03).
  final String? filePath;

  /// Stream URL for streaming tracks (set by the catalog API in PHASE 04).
  final String? streamUrl;
  final bool isFavorite;
  final bool isDownloaded;

  const Track({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    required this.duration,
    required this.source,
    this.artworkUrl,
    this.filePath,
    this.streamUrl,
    this.isFavorite = false,
    this.isDownloaded = false,
  });

  Track copyWith({
    bool? isFavorite,
    bool? isDownloaded,
    String? filePath,
    String? streamUrl,
  }) =>
      Track(
        id: id,
        title: title,
        artist: artist,
        album: album,
        duration: duration,
        source: source,
        artworkUrl: artworkUrl,
        filePath: filePath ?? this.filePath,
        streamUrl: streamUrl ?? this.streamUrl,
        isFavorite: isFavorite ?? this.isFavorite,
        isDownloaded: isDownloaded ?? this.isDownloaded,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'artist': artist,
        'album': album,
        'durationMs': duration.inMilliseconds,
        'source': source.name,
        'artworkUrl': artworkUrl,
        'filePath': filePath,
        'streamUrl': streamUrl,
        'isFavorite': isFavorite,
        'isDownloaded': isDownloaded,
      };

  factory Track.fromJson(Map<String, dynamic> json) => Track(
        id: json['id'] as String,
        title: json['title'] as String,
        artist: json['artist'] as String,
        album: (json['album'] as String?) ?? 'Perangkat',
        duration: Duration(
          milliseconds: (json['durationMs'] as num?)?.toInt() ?? 0,
        ),
        source: json['source'] == 'streaming'
            ? TrackSource.streaming
            : TrackSource.local,
        artworkUrl: json['artworkUrl'] as String?,
        filePath: json['filePath'] as String?,
        streamUrl: json['streamUrl'] as String?,
        isFavorite: (json['isFavorite'] as bool?) ?? false,
        isDownloaded: (json['isDownloaded'] as bool?) ?? false,
      );
}

class Playlist {
  final String id;
  final String title;
  final String subtitle;
  final String? artworkUrl;
  final List<String> trackIds;

  /// Snapshot lagu per id, agar playlist tetap bisa menampilkan lagu yang
  /// tidak ada di library (mis. hasil pencarian Jelajah).
  final Map<String, Track> trackSnapshots;

  const Playlist({
    required this.id,
    required this.title,
    required this.subtitle,
    this.artworkUrl,
    this.trackIds = const [],
    this.trackSnapshots = const {},
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'subtitle': subtitle,
        if (artworkUrl != null) 'artworkUrl': artworkUrl,
        'trackIds': trackIds,
        'tracks': [for (final t in trackSnapshots.values) t.toJson()],
      };

  factory Playlist.fromJson(Map<String, dynamic> json) {
    final snapshots = <String, Track>{};
    final rawTracks = json['tracks'] ?? json['trackSnapshots'];
    if (rawTracks is List) {
      for (final item in rawTracks) {
        if (item is Map<String, dynamic>) {
          try {
            final t = Track.fromJson(item);
            snapshots[t.id] = t;
          } catch (_) {}
        }
      }
    } else if (rawTracks is Map) {
      for (final value in rawTracks.values) {
        if (value is Map<String, dynamic>) {
          try {
            final t = Track.fromJson(value);
            snapshots[t.id] = t;
          } catch (_) {}
        }
      }
    }
    return Playlist(
      id: json['id'] as String,
      title: json['title'] as String,
      subtitle: (json['subtitle'] as String?) ?? 'Daftar putar saya',
      artworkUrl: json['artworkUrl'] as String?,
      trackIds: [
        for (final e in (json['trackIds'] as List?) ?? const [])
          if (e is String) e,
      ],
      trackSnapshots: snapshots,
    );
  }
}

class Album {
  final String id;
  final String title;
  final String artist;
  final int year;
  final String? artworkUrl;

  const Album({
    required this.id,
    required this.title,
    required this.artist,
    required this.year,
    this.artworkUrl,
  });
}

class Artist {
  final String id;
  final String name;
  final String genre;
  final String? imageUrl;

  const Artist({
    required this.id,
    required this.name,
    required this.genre,
    this.imageUrl,
  });
}

class Genre {
  final String id;
  final String name;

  const Genre({required this.id, required this.name});
}

class Mood {
  final String id;
  final String name;
  final String hint;

  const Mood({required this.id, required this.name, required this.hint});
}
