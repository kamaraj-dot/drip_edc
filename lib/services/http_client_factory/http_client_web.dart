import 'package:flutter/foundation.dart';
import 'package:http/browser_client.dart';
import 'package:http/http.dart' as http;

/// On Web platforms, creates a [BrowserClient] with optional credentials support.
http.Client getBrowserClient({bool withCredentials = false}) {
  final client = BrowserClient();
  if (withCredentials) {
    client.withCredentials = true;
    debugPrint('✅ Browser HTTP client (credentials) initialized');
  }
  return client;
}

/// On Web platforms, mobile client returns standard [http.Client] as fallback.
http.Client getMobileClient() {
  return http.Client();
}
