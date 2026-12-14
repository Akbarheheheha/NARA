import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart' show EventChannel;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart' show ProcessingState;
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/api/connectivity_check.dart';
import '../../data/api/nara_api_client.dart';
import '../../data/audio/audio_controller.dart';
import '../../data/audio/local_music_scanner.dart';
import '../../data/downloads/download_manager.dart';
import '../../data/history/listening_history.dart';
import '../../data/mock/mock_data.dart';
import '../../data/models/models.dart';
import '../../data/recommendation/recommendation_engine.dart';
import '../theme/app_colors.dart';

/// SharedPreferences instance injected at startup (nullable in widget tests).
final sharedPrefsProvider = Provider<SharedPreferences?>((ref) => null);

/// Mode tampilan (Light Luxury Editorial sebagai default; mode Gelap tersedia di Profil).
class ThemeModeNotifier extends Notifier<ThemeMode> {
  static const _key = 'nara_theme_mode';

  @override
  ThemeMode build() {
    final prefs = ref.watch(sharedPrefsProvider);
    final saved = prefs?.getString(_key);
    final isDark = saved == 'dark';
    AppColors.setDark(isDark);
    return isDark ? ThemeMode.dark : ThemeMode.light;
  }

  void setMode(ThemeMode mode) {
    final isDark = mode == ThemeMode.dark;
    AppColors.setDark(isDark);
    state = isDark ? ThemeMode.dark : ThemeMode.light;
    ref.read(sharedPrefsProvider)?.setString(_key, isDark ? 'dark' : 'light');
  }

  void toggle() {
    setMode(state == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark);
  }
}

final themeModeProvider =
    NotifierProvider<ThemeModeNotifier, ThemeMode>(ThemeModeNotifier.new);

/// Custom app background image state (picked from gallery) + readability scrim opacity.
class AppBackgroundState {
  const AppBackgroundState({
    this.imagePath,
    this.overlayOpacity = 0.58,
  });

  final String? imagePath;
  final double overlayOpacity;

  bool get hasCustomBackground => imagePath != null && imagePath!.isNotEmpty;

  AppBackgroundState copyWith({
    String? imagePath,
    bool clearImage = false,
    double? overlayOpacity,
  }) {
    return AppBackgroundState(
      imagePath: clearImage ? null : (imagePath ?? this.imagePath),
      overlayOpacity: overlayOpacity ?? this.overlayOpacity,
    );
  }
}

class AppBackgroundNotifier extends Notifier<AppBackgroundState> {
  static const _pathKey = 'nara_custom_bg_path';
  static const _overlayKey = 'nara_custom_bg_overlay';

  @override
  AppBackgroundState build() {
    final prefs = ref.watch(sharedPrefsProvider);
    final savedPath = prefs?.getString(_pathKey);
    final overlay = (prefs?.getDouble(_overlayKey) ?? 0.58).clamp(0.40, 0.85);
    final validPath =
        (savedPath != null && savedPath.isNotEmpty && File(savedPath).existsSync())
            ? savedPath
            : null;
    return AppBackgroundState(imagePath: validPath, overlayOpacity: overlay);
  }

  /// Estimates average perceived luminance (0.0 dark .. 1.0 bright) on a 32x32 sample.
  Future<double?> _estimateImageLuminance(File imageFile) async {
    ui.Codec? codec;
    ui.Image? image;
    try {
      final bytes = await imageFile.readAsBytes();
      codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: 32,
        targetHeight: 32,
      );
      final frame = await codec.getNextFrame();
      image = frame.image;
      final byteData = await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      if (byteData == null || byteData.lengthInBytes < 4) return null;

      double totalLum = 0;
      final pixelCount = byteData.lengthInBytes ~/ 4;
      for (var i = 0; i < byteData.lengthInBytes; i += 4) {
        final r = byteData.getUint8(i) / 255.0;
        final g = byteData.getUint8(i + 1) / 255.0;
        final b = byteData.getUint8(i + 2) / 255.0;
        totalLum += 0.299 * r + 0.587 * g + 0.114 * b;
      }
      return pixelCount > 0 ? totalLum / pixelCount : null;
    } catch (_) {
      return null;
    } finally {
      image?.dispose();
      codec?.dispose();
    }
  }

  Future<bool> pickFromGallery() async {
    final files = await FilePicker.pickFiles(
      type: FileType.image,
    );
    if (files.isEmpty) return false;
    final sourcePath = files.first.path;
    if (sourcePath == null || sourcePath.isEmpty) return false;

    final sourceFile = File(sourcePath);
    if (!await sourceFile.exists()) return false;

    final docsDir = await getApplicationDocumentsDirectory();
    final dotIdx = sourcePath.lastIndexOf('.');
    final ext = (dotIdx != -1 && dotIdx > sourcePath.lastIndexOf(Platform.pathSeparator))
        ? sourcePath.substring(dotIdx)
        : '.jpg';
    final destPath =
        '${docsDir.path}${Platform.pathSeparator}nara_bg_${DateTime.now().millisecondsSinceEpoch}$ext';
    await sourceFile.copy(destPath);

    final oldPath = state.imagePath;
    if (oldPath != null && oldPath != destPath && oldPath.startsWith(docsDir.path)) {
      try {
        final oldFile = File(oldPath);
        if (await oldFile.exists()) await oldFile.delete();
      } catch (_) {}
    }

    // Auto-switch Light/Dark appearance so text stays readable against the photo.
    final lum = await _estimateImageLuminance(File(destPath));
    if (lum != null) {
      ref.read(themeModeProvider.notifier).setMode(
            lum < 0.48 ? ThemeMode.dark : ThemeMode.light,
          );
    }

    ref.read(sharedPrefsProvider)?.setString(_pathKey, destPath);
    state = state.copyWith(imagePath: destPath);
    return true;
  }

  void setOverlayOpacity(double value) {
    final clamped = value.clamp(0.40, 0.85);
    ref.read(sharedPrefsProvider)?.setDouble(_overlayKey, clamped);
    state = state.copyWith(overlayOpacity: clamped);
  }

  Future<void> reset() async {
    final oldPath = state.imagePath;
    if (oldPath != null && oldPath.isNotEmpty) {
      try {
        final docsDir = await getApplicationDocumentsDirectory();
        if (oldPath.startsWith(docsDir.path)) {
          final oldFile = File(oldPath);
          if (await oldFile.exists()) await oldFile.delete();
        }
      } catch (_) {}
    }
    ref.read(sharedPrefsProvider)?.remove(_pathKey);
    state = state.copyWith(clearImage: true);
  }
}

final appBackgroundProvider =
    NotifierProvider<AppBackgroundNotifier, AppBackgroundState>(
  AppBackgroundNotifier.new,
);

/// Map of trackId -> temporary demo WAV file path injected at startup.
final demoTrackPathsProvider =
    Provider<Map<String, String>>((ref) => const {});

/// Whether onboarding has been completed or skipped.
/// Persisted in SharedPreferences.
class OnboardingNotifier extends Notifier<bool> {
  static const _key = 'nara_onboarding_done';

  @override
  bool build() {
    final prefs = ref.watch(sharedPrefsProvider);
    return prefs?.getBool(_key) ?? false;
  }

