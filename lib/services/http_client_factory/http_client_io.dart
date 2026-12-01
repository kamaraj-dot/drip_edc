import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

/// On native IO platforms (Android, iOS, macOS, Windows, Linux), browser client
/// returns standard [http.Client] as fallback.
http.Client getBrowserClient({bool withCredentials = false}) {
  return http.Client();
}

/// On native IO platforms, creates an [IOClient] with bad certificate callback
/// bypass and connection timeout.
http.Client getMobileClient() {
  try {
    final httpClient = HttpClient();

    // TEMPORARY ONLY. Remove (or wrap in kDebugMode) before production.
    httpClient.badCertificateCallback =
        (X509Certificate cert, String host, int port) => true;

    httpClient.connectionTimeout = const Duration(seconds: 30);

    debugPrint('✅ Mobile HTTP client initialized');
    return IOClient(httpClient);
  } catch (e) {
    debugPrint('❌ HTTP client error: $e');
    rethrow;
  }
}
