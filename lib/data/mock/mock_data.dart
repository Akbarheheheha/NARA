import '../models/models.dart';

/// Data katalog NARA (dengan dukungan pemindaian musik lokal perangkat).
/// Artwork memakai foto Unsplash; tiap album dan playlist punya foto berbeda.
abstract final class MockData {
  static const List<Genre> genres = [
    Genre(id: 'g-indie', name: 'Indie'),
    Genre(id: 'g-jazz', name: 'Jazz'),
    Genre(id: 'g-ambient', name: 'Ambient'),
    Genre(id: 'g-electronic', name: 'Elektronik'),
    Genre(id: 'g-classical', name: 'Klasik'),
    Genre(id: 'g-hiphop', name: 'Hip-Hop'),
    Genre(id: 'g-rnb', name: 'R&B'),
    Genre(id: 'g-folk', name: 'Folk'),
    Genre(id: 'g-pop', name: 'Pop'),
    Genre(id: 'g-rock', name: 'Rock'),
  ];

  static const List<Artist> artists = [
    Artist(
      id: 'a-1',
      name: 'Laut Senja',
      genre: 'Indie',
      imageUrl:
          'https://images.unsplash.com/photo-1511671782779-c97d3d27a1d4?auto=format&fit=crop&w=600&q=80',
    ),
    Artist(
      id: 'a-2',
      name: 'Maren Hollis',
      genre: 'Ambient',
      imageUrl:
          'https://images.unsplash.com/photo-1514525253161-7a46d19cd819?auto=format&fit=crop&w=600&q=80',
    ),
    Artist(
      id: 'a-3',
      name: 'The Quiet Hours',
      genre: 'Jazz',
      imageUrl:
          'https://images.unsplash.com/photo-1415201364774-f6f0bb35f28f?auto=format&fit=crop&w=600&q=80',
    ),
    Artist(
      id: 'a-4',
      name: 'Orion Vale',
      genre: 'Elektronik',
      imageUrl:
          'https://images.unsplash.com/photo-1518609878373-06d740f60d8b?auto=format&fit=crop&w=600&q=80',
    ),
    Artist(
      id: 'a-5',
      name: 'Sela Ardhana',
      genre: 'Folk',
      imageUrl:
          'https://images.unsplash.com/photo-1465847899084-d164df4dedc6?auto=format&fit=crop&w=600&q=80',
    ),
    Artist(
      id: 'a-6',
      name: 'Nocturne 9',
      genre: 'Klasik',
      imageUrl:
          'https://images.unsplash.com/photo-1520523839897-bd0b52f945a0?auto=format&fit=crop&w=600&q=80',
    ),
    Artist(
      id: 'a-7',
      name: 'Dewa Ketut',
      genre: 'R&B',
      imageUrl:
          'https://images.unsplash.com/photo-1493225457124-a3eb161ffa5f?auto=format&fit=crop&w=600&q=80',
    ),
    Artist(
      id: 'a-8',
      name: 'Paper Lanterns',
      genre: 'Pop',
      imageUrl:
          'https://images.unsplash.com/photo-1470225620780-dba8ba36b745?auto=format&fit=crop&w=600&q=80',
    ),
  ];

  static const List<Mood> moods = [
    Mood(id: 'm-focus', name: 'Fokus', hint: 'Tenang, tanpa lirik'),
    Mood(id: 'm-midnight', name: 'Tengah Malam', hint: 'Redup, tempo lambat'),
    Mood(id: 'm-morning', name: 'Pagi Tenang', hint: 'Lembut dan santai'),
    Mood(id: 'm-unwind', name: 'Rehat', hint: 'Lepaskan penat hari ini'),
    Mood(id: 'm-afterhours', name: 'Larut Malam', hint: 'Hangat dan akrab'),
  ];