  void complete() {
    state = true;
    ref.read(sharedPrefsProvider)?.setBool(_key, true);
  }
}

final onboardingDoneProvider =
    NotifierProvider<OnboardingNotifier, bool>(OnboardingNotifier.new);

/// Nama artis yang dipilih di onboarding. Dipakai sebagai sinyal awal
/// rekomendasi sampai Listening History cukup. Persisted in SharedPreferences.
class OnboardingArtistsNotifier extends Notifier<List<String>> {
  static const _key = 'nara_onboarding_artists';

  @override
  List<String> build() {
    final prefs = ref.watch(sharedPrefsProvider);
    return prefs?.getStringList(_key) ?? const [];
  }

  void save(Iterable<String> names) {
    final next = [
      for (final n in names)
        if (n.trim().isNotEmpty) n.trim(),
    ];
    state = next;
    ref.read(sharedPrefsProvider)?.setStringList(_key, next);
  }
}

final onboardingArtistsProvider =
    NotifierProvider<OnboardingArtistsNotifier, List<String>>(
        OnboardingArtistsNotifier.new);

/// Artis yang di-follow user, terbaru di depan. Disimpan lengkap
/// (id, nama, genre, gambar) di SharedPreferences supaya tetap tampil
/// di Koleksi > Artis walau backend sedang offline.
class FollowedArtistsNotifier extends Notifier<List<Artist>> {
  static const _key = 'nara_followed_artists_v1';

  @override
  List<Artist> build() {
    final prefs = ref.watch(sharedPrefsProvider);
    final raw = prefs?.getStringList(_key);
    if (raw == null) return const [];
    final list = <Artist>[];
    for (final s in raw) {
      try {
        final m = jsonDecode(s) as Map<String, dynamic>;
        list.add(Artist(
          id: m['id'] as String,
          name: m['name'] as String,
          genre: (m['genre'] as String?) ?? '',
          imageUrl: m['imageUrl'] as String?,
        ));
      } catch (_) {
        // Lewati entri rusak.
      }
    }
    return list;
  }

  bool isFollowing(Artist a) =>
      state.any((e) => e.id == a.id || _same(e.name, a.name));

  static bool _same(String a, String b) =>
      a.trim().toLowerCase() == b.trim().toLowerCase();

  void toggle(Artist a) {
    final next = isFollowing(a)
        ? [
            for (final e in state)
              if (!(e.id == a.id || _same(e.name, a.name))) e,
          ]
        : [a, ...state];
    state = next;
    ref.read(sharedPrefsProvider)?.setStringList(_key, [
      for (final e in next)
        jsonEncode({
          'id': e.id,
          'name': e.name,
          'genre': e.genre,
          'imageUrl': e.imageUrl,
        }),
    ]);
  }
}

final followedArtistsProvider =
    NotifierProvider<FollowedArtistsNotifier, List<Artist>>(
        FollowedArtistsNotifier.new);

/// Album yang disimpan user, terbaru di depan. Disimpan lengkap di
/// SharedPreferences supaya tetap tampil di Koleksi > Album saat offline.
class SavedAlbumsNotifier extends Notifier<List<Album>> {
  static const _key = 'nara_saved_albums_v1';

  @override
  List<Album> build() {
    final prefs = ref.watch(sharedPrefsProvider);
    final raw = prefs?.getStringList(_key);
    if (raw == null) return const [];
    final list = <Album>[];
    for (final s in raw) {
      try {
        final m = jsonDecode(s) as Map<String, dynamic>;
        list.add(Album(
          id: m['id'] as String,
          title: m['title'] as String,
          artist: (m['artist'] as String?) ?? '',
          year: (m['year'] as num?)?.toInt() ?? 0,
          artworkUrl: m['artworkUrl'] as String?,
        ));
      } catch (_) {
        // Lewati entri rusak.
      }
    }
    return list;
  }

  static bool _same(Album a, Album b) =>
      a.id == b.id ||
      (a.title.trim().toLowerCase() == b.title.trim().toLowerCase() &&
          a.artist.trim().toLowerCase() == b.artist.trim().toLowerCase());

  bool isSaved(Album a) => state.any((e) => _same(e, a));

  void toggle(Album a) {
    final next = isSaved(a)
        ? [
            for (final e in state)
              if (!_same(e, a)) e,
          ]
        : [a, ...state];
    state = next;
    ref.read(sharedPrefsProvider)?.setStringList(_key, [
      for (final e in next)
        jsonEncode({
          'id': e.id,
          'title': e.title,
          'artist': e.artist,
          'year': e.year,
          'artworkUrl': e.artworkUrl,
        }),
    ]);
  }
}

final savedAlbumsProvider =
    NotifierProvider<SavedAlbumsNotifier, List<Album>>(
        SavedAlbumsNotifier.new);

class DownloadsState {
  const DownloadsState({
    this.tracks = const [],
    this.downloadingIds = const {},
    this.progress = const {},
  });

  final List<Track> tracks;
  final Set<String> downloadingIds;
  final Map<String, double> progress;

  bool isDownloaded(String id) => tracks.any((t) => t.id == id);
  bool isDownloading(String id) => downloadingIds.contains(id);

  DownloadsState copyWith({
    List<Track>? tracks,
    Set<String>? downloadingIds,
    Map<String, double>? progress,
  }) => DownloadsState(
    tracks: tracks ?? this.tracks,
    downloadingIds: downloadingIds ?? this.downloadingIds,
    progress: progress ?? this.progress,
  );
}

/// Manages offline downloaded tracks persisted in `SharedPreferences` + app storage.
class DownloadsNotifier extends Notifier<DownloadsState> {
  static const _key = 'nara_downloaded_tracks_v1';

  @override
  DownloadsState build() {
    final prefs = ref.watch(sharedPrefsProvider);
    final decoded = DownloadManager.decodeTracks(prefs?.getString(_key));
    final existing = <Track>[];
    for (final t in decoded) {
      final path = t.filePath;
      if (path != null && File(path).existsSync()) {
        existing.add(t);
      }
    }
    return DownloadsState(tracks: existing);
  }

  Future<bool> download(Track track) async {
    if (state.isDownloaded(track.id) || state.isDownloading(track.id)) {
      return state.isDownloaded(track.id);
    }

    state = state.copyWith(
      downloadingIds: {...state.downloadingIds, track.id},
      progress: {...state.progress, track.id: 0.0},
    );

    final saved = await DownloadManager.downloadTrack(
      track,
      onProgress: (p) {
        if (!ref.mounted) return;
        state = state.copyWith(progress: {...state.progress, track.id: p});
      },
    );

    if (!ref.mounted) return saved != null;

    final nextDownloading = Set<String>.from(state.downloadingIds)
      ..remove(track.id);
    final nextProgress = Map<String, double>.from(state.progress)
      ..remove(track.id);

    if (saved == null) {
      state = state.copyWith(
        downloadingIds: nextDownloading,
        progress: nextProgress,
      );
      return false;
    }

    final nextTracks = [
      saved,
      for (final t in state.tracks)
        if (t.id != saved.id) t,
    ];
    state = DownloadsState(
      tracks: nextTracks,
      downloadingIds: nextDownloading,
      progress: nextProgress,
    );
    await _persist();
    return true;
  }

