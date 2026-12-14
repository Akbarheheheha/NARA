import 'dart:async';
import 'dart:io';

import 'nara_api_client.dart';

/// Pemeriksaan konektivitas tanpa paket tambahan.
///
/// Perangkat dianggap offline hanya jika backend NARA tidak terjangkau DAN
/// lookup DNS ke internet juga gagal. Kalau internet ada tetapi backend
/// bermasalah, itu error server biasa, bukan offline.
abstract final class ConnectivityCheck {
  static const Duration _dnsTimeout = Duration(seconds: 4);

  /// Dapat diganti di unit test.
  static Future<bool> Function() backendReachable = NaraApiClient.checkHealth;
  static Future<bool> Function() internetReachable = _dnsLookup;

  static Future<bool> _dnsLookup() async {
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      return false;
    }
    try {
      final result = await InternetAddress.lookup('example.com')
          .timeout(_dnsTimeout);
      return result.isNotEmpty && result.first.rawAddress.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// True jika perangkat benar-benar tidak punya koneksi yang bisa dipakai.
  static Future<bool> isOffline() async {
    if (Platform.environment.containsKey('FLUTTER_TEST') &&
        backendReachable == NaraApiClient.checkHealth &&
        internetReachable == _dnsLookup) {
      return false;
    }
    final results = await Future.wait<bool>([
      backendReachable(),
      internetReachable(),
    ]);
    return !results[0] && !results[1];
  }
}