  static const List<Track> tracks = [
    Track(
      id: 't-1',
      title: 'Selepas Hujan',
      artist: 'Laut Senja',
      album: 'Garis Pantai',
      duration: Duration(minutes: 3, seconds: 42),
      source: TrackSource.streaming,
      isFavorite: true,
      artworkUrl:
          'https://images.unsplash.com/photo-1507525428034-b723cf961d3e?auto=format&fit=crop&w=600&q=80',
    ),
    Track(
      id: 't-2',
      title: 'Glass Hours',
      artist: 'Maren Hollis',
      album: 'Still Water',
      duration: Duration(minutes: 5, seconds: 18),
      source: TrackSource.streaming,
      artworkUrl:
          'https://images.unsplash.com/photo-1518837695005-2083093ee35b?auto=format&fit=crop&w=600&q=80',
    ),
    Track(
      id: 't-3',
      title: 'Blue Corridor',
      artist: 'The Quiet Hours',
      album: 'After the Last Train',
      duration: Duration(minutes: 4, seconds: 5),
      source: TrackSource.local,
      isFavorite: true,
      artworkUrl:
          'https://images.unsplash.com/photo-1513694203232-719a280e022f?auto=format&fit=crop&w=600&q=80',
    ),
    Track(
      id: 't-4',
      title: 'Afterimage',
      artist: 'Orion Vale',
      album: 'Signal Bloom',
      duration: Duration(minutes: 3, seconds: 56),
      source: TrackSource.streaming,
      isDownloaded: true,
      artworkUrl:
          'https://images.unsplash.com/photo-1509198397868-475647b2a1e5?auto=format&fit=crop&w=600&q=80',
    ),
    Track(
      id: 't-5',
      title: 'Rumah di Ujung Jalan',
      artist: 'Sela Ardhana',
      album: 'Kayu dan Kabut',
      duration: Duration(minutes: 4, seconds: 21),
      source: TrackSource.local,
      artworkUrl:
          'https://images.unsplash.com/photo-1448375240586-882707db888b?auto=format&fit=crop&w=600&q=80',
    ),
    Track(
      id: 't-6',
      title: 'Nocturne in Grey',
      artist: 'Nocturne 9',
      album: 'Opus Nine',
      duration: Duration(minutes: 6, seconds: 12),
      source: TrackSource.local,
      artworkUrl:
          'https://images.unsplash.com/photo-1520523839897-bd0b52f945a0?auto=format&fit=crop&w=600&q=80',
    ),
    Track(
      id: 't-7',
      title: 'Pelan-Pelan',
      artist: 'Dewa Ketut',
      album: 'Malam Panjang',
      duration: Duration(minutes: 3, seconds: 33),
      source: TrackSource.streaming,
      isFavorite: true,
      artworkUrl:
          'https://images.unsplash.com/photo-1511671782779-c97d3d27a1d4?auto=format&fit=crop&w=600&q=80',
    ),
    Track(
      id: 't-8',
      title: 'Paper Skies',
      artist: 'Paper Lanterns',
      album: 'Small Lights',
      duration: Duration(minutes: 3, seconds: 14),
      source: TrackSource.streaming,
      isDownloaded: true,
      artworkUrl:
          'https://images.unsplash.com/photo-1508739773434-c26b3d09e071?auto=format&fit=crop&w=600&q=80',
    ),
    Track(
      id: 't-9',
      title: 'Tidal Memory',
      artist: 'Laut Senja',
      album: 'Garis Pantai',
      duration: Duration(minutes: 4, seconds: 48),
      source: TrackSource.local,
      artworkUrl:
          'https://images.unsplash.com/photo-1507525428034-b723cf961d3e?auto=format&fit=crop&w=600&q=80',
    ),
    Track(
      id: 't-10',
      title: 'Low Tide Radio',
      artist: 'Maren Hollis',
      album: 'Still Water',
      duration: Duration(minutes: 7, seconds: 1),
      source: TrackSource.streaming,
      artworkUrl:
          'https://images.unsplash.com/photo-1518837695005-2083093ee35b?auto=format&fit=crop&w=600&q=80',
    ),
  ];

  static const List<Album> albums = [
    Album(
      id: 'al-1',
      title: 'Garis Pantai',
      artist: 'Laut Senja',
      year: 2025,
      artworkUrl:
          'https://images.unsplash.com/photo-1507525428034-b723cf961d3e?auto=format&fit=crop&w=600&q=80',
    ),
    Album(
      id: 'al-2',
      title: 'Still Water',
      artist: 'Maren Hollis',
      year: 2024,
      artworkUrl:
          'https://images.unsplash.com/photo-1518837695005-2083093ee35b?auto=format&fit=crop&w=600&q=80',
    ),
    Album(
      id: 'al-3',
      title: 'After the Last Train',
      artist: 'The Quiet Hours',
      year: 2023,
      artworkUrl:
          'https://images.unsplash.com/photo-1513694203232-719a280e022f?auto=format&fit=crop&w=600&q=80',
    ),
    Album(
      id: 'al-4',
      title: 'Signal Bloom',
      artist: 'Orion Vale',
      year: 2026,
      artworkUrl:
          'https://images.unsplash.com/photo-1509198397868-475647b2a1e5?auto=format&fit=crop&w=600&q=80',
    ),
    Album(
      id: 'al-5',
      title: 'Kayu dan Kabut',
      artist: 'Sela Ardhana',
      year: 2025,
      artworkUrl:
          'https://images.unsplash.com/photo-1448375240586-882707db888b?auto=format&fit=crop&w=600&q=80',
    ),
    Album(
      id: 'al-6',
      title: 'Opus Nine',
      artist: 'Nocturne 9',
      year: 2022,
      artworkUrl:
          'https://images.unsplash.com/photo-1520523839897-bd0b52f945a0?auto=format&fit=crop&w=600&q=80',
    ),
  ];

  static const List<Playlist> playlists = [
    Playlist(
      id: 'p-1',
      title: 'Berkendara Malam',
      subtitle: 'Dikurasi oleh NARA',
      artworkUrl:
          'https://images.unsplash.com/photo-1761579340221-e50ba39c3e57?auto=format&fit=crop&w=800&q=80',
      trackIds: ['t-1', 't-4', 't-7', 't-8'],
    ),
    Playlist(
      id: 'p-2',
      title: 'Kerja Tenang',
      subtitle: '5 lagu  ·  24 mnt',
      artworkUrl:
          'https://images.unsplash.com/photo-1497366216548-37526070297c?auto=format&fit=crop&w=600&q=80',
      trackIds: ['t-2', 't-3', 't-6', 't-10', 't-5'],
    ),
    Playlist(
      id: 'p-3',
      title: 'Pagi Tanpa Terburu',
      subtitle: 'Dibuat untukmu',
      artworkUrl:
          'https://images.unsplash.com/photo-1495474472287-4d71bcdd2085?auto=format&fit=crop&w=600&q=80',
      trackIds: ['t-5', 't-9', 't-1'],
    ),
    Playlist(
      id: 'p-4',
      title: 'Larut Malam',
      subtitle: '4 lagu  ·  18 mnt',
      artworkUrl:
          'https://images.unsplash.com/photo-1415201364774-f6f0bb35f28f?auto=format&fit=crop&w=600&q=80',
      trackIds: ['t-3', 't-7', 't-2', 't-4'],
    ),
  ];

  static Track trackById(String id) =>
      tracks.firstWhere((t) => t.id == id, orElse: () => tracks.first);
}