  void cancel(String trackId) {
    if (!state.isDownloading(trackId)) return;
    DownloadManager.cancelDownload(trackId);
    final nextDownloading = Set<String>.from(state.downloadingIds)
      ..remove(trackId);
    final nextProgress = Map<String, double>.from(state.progress)
      ..remove(trackId);
    state = state.copyWith(
      downloadingIds: nextDownloading,
      progress: nextProgress,
    );
  }

  Future<void> remove(String trackId) async {
    final target = state.tracks.where((t) => t.id == trackId).firstOrNull;
    if (target == null) return;
    await DownloadManager.deleteLocalFile(target.filePath);
    if (!ref.mounted) return;
    state = state.copyWith(
      tracks: [
        for (final t in state.tracks)
          if (t.id != trackId) t,
      ],
    );
    await _persist();
  }

  Future<void> _persist() async {
    await ref
        .read(sharedPrefsProvider)
        ?.setString(_key, DownloadManager.encodeTracks(state.tracks));
  }
}

final downloadsProvider =
    NotifierProvider<DownloadsNotifier, DownloadsState>(DownloadsNotifier.new);

final downloadedTracksProvider = Provider<List<Track>>((ref) {
  final favs = ref.watch(favoritesProvider);
  final dl = ref.watch(downloadsProvider);
  return [
    for (final t in dl.tracks)
      t.copyWith(isFavorite: favs.contains(t.id), isDownloaded: true),
  ];
});

/// Riwayat pencarian di Jelajah, terbaru di depan. Persisted in
/// SharedPreferences.
class SearchHistoryNotifier extends Notifier<List<String>> {
  static const _key = 'nara_search_history';
  static const maxEntries = 50;

  @override
  List<String> build() {
    final prefs = ref.watch(sharedPrefsProvider);
    return prefs?.getStringList(_key) ?? const [];
  }

  void add(String query) {
    final q = query.trim();
    if (q.length < 2) return;
    final next = [
      q,
      for (final e in state)
        if (e.toLowerCase() != q.toLowerCase()) e,
    ].take(maxEntries).toList();
    state = next;
    _persist(next);
  }

  void remove(String query) {
    final next = [
      for (final e in state)
        if (e != query) e,
    ];
    state = next;
    _persist(next);
  }

  void clear() {
    state = const [];
    _persist(const []);
  }

  void _persist(List<String> list) {
    ref.read(sharedPrefsProvider)?.setStringList(_key, list);
  }
}

final searchHistoryProvider =
    NotifierProvider<SearchHistoryNotifier, List<String>>(
        SearchHistoryNotifier.new);

/// Persists full [Track] snapshots for favorited songs so tracks favorited from
/// Jelajah, Rilis Terbaru, Sesi Dengar, or Full Player still appear in
/// Koleksi -> Favorit even after restarting the app.
class FavoriteSnapshotsNotifier extends Notifier<Map<String, Track>> {
  static const _key = 'nara_favorite_tracks_v1';

  @override
  Map<String, Track> build() {
    final prefs = ref.watch(sharedPrefsProvider);
    final raw = prefs?.getStringList(_key);
    if (raw == null) return const {};
    final map = <String, Track>{};
    for (final item in raw) {
      try {
        final t = Track.fromJson(jsonDecode(item) as Map<String, dynamic>);
        map[t.id] = t;
      } catch (_) {
        // Ignore corrupted entry
      }
    }
    return map;
  }

  void put(Track track) {
    final next = {...state, track.id: track.copyWith(isFavorite: true)};
    state = next;
    _persist(next);
  }

  void remove(String id) {
    if (!state.containsKey(id)) return;
    final next = {...state}..remove(id);
    state = next;
    _persist(next);
  }

  void _persist(Map<String, Track> map) {
    ref.read(sharedPrefsProvider)?.setStringList(
          _key,
          [for (final t in map.values) jsonEncode(t.toJson())],
        );
  }
}

final favoriteSnapshotsProvider =
    NotifierProvider<FavoriteSnapshotsNotifier, Map<String, Track>>(
        FavoriteSnapshotsNotifier.new);

/// Ids of favorite tracks. Seeded from mock data and persisted.
class FavoritesNotifier extends Notifier<Set<String>> {
  static const _key = 'nara_favorites';

  @override
  Set<String> build() {
    final prefs = ref.watch(sharedPrefsProvider);
    final saved = prefs?.getStringList(_key);
    if (saved != null) return saved.toSet();
    return {for (final t in MockData.tracks) if (t.isFavorite) t.id};
  }

  Track? _findKnownTrack(String id) {
    for (final t in ref.read(tracksProvider)) {
      if (t.id == id) return t;
    }
    for (final t in ref.read(recentlyPlayedProvider)) {
      if (t.id == id) return t;
    }
    final current = ref.read(playerProvider).current;
    if (current?.id == id) return current;
    return null;
  }

  void toggle(String id, {Track? track}) {
    final Set<String> next;
    if (state.contains(id)) {
      next = {...state}..remove(id);
      ref.read(favoriteSnapshotsProvider.notifier).remove(id);
    } else {
      // Prepend newest favorite so favoriteTracksProvider is ordered newest -> oldest.
      next = {id, ...state};
      final snapshot = track ?? _findKnownTrack(id);
      if (snapshot != null) {
        ref.read(favoriteSnapshotsProvider.notifier).put(snapshot);
      }
    }
    state = next;
    ref.read(sharedPrefsProvider)?.setStringList(_key, next.toList());
  }
}

final favoritesProvider =
    NotifierProvider<FavoritesNotifier, Set<String>>(FavoritesNotifier.new);

/// All favorited tracks resolved from live library, recent history, or saved snapshots.
final favoriteTracksProvider = Provider<List<Track>>((ref) {
  final favIds = ref.watch(favoritesProvider);
  if (favIds.isEmpty) return const [];

  final library = ref.watch(tracksProvider);
  final recent = ref.watch(recentlyPlayedProvider);
  final snapshots = ref.watch(favoriteSnapshotsProvider);

  final byId = <String, Track>{
    for (final t in snapshots.values) t.id: t,
    for (final t in recent) t.id: t,
    for (final t in library) t.id: t,
  };

  return [
    for (final id in favIds)
      if (byId[id] != null) byId[id]!.copyWith(isFavorite: true),
  ];
});

/// User-imported and auto-scanned local audio tracks from device storage.
class ImportedTracksNotifier extends Notifier<List<Track>> {
  static const _key = 'nara_imported_tracks';

  @override
  List<Track> build() {
    final prefs = ref.watch(sharedPrefsProvider);
    final raw = prefs?.getStringList(_key);
    final list = <Track>[];
    if (raw != null) {
      for (final item in raw) {
        try {
          list.add(Track.fromJson(jsonDecode(item) as Map<String, dynamic>));
        } catch (_) {}
      }
    }
    return list;
  }

