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

/// Client for the NARA music backend (`http://10.123.3.23:8000`).
abstract final class NaraApiClient {
  static const String baseUrl = 'http://10.123.3.23:8000';
  static const Duration _timeout = Duration(seconds: 8);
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

  static Future<Map<String, dynamic>?> _getJson(String path) async {
    final client = HttpClient()..connectionTimeout = _timeout;
    try {
      final uri = Uri.parse('$baseUrl$path');
      final req = await client.getUrl(uri).timeout(_timeout);
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final res = await req.close().timeout(_timeout);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return null;
      }
      final body = await res.transform(utf8.decoder).join().timeout(_timeout);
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

  /// Fetches initial Global chart catalog from `/v1/charts/tracks?country=ZZ`,
  /// falling back to curated Indonesian search queries if unavailable.
  static Future<List<Track>> fetchInitialCatalog() async {
    final charts = await _getJson('/v1/charts/tracks?country=ZZ');
    if (charts != null && charts['items'] is List) {
      final list = <Track>[];
      for (final item in charts['items'] as List) {
        if (item is Map<String, dynamic>) {
          final t = _trackFromJson(item);
          if (t != null) list.add(t);
        }
      }
      if (list.isNotEmpty) return list;
    }

    // Fallback to live search catalog with clean music queries
    final primary = await searchTracks('tulus');
    if (primary.isNotEmpty) return primary;
    return searchTracks('pop indonesia');
  }

  /// Fetches current Indonesia Top 25 tracks from NARA backend YouTube Music
  /// charts (`/v1/charts/tracks?country=ID`), falling back to iTunes RSS and
  /// backend search if unavailable.
  static Future<List<Track>> fetchIndonesiaTopTracks() async {
    final charts = await _getJson('/v1/charts/tracks?country=ID');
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

    final itunes = await _getExternalJson(
      'https://itunes.apple.com/id/rss/topsongs/limit=25/json',
    );
    final parsed = parseItunesTopSongs(itunes);
    if (parsed.isNotEmpty) return parsed;

    final encoded = Uri.encodeQueryComponent('lagu indonesia terpopuler');
    final data = await _getJson('/v1/search?q=$encoded&filter=songs&limit=25');
    final rawTracks = data?['tracks'];
    if (rawTracks is! List) return const [];

    final seen = <String>{};
    final tracks = <Track>[];
    for (final item in rawTracks) {
      if (item is Map<String, dynamic>) {
        final track = _trackFromJson(item);
        if (track != null && seen.add(track.id)) {
          tracks.add(track);
        }
      }
    }
    return tracks;
  }

  static Future<Map<String, dynamic>?> _getExternalJson(String url) async {
    final client = HttpClient()..connectionTimeout = _timeout;
    try {
      final req = await client.getUrl(Uri.parse(url)).timeout(_timeout);
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final res = await req.close().timeout(_timeout);
      if (res.statusCode < 200 || res.statusCode >= 300) return null;
      final body = await res.transform(utf8.decoder).join().timeout(_timeout);
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) return decoded;
      return null;
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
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
  }) async {
    if (trackId.isEmpty) return null;

    final cached = _streamCache[trackId];
    if (cached != null && DateTime.now().isBefore(cached.expiresAt)) {
      return cached.url;
    }

    final existing = _inFlightStreams[trackId];
    if (existing != null) return existing;

    final future = _resolvePlayableAudioUrlUncached(
      trackId,
      title: title,
      artist: artist,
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
  }) async {
    Future<String?> fetchStream(String id) async {
      final data = await _getJson('/v1/tracks/${Uri.encodeComponent(id)}/stream');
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
  static Future<LyricsData?> fetchLyrics(String trackId) async {
    if (trackId.isEmpty) return null;
    final data = await _getJson('/v1/tracks/${Uri.encodeComponent(trackId)}/lyrics');
    if (data == null) return null;

    final syncedRaw = data['synced_lyrics']?.toString();
    final plainRaw = data['plain_lyrics']?.toString();
    final instrumental = data['instrumental'] == true;
    final source = data['source']?.toString() ?? 'lrclib';

    return LyricsData(
      trackId: trackId,
      syncedLines: syncedRaw == null ? const [] : parseLrc(syncedRaw),
      plainLyrics: plainRaw,
      instrumental: instrumental,
      source: source,
    );
  }

  static final RegExp _lrcLineRegex =
      RegExp(r'^\[(\d{2}):(\d{2})(?:\.(\d{2,3}))?\]\s*(.*)$');
  static final RegExp _lrcOffsetRegex =
      RegExp(r'^\[offset:\s*([+-]?\d+)\s*\]$', caseSensitive: false);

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
      final m = _lrcLineRegex.firstMatch(line);
      if (m == null) continue;
      final min = int.tryParse(m.group(1) ?? '0') ?? 0;
      final sec = int.tryParse(m.group(2) ?? '0') ?? 0;
      final fracStr = m.group(3) ?? '0';
      final ms = fracStr.length == 2
          ? (int.tryParse(fracStr) ?? 0) * 10
          : (int.tryParse(fracStr) ?? 0);
      final text = (m.group(4) ?? '').trim();
      if (text.isEmpty) continue;
      parsed.add((
        rawTime: Duration(minutes: min, seconds: sec, milliseconds: ms),
        text: text,
      ));
    }
    if (offsetMs == 0) {
      return [
        for (final item in parsed)
          LyricLine(timestamp: item.rawTime, text: item.text),
      ];
    }
    return [
      for (final item in parsed)
        LyricLine(
          timestamp: (item.rawTime - Duration(milliseconds: offsetMs)).isNegative
              ? Duration.zero
              : item.rawTime - Duration(milliseconds: offsetMs),
          text: item.text,
        ),
    ];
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
}
