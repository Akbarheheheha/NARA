import 'dart:convert';
import 'dart:io';

import '../../shared/widgets/artwork_tile.dart';
import '../models/models.dart';

/// A single timestamped lyric line parsed from LRC format.
class LyricLine {
  const LyricLine({required this.timestamp, required this.text});

  final Duration timestamp;
  final String text;
}

/// Result from `POST /v1/tracks/recognize`.
class RecognizeResult {
  const RecognizeResult({
    required this.matched,
    this.title,
    this.artist,
    this.score = 0,
    this.queryHashes = 0,
    this.offsetSec,
    this.elapsedSec = 0,
    this.track,
    this.message,
  });

  final bool matched;
  final String? title;
  final String? artist;
  final int score;
  final int queryHashes;
  final double? offsetSec;
  final double elapsedSec;
  final Track? track;
  final String? message;
}

/// Lyrics response from `GET /v1/tracks/{track_id}/lyrics`.
class LyricsData {
  const LyricsData({
    required this.trackId,
    required this.syncedLines,
    required this.plainLyrics,
    required this.instrumental,
    required this.source,
  });

  final String trackId;
  final List<LyricLine> syncedLines;
  final String? plainLyrics;
  final bool instrumental;
  final String source;

  bool get hasSynced => syncedLines.isNotEmpty;
  bool get hasPlain => plainLyrics != null && plainLyrics!.trim().isNotEmpty;
}

/// Client for the NARA music backend (`http://10.123.3.209:8000`).
abstract final class NaraApiClient {
  static const String baseUrl = 'http://10.123.3.209:8000';
  static const Duration _timeout = Duration(seconds: 8);
  static const Duration _chartTimeout = Duration(seconds: 18);
  static const Duration _streamCacheTtl = Duration(minutes: 15);

  static final Map<String, ({String url, DateTime expiresAt})> _streamCache =
      {};
  static final Map<String, Future<String?>> _inFlightStreams = {};

  static void invalidateStreamCache(String trackId) {
    _streamCache.remove(trackId);
  }

  /// Direct audio stream proxy endpoint on the NARA backend.
  static String audioStreamUrl(String trackId) =>
      '$baseUrl/v1/tracks/$trackId/audio';