  /// Automatically scans all audio files on the device (like BeeMusic)
  /// and merges them into the library without duplicates.
  /// Returns the number of newly discovered tracks.
  Future<int> scanDeviceMusic() async {
    final scanned = await LocalMusicScanner.scanDevice();
    if (scanned.isEmpty) return 0;

    final existingPaths = {
      for (final t in state)
        if (t.filePath != null) t.filePath!,
    };

    final newlyFound = <Track>[
      for (final t in scanned)
        if (t.filePath != null && !existingPaths.contains(t.filePath)) t,
    ];

    // Also update metadata for already-scanned tracks while preserving extra manual imports
    final scannedByPath = {
      for (final t in scanned)
        if (t.filePath != null) t.filePath!: t,
    };

    final merged = <Track>[
      ...scanned,
      for (final old in state)
        if (old.filePath == null || !scannedByPath.containsKey(old.filePath))
          old,
    ];

    state = merged;
    _persist(merged);
    return newlyFound.length;
  }

  Future<Track?> pickAndImport() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['mp3', 'wav', 'm4a', 'aac', 'ogg', 'flac'],
    );
    if (files.isEmpty) return null;

    final added = <Track>[];
    for (var i = 0; i < files.length; i++) {
      final f = files[i];
      final path = f.path;
      if (path == null || path.isEmpty) continue;

      final rawName = f.name.replaceAll(RegExp(r'\.[^/.]+$'), '');
      String artist = 'Perangkat Lokal';
      String title = rawName;
      if (rawName.contains(' - ')) {
        final parts = rawName.split(' - ');
        artist = parts.first.trim();
        title = parts.sublist(1).join(' - ').trim();
      }

      added.add(
        Track(
          id: 'local-${DateTime.now().millisecondsSinceEpoch}-$i',
          title: title,
          artist: artist,
          album: 'Musik Lokal',
          duration: const Duration(minutes: 3, seconds: 30),
          source: TrackSource.local,
          filePath: path,
        ),
      );
    }

    if (added.isEmpty) return null;
    final next = [...added, ...state];
    state = next;
    _persist(next);
    return added.first;
  }

  void remove(String id) {
    final next = state.where((t) => t.id != id).toList();
    state = next;
    _persist(next);
  }

  void _persist(List<Track> list) {
    ref.read(sharedPrefsProvider)?.setStringList(
          _key,
          [for (final t in list) jsonEncode(t.toJson())],
        );
  }
}

final importedTracksProvider =
    NotifierProvider<ImportedTracksNotifier, List<Track>>(
        ImportedTracksNotifier.new);

/// True hanya jika perangkat terbukti tidak punya koneksi (backend NARA dan
/// internet sama-sama tidak terjangkau). Error API biasa tidak mengubahnya.
class OfflineNotifier extends Notifier<bool> {
  static const EventChannel _connectivityStream = EventChannel(
    'com.vibeplay.apk_musik/connectivity',
  );

  Future<bool>? _checking;
  StreamSubscription<dynamic>? _sub;

  @override
  bool build() {
    if (Platform.isAndroid && !Platform.environment.containsKey('FLUTTER_TEST')) {
      _sub?.cancel();
      _sub = _connectivityStream.receiveBroadcastStream().listen((event) {
        if (!ref.mounted) return;
        if (event == false) {
          state = true;
        } else if (event == true && state) {
          recheck();
        }
      }, onError: (_) {});
      ref.onDispose(() {
        _sub?.cancel();
        _sub = null;
      });
    }
    return false;
  }

  /// Memeriksa ulang koneksi. Pemanggilan bersamaan berbagi satu pemeriksaan.
  Future<bool> recheck() => _checking ??= _run();

  Future<bool> _run() async {
    try {
      final offline = await ConnectivityCheck.isOffline();
      if (ref.mounted) state = offline;
      return offline;
    } finally {
      _checking = null;
    }
  }

  void markOnline() {
    if (state) state = false;
  }
}

final offlineProvider =
    NotifierProvider<OfflineNotifier, bool>(OfflineNotifier.new);

/// Whether the initial backend catalog request is currently in flight.
class BackendCatalogLoadingNotifier extends Notifier<bool> {
  @override
  bool build() => true;

  void setLoading(bool value) => state = value;
}

final backendCatalogLoadingProvider =
    NotifierProvider<BackendCatalogLoadingNotifier, bool>(
        BackendCatalogLoadingNotifier.new);

/// Streaming catalog fetched from the NARA backend (`10.123.3.23:8000`).
class BackendTracksNotifier extends Notifier<List<Track>> {
  bool _loaded = false;
  bool _inFlight = false;

  @override
  List<Track> build() => const [];

  Future<void> loadCatalog({bool force = false}) async {
    if ((_loaded && !force) || _inFlight) return;
    _inFlight = true;
    ref.read(backendCatalogLoadingProvider.notifier).setLoading(true);
    try {
      final fetched = await NaraApiClient.fetchInitialCatalog();
      if (!ref.mounted) return;
      if (fetched.isNotEmpty) {
        _loaded = true;
        state = fetched;
        ref.read(offlineProvider.notifier).markOnline();
      } else {
        await ref.read(offlineProvider.notifier).recheck();
      }
    } finally {
      _inFlight = false;
      if (ref.mounted) {
        ref.read(backendCatalogLoadingProvider.notifier).setLoading(false);
      }
    }
  }
}

final backendTracksProvider =
    NotifierProvider<BackendTracksNotifier, List<Track>>(
        BackendTracksNotifier.new);

/// Whether the Indonesia Terpopuler chart request is currently in flight.
class IndonesiaChartLoadingNotifier extends Notifier<bool> {
  @override
  bool build() => true;

  void setLoading(bool value) => state = value;
}

final indonesiaChartLoadingProvider =
    NotifierProvider<IndonesiaChartLoadingNotifier, bool>(
        IndonesiaChartLoadingNotifier.new);

/// Popular Indonesian tracks for the "Terpopuler · Indonesia" chart.
class IndonesiaChartNotifier extends Notifier<List<Track>> {
  bool _loaded = false;
  bool _inFlight = false;

  @override
  List<Track> build() => const [];

  Future<void> load({bool force = false}) async {
    if ((_loaded && !force) || _inFlight) return;
    _inFlight = true;
    ref.read(indonesiaChartLoadingProvider.notifier).setLoading(true);
    try {
      final fetched = await NaraApiClient.fetchIndonesiaTopTracks();
      if (!ref.mounted) return;
      if (fetched.isNotEmpty) {
        _loaded = true;
        state = fetched;
        ref.read(offlineProvider.notifier).markOnline();
      } else {
        await ref.read(offlineProvider.notifier).recheck();
      }
    } finally {
      _inFlight = false;
      if (ref.mounted) {
        ref.read(indonesiaChartLoadingProvider.notifier).setLoading(false);
      }
    }
  }
}

final indonesiaChartProvider =
    NotifierProvider<IndonesiaChartNotifier, List<Track>>(
        IndonesiaChartNotifier.new);

/// Top Indonesian chart tracks with live favorite status. Kosong jika data
/// online belum/tidak bisa dimuat (tanpa fallback mock).
final indonesiaTopTracksProvider = Provider<List<Track>>((ref) {
  final favs = ref.watch(favoritesProvider);
  final remote = ref.watch(indonesiaChartProvider);
  return [
    for (final t in remote) t.copyWith(isFavorite: favs.contains(t.id)),
  ];
});

/// Top Global chart tracks (`/v1/charts/tracks`) with live favorite status.
final globalTopTracksProvider = Provider<List<Track>>((ref) {
  final favs = ref.watch(favoritesProvider);
  final remote = ref.watch(backendTracksProvider);
  return [
    for (final t in remote) t.copyWith(isFavorite: favs.contains(t.id)),
  ];
});

