import 'package:audio_service/audio_service.dart';
import 'package:just_audio/just_audio.dart';

import '../models/models.dart';

/// Turns a [Track] into something just_audio can play.
/// Returns null when the track has no playable address yet.
abstract interface class TrackAudioSource {
  bool supports(Track track);
  AudioSource? build(Track track);
}

MediaItem mediaItemFor(Track track) => MediaItem(
      id: track.id,
      title: track.title,
      artist: track.artist,
      album: track.album,
      duration: track.duration,
      artUri: track.artworkUrl == null ? null : Uri.tryParse(track.artworkUrl!),
    );

/// Files on the device (or data URI fallback on Web).
class LocalAudioSource implements TrackAudioSource {
  const LocalAudioSource();

  @override
  bool supports(Track track) => track.source == TrackSource.local;

  @override
  AudioSource? build(Track track) {
    final path = track.filePath;
    if (path == null || path.isEmpty) return null;
    if (path.startsWith('data:') ||
        path.startsWith('http:') ||
        path.startsWith('https:') ||
        path.startsWith('blob:')) {
      return AudioSource.uri(Uri.parse(path), tag: mediaItemFor(track));
    }
    return AudioSource.file(path, tag: mediaItemFor(track));
  }
}

/// Remote tracks. Downloaded tracks will prefer their local copy in PHASE 04.
class StreamingAudioSource implements TrackAudioSource {
  const StreamingAudioSource();

  @override
  bool supports(Track track) => track.source == TrackSource.streaming;

  @override
  AudioSource? build(Track track) {
    final path = track.filePath;
    if (path != null && path.isNotEmpty) {
      if (path.startsWith('data:') ||
          path.startsWith('http:') ||
          path.startsWith('https:') ||
          path.startsWith('blob:')) {
        return AudioSource.uri(Uri.parse(path), tag: mediaItemFor(track));
      }
      return AudioSource.file(path, tag: mediaItemFor(track));
    }
    final url = track.streamUrl;
    final uri = url == null ? null : Uri.tryParse(url);
    if (uri == null || !uri.hasScheme) return null;
    return AudioSource.uri(uri, tag: mediaItemFor(track));
  }
}