  static Future<Map<String, dynamic>?> _getJson(
    String path, {
    Duration timeout = _timeout,
  }) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final uri = Uri.parse('$baseUrl$path');
      final req = await client.getUrl(uri).timeout(timeout);
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final res = await req.close().timeout(timeout);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return null;
      }
      final body = await res.transform(utf8.decoder).join().timeout(timeout);
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) return decoded;
      return null;
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }

  /// Checks whether the backend server is reachable.
  static Future<bool> checkHealth() async {
    final res = await _getJson('/health');
    return res?['status'] == 'ok';
  }

  /// Searches tracks from `GET /v1/search?q=...`.
  static Future<List<Track>> searchTracks(String query) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    final encoded = Uri.encodeQueryComponent(q);
    final data = await _getJson('/v1/search?q=$encoded');
    if (data == null) return const [];

    final rawTracks = data['tracks'];
    if (rawTracks is! List) return const [];

    final tracks = <Track>[];
    for (final item in rawTracks) {
      if (item is Map<String, dynamic>) {
        final track = _trackFromJson(item);
        if (track != null) tracks.add(track);
      }
    }
    return tracks;
  }

  /// Fetches initial Global chart catalog from `/v1/charts/tracks?country=ZZ`
  /// without falling back to unrelated search results.
  static Future<List<Track>> fetchInitialCatalog() async {
    var charts = await _getJson(
      '/v1/charts/tracks?country=ZZ',
      timeout: _chartTimeout,
    );
    charts ??= await Future<Map<String, dynamic>?>.delayed(
      const Duration(milliseconds: 400),
      () => _getJson('/v1/charts/tracks?country=ZZ', timeout: _chartTimeout),
    );
    if (charts != null && charts['items'] is List) {
      final seen = <String>{};
      final list = <Track>[];
      for (final item in charts['items'] as List) {
        if (item is Map<String, dynamic>) {
          final t = _trackFromJson(item);
          if (t != null && seen.add(t.id)) list.add(t);
        }
      }
      if (list.isNotEmpty) return list;
    }
    return const [];
  }

  /// Fetches current Indonesia Top 25 tracks from NARA backend YouTube Music
  /// charts (`/v1/charts/tracks?country=ID`) without locking in fallback dummy data.
  static Future<List<Track>> fetchIndonesiaTopTracks() async {
    var charts = await _getJson(
      '/v1/charts/tracks?country=ID',
      timeout: _chartTimeout,
    );
    charts ??= await Future<Map<String, dynamic>?>.delayed(
      const Duration(milliseconds: 400),
      () => _getJson('/v1/charts/tracks?country=ID', timeout: _chartTimeout),
    );
    if (charts != null && charts['items'] is List) {
      final seen = <String>{};
      final list = <Track>[];
      for (final item in charts['items'] as List) {
        if (item is Map<String, dynamic>) {
          final t = _trackFromJson(item);
          if (t != null && seen.add(t.id)) {
            list.add(t);
          }
        }
      }
      if (list.isNotEmpty) return list;
    }
    return const [];
  }

  /// Parses `https://itunes.apple.com/id/rss/topsongs/limit=25/json` entries.
  static List<Track> parseItunesTopSongs(Map<String, dynamic>? data) {
    final feed = data?['feed'];
    if (feed is! Map<String, dynamic>) return const [];
    final entries = feed['entry'];
    if (entries is! List) return const [];

    final seen = <String>{};
    final tracks = <Track>[];
    for (final raw in entries) {
      if (raw is! Map<String, dynamic>) continue;
      final idObj = raw['id'];
      final attrs = idObj is Map ? idObj['attributes'] : null;
      final rawId = attrs is Map ? attrs['im:id']?.toString() : null;
      final titleObj = raw['im:name'];
      final title = titleObj is Map ? titleObj['label']?.toString() : null;
      if (rawId == null || rawId.isEmpty || title == null || title.isEmpty) {
        continue;
      }

      final id = 'itunes:$rawId';
      if (!seen.add(id)) continue;

      final artistObj = raw['im:artist'];
      final artist =
          (artistObj is Map ? artistObj['label']?.toString() : null) ??
              'Artis Tidak Diketahui';
      final collObj = raw['im:collection'];
      final collNameObj = collObj is Map ? collObj['im:name'] : null;
      final album =
          (collNameObj is Map ? collNameObj['label']?.toString() : null) ??
              'Single';

      String? coverUrl;
      final images = raw['im:image'];
      if (images is List && images.isNotEmpty) {
        final last = images.last;
        if (last is Map) {
          coverUrl = upgradeArtworkUrl(last['label']?.toString());
        }
      }

      tracks.add(
        Track(
          id: id,
          title: title,
          artist: artist,
          album: album,
          duration: Duration.zero,
          source: TrackSource.streaming,
          artworkUrl: coverUrl,
        ),
      );
    }
    return tracks;
  }

  /// Fetches "Rilis Terbaru" albums from `/v1/charts/albums`, falling back to
  /// `/v1/search?filter=albums` if the chart endpoint is empty or unavailable.
  static Future<List<Album>> fetchNewReleases() async {
    final charts = await _getJson('/v1/charts/albums');
    final chartAlbums = parseAlbumsResponse(charts, listKey: 'items');
    if (chartAlbums.isNotEmpty) return chartAlbums;

    final encoded = Uri.encodeQueryComponent('pop indonesia');
    final searched = await _getJson('/v1/search?q=$encoded&filter=albums&limit=12');
    return parseAlbumsResponse(searched, listKey: 'albums');
  }

  /// Fetches chart artists from `/v1/charts/artists`.
  static Future<List<Artist>> fetchChartArtists({String? country}) async {
    final suffix = country == null
        ? ''
        : '?country=${Uri.encodeQueryComponent(country)}';
    final data = await _getJson('/v1/charts/artists$suffix');
    return parseArtistsResponse(data, listKey: 'items');
  }

  /// Searches artists from `GET /v1/search?q=...&filter=artists`.
  static Future<List<Artist>> searchArtists(String query) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    final encoded = Uri.encodeQueryComponent(q);
    final data = await _getJson('/v1/search?q=$encoded&filter=artists&limit=12');
    return parseArtistsResponse(data, listKey: 'artists');
  }

  /// Searches albums from `GET /v1/search?q=...&filter=albums`.
  static Future<List<Album>> searchAlbums(String query) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    final encoded = Uri.encodeQueryComponent(q);
    final data = await _getJson('/v1/search?q=$encoded&filter=albums&limit=12');
    return parseAlbumsResponse(data, listKey: 'albums');
  }

  /// Parses an artist list from a decoded backend JSON payload.
  static List<Artist> parseArtistsResponse(
    Map<String, dynamic>? data, {
    String listKey = 'items',
  }) {
    final raw = data?[listKey];
    if (raw is! List) return const [];
    final artists = <Artist>[];
    for (final item in raw) {
      if (item is Map<String, dynamic>) {
        final artist = _artistFromJson(item);
        if (artist != null) artists.add(artist);
      }
    }
    return artists;
  }

  /// Fetches playable tracks for [artist] from `/v1/search`, preferring
  /// tracks matching [artist.name] and falling back to [localFallback].
  static Future<List<Track>> fetchArtistTracks(
    Artist artist, {
    List<Track> localFallback = const [],
    Future<List<Track>> Function(String query)? search,
  }) async {
    final target = artist.name.trim().toLowerCase();
    final localMatch = [
      for (final t in localFallback)
        if (t.artist.trim().toLowerCase().contains(target)) t,
    ];

    final searchFn = search ?? searchTracks;
    final remote = await searchFn(artist.name);
    if (remote.isEmpty) return localMatch;

    final byArtist = [
      for (final t in remote)
        if (t.artist.trim().toLowerCase().contains(target)) t,
    ];
    if (byArtist.isNotEmpty) return byArtist;
    return remote.take(10).toList();
  }

  /// Parses an album list from a decoded backend JSON payload.
  static List<Album> parseAlbumsResponse(
    Map<String, dynamic>? data, {
    String listKey = 'items',
  }) {
    final raw = data?[listKey];
    if (raw is! List) return const [];
    final albums = <Album>[];
    for (final item in raw) {
      if (item is Map<String, dynamic>) {
        final album = _albumFromJson(item);
        if (album != null) albums.add(album);
      }
    }
    return albums;
  }

  /// Fetches playable tracks for [album] from `/v1/search?filter=songs`,
  /// preferring exact album-title matches, then artist matches, then [localFallback].
  static Future<List<Track>> fetchAlbumTracks(
    Album album, {
    List<Track> localFallback = const [],
    Future<List<Track>> Function(String query)? search,
  }) async {
    final targetAlbum = album.title.trim().toLowerCase();
    final targetArtist = album.artist.trim().toLowerCase();

    final localAlbumMatch = [
      for (final t in localFallback)
        if (t.album.trim().toLowerCase() == targetAlbum) t,
    ];
    if (localAlbumMatch.isNotEmpty) return localAlbumMatch;

    final searchFn = search ?? searchTracks;
    final query = '${album.title} ${album.artist}'.trim();
    final remote = await searchFn(query);
    if (remote.isEmpty) return const [];

    final exactAlbum = [
      for (final t in remote)
        if (t.album.trim().toLowerCase() == targetAlbum ||
            t.album.trim().toLowerCase().contains(targetAlbum))
          t,
    ];
    if (exactAlbum.isNotEmpty) return exactAlbum;

    if (targetArtist.isNotEmpty) {
      final byArtist = [
        for (final t in remote)
          if (t.artist.trim().toLowerCase().contains(targetArtist)) t,
      ];
      if (byArtist.isNotEmpty) return byArtist;
    }

    return remote.take(10).toList();
  }

  /// Resolves a playable YouTube track for a given [title] and [artist]
  /// via `GET /v1/tracks/resolve`.
  static Future<Track?> resolveTrackByMetadata({
    required String title,
    String artist = '',
  }) async {
    final t = title.trim();
    if (t.isEmpty) return null;
    final params = <String, String>{'title': t};
    final a = artist.trim();
    if (a.isNotEmpty) params['artist'] = a;
    final query = Uri(queryParameters: params).query;
    final data = await _getJson('/v1/tracks/resolve?$query');
    if (data == null) return null;
    return _trackFromJson(data);
  }

  /// Resolves a playable audio URL via `GET /v1/tracks/{id}/stream` once
  /// so ExoPlayer does not spam `/audio` 8x when `yt-dlp` returns 502.
  /// For non-YouTube chart tracks (e.g. `dz:...`) or when direct `/stream`
  /// fails, resolves the playable YouTube track via `/v1/tracks/resolve`
  /// using [title] and [artist] first.
  static Future<String?> resolvePlayableAudioUrl(
    String trackId, {
    String? title,
    String? artist,
    bool forceRefresh = false,
  }) async {
    if (trackId.isEmpty) return null;

    if (forceRefresh) {
      _streamCache.remove(trackId);
    } else {
      final cached = _streamCache[trackId];
      if (cached != null && DateTime.now().isBefore(cached.expiresAt)) {
        return cached.url;
      }

      final existing = _inFlightStreams[trackId];
      if (existing != null) return existing;
    }

    final future = _resolvePlayableAudioUrlUncached(
      trackId,
      title: title,
      artist: artist,
      forceRefresh: forceRefresh,
    );
    _inFlightStreams[trackId] = future;
    try {
      final url = await future;
      if (url != null) {
        _streamCache[trackId] = (
          url: url,
          expiresAt: DateTime.now().add(_streamCacheTtl),
        );
      }
      return url;
    } finally {
      _inFlightStreams.remove(trackId);
    }
  }

  static Future<String?> _resolvePlayableAudioUrlUncached(
    String trackId, {
    String? title,
    String? artist,
    bool forceRefresh = false,
  }) async {
    Future<String?> fetchStream(String id) async {
      final suffix = forceRefresh ? '?refresh=true' : '';
      final data = await _getJson(
        '/v1/tracks/${Uri.encodeComponent(id)}/stream$suffix',
      );
      if (data == null) return null;
      final proxy = data['proxy_url']?.toString();
      if (proxy != null && proxy.isNotEmpty) return proxy;
      final direct = data['stream_url']?.toString();
      if (direct != null && direct.isNotEmpty) return direct;
      return null;
    }

    final isExternalChartId =
        trackId.startsWith('dz:') || trackId.startsWith('itunes:');
    if (!isExternalChartId) {
      final directUrl = await fetchStream(trackId);
      if (directUrl != null) return directUrl;
    }

    if (title != null && title.trim().isNotEmpty) {
      final resolved = await resolveTrackByMetadata(
        title: title,
        artist: artist ?? '',
      );
      if (resolved != null && resolved.id != trackId) {
        return fetchStream(resolved.id);
      }
    }

    return null;
  }

  /// Fetches synced / plain lyrics from `GET /v1/tracks/{track_id}/lyrics`.
  ///
  /// [title]/[artist]/[duration] dikirim ke backend (`title`, `artist`,
  /// `duration_sec`) supaya pencocokan lirik dilakukan di sisi server.
  static Future<LyricsData?> fetchLyrics(
    String trackId, {
    String? title,
    String? artist,
    Duration? duration,
  }) async {
    if (trackId.isEmpty) return null;

    final query = <String, String>{};
    final t = title?.trim() ?? '';
    final a = artist?.trim() ?? '';
    if (t.isNotEmpty) query['title'] = t;
    if (a.isNotEmpty) query['artist'] = a;
    final sec = duration?.inSeconds ?? 0;
    if (sec > 0) query['duration_sec'] = '$sec';
    final qs = query.isEmpty ? '' : '?${Uri(queryParameters: query).query}';

    final data = await _getJson(
      '/v1/tracks/${Uri.encodeComponent(trackId)}/lyrics$qs',
    );
    if (data == null) return null;

    final syncedRaw = data['synced_lyrics']?.toString();
    final plainRaw = data['plain_lyrics']?.toString();
    return LyricsData(
      trackId: trackId,
      syncedLines: syncedRaw == null ? const [] : parseLrc(syncedRaw),
      plainLyrics: plainRaw,
      instrumental: data['instrumental'] == true,
      source: data['source']?.toString() ?? 'lrclib',
    );
  }

  static final RegExp _lrcOffsetRegex =
      RegExp(r'^\[offset:\s*([+-]?\d+)\s*\]$', caseSensitive: false);
  // Timestamp di awal baris; boleh lebih dari satu: [00:12.00][01:30.00]teks
  static final RegExp _lrcLeadingTimeRegex =
      RegExp(r'^\s*\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]');
  // Tag per-kata (enhanced LRC): <00:12.30>
  static final RegExp _lrcWordTagRegex =
      RegExp(r'<\d{1,3}:\d{2}(?:[.:]\d{1,3})?>');

  /// Parses LRC formatted synced lyrics, applying any `[offset:+/-ms]` tag.
  static List<LyricLine> parseLrc(String raw) {
    var offsetMs = 0;
    final parsed = <({Duration rawTime, String text})>[];
    for (final rawLine in raw.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      final offsetMatch = _lrcOffsetRegex.firstMatch(line);
      if (offsetMatch != null) {
        offsetMs = int.tryParse(offsetMatch.group(1) ?? '0') ?? 0;
        continue;
      }
      final times = <Duration>[];
      var rest = line;
      while (true) {
        final m = _lrcLeadingTimeRegex.firstMatch(rest);
        if (m == null) break;
        final min = int.tryParse(m.group(1) ?? '0') ?? 0;
        final sec = int.tryParse(m.group(2) ?? '0') ?? 0;
        final fracStr = m.group(3) ?? '';
        final frac = int.tryParse(fracStr) ?? 0;
        final ms = switch (fracStr.length) {
          0 => 0,
          1 => frac * 100,
          2 => frac * 10,
          _ => frac,
        };
        times.add(Duration(minutes: min, seconds: sec, milliseconds: ms));
        rest = rest.substring(m.end);
      }
      if (times.isEmpty) continue;
      final text = rest.replaceAll(_lrcWordTagRegex, '').trim();
      if (text.isEmpty) continue;
      for (final t in times) {
        parsed.add((rawTime: t, text: text));
      }
    }
    final shift = Duration(milliseconds: offsetMs);
    final lines = [
      for (final item in parsed)
        LyricLine(
          timestamp: item.rawTime - shift < Duration.zero
              ? Duration.zero
              : item.rawTime - shift,
          text: item.text,
        ),
    ];
    // Urutkan (stabil) supaya highlight tidak loncat kalau sumbernya acak.
    final indexed = [
      for (var i = 0; i < lines.length; i++) (i: i, line: lines[i]),
    ];
    indexed.sort((a, b) {
      final c = a.line.timestamp.compareTo(b.line.timestamp);
      return c != 0 ? c : a.i.compareTo(b.i);
    });
    return [for (final e in indexed) e.line];
  }

  static Track? _trackFromJson(Map<String, dynamic> json) {
    final id = json['id']?.toString();
    final title = json['title']?.toString();
    if (id == null || id.isEmpty || title == null || title.isEmpty) {
      return null;
    }

    final artist = json['artist']?.toString() ?? 'Artis Tidak Diketahui';
    final album = json['album']?.toString() ?? 'Single';
    final durationMs = (json['duration_ms'] as num?)?.toInt() ?? 0;
    final coverUrl = upgradeArtworkUrl(json['cover_url']?.toString());

    return Track(
      id: id,
      title: title,
      artist: artist,
      album: album,
      duration: Duration(milliseconds: durationMs),
      source: TrackSource.streaming,
      artworkUrl: coverUrl,
      streamUrl: audioStreamUrl(id),
    );
  }

  /// Fetches related/radio tracks for a YouTube [trackId] from
  /// `GET /v1/tracks/{track_id}/related`.
  static Future<List<Track>> fetchRelatedTracks(
    String trackId, {
    int limit = 20,
  }) async {
    if (trackId.isEmpty ||
        trackId.startsWith('dz:') ||
        trackId.startsWith('itunes:')) {
      return const [];
    }
    final data = await _getJson('/v1/tracks/$trackId/related?limit=$limit');
    final raw = data?['items'];
    if (raw is! List) return const [];
    final tracks = <Track>[];
    for (final item in raw) {
      if (item is Map<String, dynamic>) {
        final t = _trackFromJson(item);
        if (t != null) tracks.add(t);
      }
    }
    return tracks;
  }

  static Album? _albumFromJson(Map<String, dynamic> json) {
    final id = json['id']?.toString();
    final title = json['title']?.toString();
    if (id == null || id.isEmpty || title == null || title.isEmpty) {
      return null;
    }

    final artist = json['artist']?.toString() ?? 'Artis Tidak Diketahui';
    final rawYear = json['year'];
    final year = rawYear is num
        ? rawYear.toInt()
        : int.tryParse(rawYear?.toString() ?? '') ?? 0;
    final coverUrl = upgradeArtworkUrl(json['cover_url']?.toString());

    return Album(
      id: id,
      title: title,
      artist: artist,
      year: year,
      artworkUrl: coverUrl,
    );
  }

  static Artist? _artistFromJson(Map<String, dynamic> json) {
    final id = json['id']?.toString();
    final name = json['name']?.toString();
    if (id == null || id.isEmpty || name == null || name.isEmpty) {
      return null;
    }

    final genre = json['genre']?.toString();
    final coverUrl = upgradeArtworkUrl(
      json['cover_url']?.toString() ?? json['image_url']?.toString(),
    );

    return Artist(
      id: id,
      name: name,
      genre: (genre != null && genre.trim().isNotEmpty) ? genre : 'Artis',
      imageUrl: coverUrl,
    );
  }

  /// Uploads a recorded WAV file to `POST /v1/tracks/recognize`.
  static Future<RecognizeResult?> recognizeAudio(File wavFile) async {
    if (!await wavFile.exists()) return null;
    final bytes = await wavFile.readAsBytes();
    if (bytes.isEmpty) return null;

    final boundary = '----naraAudioBoundary${DateTime.now().microsecondsSinceEpoch}';
    final header = utf8.encode(
      '--$boundary\r\n'
      'Content-Disposition: form-data; name="audio"; filename="recording.wav"\r\n'
      'Content-Type: audio/wav\r\n\r\n',
    );
    final footer = utf8.encode('\r\n--$boundary--\r\n');

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final uri = Uri.parse('$baseUrl/v1/tracks/recognize');
      final req = await client.postUrl(uri).timeout(const Duration(seconds: 20));
      req.headers.set(
        HttpHeaders.contentTypeHeader,
        'multipart/form-data; boundary=$boundary',
      );
      req.contentLength = header.length + bytes.length + footer.length;
      req.add(header);
      req.add(bytes);
      req.add(footer);

      final res = await req.close().timeout(const Duration(seconds: 25));
      final body = await res.transform(utf8.decoder).join().timeout(
            const Duration(seconds: 10),
          );
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return RecognizeResult(
          matched: false,
          message: 'Server mengembalikan status ${res.statusCode}.',
        );
      }
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) return null;

      Track? resolvedTrack;
      final rawTrack = decoded['track'];
      if (rawTrack is Map<String, dynamic>) {
        resolvedTrack = _trackFromJson(rawTrack);
      }

      return RecognizeResult(
        matched: decoded['matched'] == true,
        title: decoded['title']?.toString(),
        artist: decoded['artist']?.toString(),
        score: (decoded['score'] as num?)?.toInt() ?? 0,
        queryHashes: (decoded['query_hashes'] as num?)?.toInt() ?? 0,
        offsetSec: (decoded['offset_sec'] as num?)?.toDouble(),
        elapsedSec: (decoded['elapsed_sec'] as num?)?.toDouble() ?? 0,
        track: resolvedTrack,
        message: decoded['message']?.toString(),
      );
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }
}