/// New releases ("Rilis Terbaru") albums fetched from the NARA backend.
class NewReleasesNotifier extends Notifier<List<Album>> {
  bool _loaded = false;
  bool _inFlight = false;

  @override
  List<Album> build() => const [];

  Future<void> load({bool force = false}) async {
    if ((_loaded && !force) || _inFlight) return;
    _inFlight = true;
    try {
      final fetched = await NaraApiClient.fetchNewReleases();
      if (!ref.mounted) return;
      if (fetched.isNotEmpty) {
        _loaded = true;
        state = fetched;
        ref.read(offlineProvider.notifier).markOnline();
      } else {
        await ref.read(offlineProvider.notifier).recheck();
      }
    } finally {
      _inFlight = false;
    }
  }
}

final newReleasesProvider =
    NotifierProvider<NewReleasesNotifier, List<Album>>(NewReleasesNotifier.new);

/// Live "Rilis Terbaru" albums. Kosong jika data online tidak bisa dimuat.
final albumsProvider = Provider<List<Album>>((ref) {
  return ref.watch(newReleasesProvider);
});

/// Chart artists fetched from the NARA backend (`/v1/charts/artists`).
class ChartArtistsNotifier extends Notifier<List<Artist>> {
  bool _loaded = false;
  bool _inFlight = false;

  @override
  List<Artist> build() => const [];

  Future<void> load({bool force = false}) async {
    if ((_loaded && !force) || _inFlight) return;
    _inFlight = true;
    try {
      final fetched = await NaraApiClient.fetchChartArtists();
      if (!ref.mounted) return;
      if (fetched.isNotEmpty) {
        _loaded = true;
        state = fetched;
        ref.read(offlineProvider.notifier).markOnline();
      } else {
        await ref.read(offlineProvider.notifier).recheck();
      }
    } finally {
      _inFlight = false;
    }
  }
}

final chartArtistsProvider =
    NotifierProvider<ChartArtistsNotifier, List<Artist>>(
        ChartArtistsNotifier.new);

/// Live chart artists. Kosong jika data online tidak bisa dimuat.
final artistsProvider = Provider<List<Artist>>((ref) {
  return ref.watch(chartArtistsProvider);
});

/// All tracks (user imported/scanned local + backend streaming)
/// with the current favorite flag applied. Tanpa fallback mock.
final tracksProvider = Provider<List<Track>>((ref) {
  final favs = ref.watch(favoritesProvider);
  final imported = ref.watch(importedTracksProvider);
  final backend = ref.watch(backendTracksProvider);
  final downloads = ref.watch(downloadsProvider);
  final downloadedById = {for (final t in downloads.tracks) t.id: t};

  Track applyFlags(Track t) {
    final dl = downloadedById[t.id];
    return t.copyWith(
      isFavorite: favs.contains(t.id),
      isDownloaded: dl != null || t.isDownloaded,
      filePath: dl?.filePath ?? t.filePath,
    );
  }

  return [
    for (final t in imported) applyFlags(t),
    for (final t in backend) applyFlags(t),
  ];
});

/// Recently played tracks, newest first (max 20). Persisted with full metadata
/// so songs played from Search/Discover or local storage always appear in Baru Diputar.
class RecentlyPlayedNotifier extends Notifier<List<Track>> {
  static const _key = 'nara_recent_tracks_v2';
  static const _max = 20;

  @override
  List<Track> build() {
    final prefs = ref.watch(sharedPrefsProvider);
    final raw = prefs?.getStringList(_key);
    if (raw == null) return const [];
    final list = <Track>[];
    for (final item in raw) {
      try {
        list.add(Track.fromJson(jsonDecode(item) as Map<String, dynamic>));
      } catch (_) {}
    }
    return list;
  }

  void record(Track track) {
    if (track.id.isEmpty) return;
    if (state.isNotEmpty && state.first.id == track.id) return;
    final next = [track, ...state.where((e) => e.id != track.id)]
        .take(_max)
        .toList();
    state = next;
    ref.read(sharedPrefsProvider)?.setStringList(
          _key,
          [for (final t in next) jsonEncode(t.toJson())],
        );
  }
}

final recentlyPlayedProvider =
    NotifierProvider<RecentlyPlayedNotifier, List<Track>>(
        RecentlyPlayedNotifier.new);

/// Sumber waktu Listening History. Diganti di unit test agar timestamp
/// deterministik.
final listeningClockProvider =
    Provider<DateTime Function()>((ref) => DateTime.now);

/// Listening History untuk kebutuhan rekomendasi: satu entry unik per
/// source + trackId dengan playCount dan lastPlayedAt. Terpisah dari
/// [RecentlyPlayedNotifier] (yang tetap untuk UI "Baru Diputar"). Hanya diisi
/// lewat [recordValidPlay], yaitu setelah sesi dengar memenuhi threshold.
class ListeningHistoryNotifier extends Notifier<List<ListeningEntry>> {
  static const _key = 'nara_listening_history_v1';
  static const maxEntries = 500;

  @override
  List<ListeningEntry> build() {
    final prefs = ref.watch(sharedPrefsProvider);
    final raw = prefs?.getStringList(_key);
    if (raw == null) return const [];
    final byKey = <String, ListeningEntry>{};
    for (final item in raw) {
      try {
        final e = ListeningEntry.fromJson(
          jsonDecode(item) as Map<String, dynamic>,
        );
        final old = byKey[e.key];
        if (old == null || e.lastPlayedAt.isAfter(old.lastPlayedAt)) {
          byKey[e.key] = e;
        }
      } catch (_) {}
    }
    return _newestFirst(byKey.values).take(maxEntries).toList();
  }

  static List<ListeningEntry> _newestFirst(Iterable<ListeningEntry> entries) =>
      entries.toList()
        ..sort((a, b) => b.lastPlayedAt.compareTo(a.lastPlayedAt));

  /// Mencatat satu sesi dengar valid: playCount +1 dan lastPlayedAt = sekarang.
  /// Lagu yang sama tidak membuat entry baru. Saat melewati [maxEntries],
  /// entry dengan lastPlayedAt paling lama yang dikeluarkan.
  void recordValidPlay(Track track) {
    if (track.id.isEmpty) return;
    final now = ref.read(listeningClockProvider)().toUtc();
    final key = ListeningEntry.keyOf(track.source, track.id);
    var count = 1;
    final others = <ListeningEntry>[];
    for (final e in state) {
      if (e.key == key) {
        count = e.playCount + 1;
      } else {
        others.add(e);
      }
    }
    final updated = ListeningEntry(
      trackId: track.id,
      source: track.source,
      title: track.title,
      artist: track.artist,
      album: track.album,
      playCount: count,
      lastPlayedAt: now,
    );
    final next = _newestFirst([updated, ...others]).take(maxEntries).toList();
    state = next;
    ref.read(sharedPrefsProvider)?.setStringList(
          _key,
          [for (final e in next) jsonEncode(e.toJson())],
        );
  }
}

final listeningHistoryProvider =
    NotifierProvider<ListeningHistoryNotifier, List<ListeningEntry>>(
        ListeningHistoryNotifier.new);

/// Satu lagu dalam rekap bulanan.
class RecapTrack {
  const RecapTrack({
    required this.title,
    required this.artist,
    required this.count,
  });

  final String title;
  final String artist;
  final int count;

  Map<String, dynamic> toJson() => {'t': title, 'a': artist, 'n': count};

  factory RecapTrack.fromJson(Map<String, dynamic> j) => RecapTrack(
        title: j['t']?.toString() ?? '',
        artist: j['a']?.toString() ?? '',
        count: (j['n'] as num?)?.toInt() ?? 0,
      );
}

/// Hitungan dengar satu bulan: total putaran, per lagu, dan per artis.
class MonthlyRecap {
  const MonthlyRecap({
    this.total = 0,
    this.tracks = const {},
    this.artists = const {},
  });

  final int total;
  final Map<String, RecapTrack> tracks;
  final Map<String, int> artists;

  MonthlyRecap withPlay(String key, Track t) {
    final nextTracks = Map<String, RecapTrack>.of(tracks);
    final old = nextTracks[key];
    nextTracks[key] = RecapTrack(
      title: t.title,
      artist: t.artist,
      count: (old?.count ?? 0) + 1,
    );
    final nextArtists = Map<String, int>.of(artists);
    final artist = t.artist.trim();
    if (artist.isNotEmpty) {
      nextArtists[artist] = (nextArtists[artist] ?? 0) + 1;
    }
    return MonthlyRecap(
      total: total + 1,
      tracks: nextTracks,
      artists: nextArtists,
    );
  }

  List<RecapTrack> topTracks([int n = 5]) {
    final list = tracks.values.toList()
      ..sort((a, b) => b.count.compareTo(a.count));
    return list.take(n).toList();
  }

  List<MapEntry<String, int>> topArtists([int n = 5]) {
    final list = artists.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return list.take(n).toList();
  }

  Map<String, dynamic> toJson() => {
        'total': total,
        'tracks': {for (final e in tracks.entries) e.key: e.value.toJson()},
        'artists': artists,
      };

  factory MonthlyRecap.fromJson(Map<String, dynamic> j) => MonthlyRecap(
        total: (j['total'] as num?)?.toInt() ?? 0,
        tracks: {
          for (final e in (j['tracks'] as Map<String, dynamic>? ?? {}).entries)
            e.key: RecapTrack.fromJson(e.value as Map<String, dynamic>),
        },
        artists: {
          for (final e in (j['artists'] as Map<String, dynamic>? ?? {}).entries)
            e.key: (e.value as num).toInt(),
        },
      );
}

/// Rekap dengar per bulan (kunci 'yyyy-MM'). Hanya mencatat sejak fitur ini
/// ada; data bulan sebelumnya tidak bisa dipulihkan. Terpisah dari
/// [ListeningHistoryNotifier] agar rekomendasi tidak terpengaruh.
class MonthlyRecapNotifier extends Notifier<Map<String, MonthlyRecap>> {
  static const _key = 'nara_monthly_recap_v1';
  static const _keepMonths = 12;

  static String monthKey(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}';

  @override
  Map<String, MonthlyRecap> build() {
    final raw = ref.watch(sharedPrefsProvider)?.getString(_key);
    if (raw == null) return const {};
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      return {
        for (final e in m.entries)
          e.key: MonthlyRecap.fromJson(e.value as Map<String, dynamic>),
      };
    } catch (_) {
      return const {};
    }
  }

  void record(Track track) {
    if (track.id.isEmpty) return;
    final mk = monthKey(ref.read(listeningClockProvider)());
    final key = ListeningEntry.keyOf(track.source, track.id);
    final next = Map<String, MonthlyRecap>.of(state);
    next[mk] = (next[mk] ?? const MonthlyRecap()).withPlay(key, track);
    if (next.length > _keepMonths) {
      final keys = next.keys.toList()..sort();
      for (final k in keys.take(next.length - _keepMonths)) {
        next.remove(k);
      }
    }
    state = next;
    ref.read(sharedPrefsProvider)?.setString(
          _key,
          jsonEncode({for (final e in next.entries) e.key: e.value.toJson()}),
        );
  }
}

final monthlyRecapProvider =
    NotifierProvider<MonthlyRecapNotifier, Map<String, MonthlyRecap>>(
        MonthlyRecapNotifier.new);

/// The single AudioController. Created in main() via AudioService.init and
/// injected with a ProviderScope override.
final audioHandlerProvider = Provider<AudioController>(
  (ref) => throw UnimplementedError(
    'audioHandlerProvider must be overridden in main()',
  ),
);

/// What the UI needs to know about playback.
class NaraPlayerState {
  const NaraPlayerState({
    this.current,
    this.queue = const [],
    this.manualQueue = const [],
    this.currentIndex = -1,
    this.isPlaying = false,
    this.isBuffering = false,
    this.progress = 0,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.shuffle = false,
    this.repeat = NaraRepeat.all,
    this.error,
  });

  final Track? current;
  final List<Track> queue;
  final List<Track> manualQueue;
  final int currentIndex;
  final bool isPlaying;
  final bool isBuffering;

  /// True only when audio is actively playing (not paused, buffering, or errored).
  bool get isAudioFlowing => isPlaying && !isBuffering && error == null;

  /// 0.0 to 1.0
  final double progress;
  final Duration position;
  final Duration duration;
  final bool shuffle;
  final NaraRepeat repeat;
  final String? error;
}

class SkippedTrackKeysNotifier extends Notifier<Set<String>> {
  @override
  Set<String> build() => const {};

  void recordQuickSkip(Track track) {
    final key = ListeningEntry.keyOf(track.source, track.id);
    if (state.contains(key)) return;
    state = {...state, key};
  }

  void clearSkip(Track track) {
    final key = ListeningEntry.keyOf(track.source, track.id);
    if (!state.contains(key)) return;
    final next = Set<String>.from(state)..remove(key);
    state = next;
  }
}

final skippedTrackKeysProvider =
    NotifierProvider<SkippedTrackKeysNotifier, Set<String>>(
      SkippedTrackKeysNotifier.new,
    );

/// Bridges AudioController (just_audio) into Riverpod state.
class PlayerNotifier extends Notifier<NaraPlayerState> {
  late final AudioController _handler;
  String? _lastRecordedId;
  Track? _lastActiveTrack;
  Duration _lastActivePosition = Duration.zero;
  List<ScoredTrack> _cachedAutoplayPool = const [];
  DateTime? _cachedAutoplayAt;
  int _cachedHistoryCount = -1;

  /// Menilai apakah sebuah sesi dengar valid (30 detik atau 50% durasi) lalu
  /// mencatatnya ke Listening History. Tidak memengaruhi Baru Diputar.
  late final ListeningSessionTracker _listening = ListeningSessionTracker(
    onValidPlay: (t) {
      ref.read(skippedTrackKeysProvider.notifier).clearSkip(t);
      ref.read(listeningHistoryProvider.notifier).recordValidPlay(t);
      ref.read(monthlyRecapProvider.notifier).record(t);
    },
  );

  @override
  NaraPlayerState build() {
    _handler = ref.watch(audioHandlerProvider);
    _handler.onResolveAutoplayNext = _resolveAutoplayNext;
    final p = _handler.player;

    final subs = <StreamSubscription<dynamic>>[
      _handler.changes.listen((_) => _emit()),
      p.playingStream.listen((_) => _emit()),
      p.processingStateStream.listen((_) => _emit()),
      p.positionStream.listen((_) => _emit()),
      p.durationStream.listen((_) => _emit()),
    ];
    ref.onDispose(() {
      _handler.onResolveAutoplayNext = null;
      for (final s in subs) {
        s.cancel();
      }
    });

    return const NaraPlayerState();
  }

  /// Spotify Layer-3 Autoplay: when manual queue and active context finish,
  /// ask [RecommendationEngine] for a fresh track not yet in [queueTracks].
  Future<Track?> _resolveAutoplayNext(
    Track? current,
    List<Track> queueTracks,
  ) async {
    final excludedIds = <String>{
      for (final t in queueTracks) t.id,
      if (current != null) current.id,
    };
    try {
      final historyCount = ref.read(listeningHistoryProvider).length;
      final cacheFresh = _cachedAutoplayPool.isNotEmpty &&
          _cachedAutoplayAt != null &&
          _cachedHistoryCount == historyCount &&
          DateTime.now().difference(_cachedAutoplayAt!) <
              const Duration(minutes: 5);

      List<ScoredTrack> ranked;
      if (cacheFresh) {
        ranked = _cachedAutoplayPool;
      } else {
        final engine = RecommendationEngine(
          readHistory: () => ref.read(listeningHistoryProvider),
          readRecentlyPlayed: () => ref.read(recentlyPlayedProvider),
          readCurrentTrack: () => current,
          readFavorites: () => ref.read(favoritesProvider),
          readSkippedKeys: () => ref.read(skippedTrackKeysProvider),
          readSeedArtists: () => ref.read(onboardingArtistsProvider),
        );
        ranked = await engine.rankCandidates();
        if (ranked.isNotEmpty) {
          _cachedAutoplayPool = ranked;
          _cachedAutoplayAt = DateTime.now();
          _cachedHistoryCount = historyCount;
        }
      }
      final fresh = [
        for (final c in ranked)
          if (!excludedIds.contains(c.track.id)) c.track,
      ];
      if (fresh.isNotEmpty) {
        final pool = fresh.take(5).toList();
        return pool[Random().nextInt(pool.length)];
      }
      if (ranked.isNotEmpty) {
        final fallback = [
          for (final c in ranked)
            if (c.track.id != current?.id) c.track,
        ];
        if (fallback.isNotEmpty) {
          return fallback[Random().nextInt(fallback.take(5).length)];
        }
      }
    } catch (_) {
      // Offline / API failure -> fall back to local catalog below.
    }

    final targetSource = current?.source ?? TrackSource.streaming;
    final candidates = [
      for (final t in ref.read(tracksProvider))
        if (t.source == targetSource && !excludedIds.contains(t.id)) t,
    ];
    if (candidates.isEmpty) return null;
    return candidates[Random().nextInt(candidates.length)];
  }

  void _emit() {
    final p = _handler.player;
    final cur = _handler.currentTrack;
    final preparing = _handler.isPreparing;
    final proc = p.processingState;
    final isBuffering = preparing ||
        proc == ProcessingState.loading ||
        proc == ProcessingState.buffering;
    final duration = preparing
        ? (cur?.duration ?? Duration.zero)
        : (p.duration ?? cur?.duration ?? Duration.zero);
    final position = preparing ? Duration.zero : p.position;
    if (cur != null && cur.id != _lastRecordedId) {
      final prev = _lastActiveTrack;
      final prevPos = _lastActivePosition;
      if (prev != null &&
          prev.id != cur.id &&
          prevPos >= const Duration(seconds: 2) &&
          prevPos < const Duration(seconds: 25)) {
        Future.microtask(
          () => ref.read(skippedTrackKeysProvider.notifier).recordQuickSkip(prev),
        );
      }
      _lastRecordedId = cur.id;
      Future.microtask(
        () => ref.read(recentlyPlayedProvider.notifier).record(cur),
      );
    }
    if (cur != null) {
      _lastActiveTrack = cur;
      _lastActivePosition = position;
    }
    _listening.update(
      session: _handler.playbackSession,
      track: cur,
      position: position,
      duration: duration,
      playing: p.playing,
      hasError: _handler.error != null,
    );
    final progress = duration.inMilliseconds <= 0
        ? 0.0
        : (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);

    state = NaraPlayerState(
      current: cur,
      queue: _handler.tracks,
      manualQueue: _handler.manualQueue,
      currentIndex: _handler.currentIndex,
      isPlaying: p.playing,
      isBuffering: isBuffering,
      progress: progress,
      position: position,
      duration: duration,
      shuffle: _handler.shuffleEnabled,
      repeat: _handler.repeat,
      error: _handler.error,
    );
  }

  /// Play [track] inside the matching-source library queue so streaming playback
  /// never jumps into unrelated local audio files (e.g. voice notes / recordings).
  Future<void> play(Track track) {
    final all = ref.read(tracksProvider);
    final sameSource = [
      for (final t in all)
        if (t.source == track.source) t,
    ];
    final queue = sameSource.isNotEmpty ? sameSource : all;
    final index = queue.indexWhere((t) => t.id == track.id);
    if (index >= 0) {
      return _handler.playQueue(queue, index);
    }
    // Standalone track (e.g. Pilihan NARA): prioritize same-artist tracks first,
    // then shuffle the remaining catalog so Next never gets stuck on queue[0].
    final artistNorm = track.artist.trim().toLowerCase();
    final sameArtist = <Track>[];
    final others = <Track>[];
    for (final t in queue) {
      if (t.id == track.id) continue;
      if (artistNorm.isNotEmpty &&
          t.artist.trim().toLowerCase().contains(artistNorm)) {
        sameArtist.add(t);
      } else {
        others.add(t);
      }
    }
    final rng = Random();
    sameArtist.shuffle(rng);
    others.shuffle(rng);
    return _handler.playQueue([track, ...sameArtist, ...others], 0);
  }

  /// Play a specific [customQueue] starting at [startIndex].
  Future<void> playCustomQueue(
    List<Track> customQueue, [
    int startIndex = 0,
    bool loopQueue = false,
  ]) {
    if (customQueue.isEmpty) return Future.value();
    return _handler.playQueue(customQueue, startIndex, loopQueue: loopQueue);
  }

  Future<void> addToQueue(Track track) => _handler.addToQueue(track);
  void clearManualQueue() => _handler.clearManualQueue();

  Future<void> skipToQueueItem(int index) => _handler.skipToQueueItem(index);

  Future<void> toggle() {
    if (state.current == null) return Future.value();
    return state.isPlaying ? _handler.pause() : _handler.play();
  }

  /// Really stops playback: clears the active track (so every listener,
  /// including the mini player and Now Playing, drops it) and ends the
  /// audio_service session, which removes the media notification.
  Future<void> stop() => _handler.stop();

  Future<void> next() => _handler.skipToNext();
  Future<void> previous() => _handler.skipToPrevious();
  Future<void> seek(Duration position) => _handler.seek(position);
  void toggleShuffle() => _handler.toggleShuffle();
  void cycleRepeat() => _handler.cycleRepeat();
}

final playerProvider =
    NotifierProvider<PlayerNotifier, NaraPlayerState>(PlayerNotifier.new);

/// Playlist buatan pengguna. Tersimpan di SharedPreferences.
class PlaylistsNotifier extends Notifier<List<Playlist>> {
  static const _key = 'nara_user_playlists';

  @override
  List<Playlist> build() {
    final prefs = ref.watch(sharedPrefsProvider);
    final raw = prefs?.getStringList(_key);
    final list = <Playlist>[];
    if (raw != null) {
      for (final item in raw) {
        try {
          final m = jsonDecode(item) as Map<String, dynamic>;
          list.add(Playlist.fromJson(m));
        } catch (_) {}
      }
    }
    return list;
  }

  /// Membuat playlist baru, opsional langsung berisi [trackId].
  Playlist create(String title, {String? trackId, Track? track}) {
    final firstId = trackId ?? track?.id;
    var id = 'user-${DateTime.now().microsecondsSinceEpoch}';
    while (state.any((p) => p.id == id)) {
      id = '${id}_1';
    }
    final p = Playlist(
      id: id,
      title: title.trim(),
      subtitle: 'Daftar putar saya',
      trackIds: [?firstId],
      trackSnapshots: {?firstId: ?track},
    );
    state = [...state, p];
    _persist();
    return p;
  }

  /// Menambah lagu ke playlist. Mengembalikan false jika sudah ada.
  bool addTrack(String playlistId, String trackId, {Track? track}) {
    if (track != null) _backfillSnapshot(playlistId, track);
    var added = false;
    state = [
      for (final p in state)
        if (p.id == playlistId && !p.trackIds.contains(trackId))
          () {
            added = true;
            return Playlist(
              id: p.id,
              title: p.title,
              subtitle: p.subtitle,
              artworkUrl: p.artworkUrl,
              trackIds: [...p.trackIds, trackId],
              trackSnapshots: {
                ...p.trackSnapshots,
                trackId: ?track,
              },
            );
          }()
        else
          p,
    ];
    if (added) _persist();
    return added;
  }

  /// Menghapus [trackId] beserta snapshot-nya dari playlist [playlistId].
  /// Tidak menyentuh Library, Favorit, Listening History, atau Baru Diputar.
  bool removeTrack(String playlistId, String trackId) {
    var removed = false;
    state = [
      for (final p in state)
        if (p.id == playlistId &&
            (p.trackIds.contains(trackId) ||
                p.trackSnapshots.containsKey(trackId)))
          () {
            removed = true;
            final nextSnapshots = Map<String, Track>.of(p.trackSnapshots)
              ..remove(trackId);
            return Playlist(
              id: p.id,
              title: p.title,
              subtitle: p.subtitle,
              artworkUrl: p.artworkUrl,
              trackIds: [
                for (final id in p.trackIds)
                  if (id != trackId) id,
              ],
              trackSnapshots: nextSnapshots,
            );
          }()
        else
          p,
    ];
    if (removed) _persist();
    return removed;
  }

  /// Mengembalikan lagu ke posisi [index] saat Undo hapus dari playlist.
  bool restoreTrack(
    String playlistId,
    int index,
    String trackId, {
    Track? track,
  }) {
    var restored = false;
    state = [
      for (final p in state)
        if (p.id == playlistId && !p.trackIds.contains(trackId))
          () {
            restored = true;
            final nextIds = List<String>.of(p.trackIds);
            final clamped = index.clamp(0, nextIds.length);
            nextIds.insert(clamped, trackId);
            return Playlist(
              id: p.id,
              title: p.title,
              subtitle: p.subtitle,
              artworkUrl: p.artworkUrl,
              trackIds: nextIds,
              trackSnapshots: {
                ...p.trackSnapshots,
                trackId: ?track,
              },
            );
          }()
        else
          p,
    ];
    if (restored) _persist();
    return restored;
  }

  /// Playlist lama belum punya snapshot: isi dari lagu yang sedang ditambahkan
  /// jika id-nya sudah ada di playlist tetapi snapshot-nya belum ada.
  void _backfillSnapshot(String playlistId, Track track) {
    var changed = false;
    state = [
      for (final p in state)
        if (p.id == playlistId &&
            p.trackIds.contains(track.id) &&
            !p.trackSnapshots.containsKey(track.id))
          () {
            changed = true;
            return Playlist(
              id: p.id,
              title: p.title,
              subtitle: p.subtitle,
              artworkUrl: p.artworkUrl,
              trackIds: p.trackIds,
              trackSnapshots: {...p.trackSnapshots, track.id: track},
            );
          }()
        else
          p,
    ];
    if (changed) _persist();
  }

  void _persist() {
    ref.read(sharedPrefsProvider)?.setStringList(_key, [
      for (final p in state) jsonEncode(p.toJson()),
    ]);
  }
}

/// Mengubah id lagu playlist menjadi [Track]. Urutan sumber: library
/// (terbaru), snapshot di playlist, lalu Baru Diputar. Id yang tidak
/// ditemukan dilewati, tidak diganti lagu lain.
List<Track> resolvePlaylistTracks(
  Playlist playlist,
  List<Track> library,
  List<Track> recent,
) {
  final byId = <String, Track>{
    for (final t in recent) t.id: t,
    ...playlist.trackSnapshots,
    for (final t in library) t.id: t,
  };
  return [
    for (final id in playlist.trackIds)
      if (byId[id] != null) byId[id]!,
  ];
}

final userPlaylistsProvider =
    NotifierProvider<PlaylistsNotifier, List<Playlist>>(PlaylistsNotifier.new);

/// Status sleep timer. [remaining] terisi untuk timer menit,
/// [endOfTrack] true untuk mode "Akhir lagu".
class SleepTimerState {
  const SleepTimerState({this.remaining, this.endOfTrack = false});

  final Duration? remaining;
  final bool endOfTrack;

  bool get active => remaining != null || endOfTrack;
}

class SleepTimerNotifier extends Notifier<SleepTimerState> {
  Timer? _timer;

  @override
  SleepTimerState build() {
    ref.onDispose(() => _timer?.cancel());
    return const SleepTimerState();
  }

  void startMinutes(int minutes) {
    _timer?.cancel();
    var left = Duration(minutes: minutes);
    state = SleepTimerState(remaining: left);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      left -= const Duration(seconds: 1);
      if (left <= Duration.zero) {
        _fire();
      } else {
        state = SleepTimerState(remaining: left);
      }
    });
  }

  void startEndOfTrack() {
    _timer?.cancel();
    final armedId = ref.read(audioHandlerProvider).currentTrack?.id;
    state = const SleepTimerState(endOfTrack: true);
    _timer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      final h = ref.read(audioHandlerProvider);
      final dur = h.player.duration;
      final trackChanged = h.currentTrack?.id != armedId;
      final nearEnd = dur != null &&
          h.player.position >= dur - const Duration(seconds: 1);
      if (trackChanged || nearEnd) _fire();
    });
  }

  void cancel() {
    _timer?.cancel();
    _timer = null;
    state = const SleepTimerState();
  }

  void _fire() {
    cancel();
    ref.read(audioHandlerProvider).pause();
  }
}

final sleepTimerProvider =
    NotifierProvider<SleepTimerNotifier, SleepTimerState>(
        SleepTimerNotifier.new);
