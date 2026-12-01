import 'package:http/http.dart' as http;

/// Fallback stub for unsupported platforms.
http.Client getBrowserClient({bool withCredentials = false}) {
  throw UnsupportedError('Cannot create a browser HTTP client on this platform.');
}

/// Fallback stub for unsupported platforms.
http.Client getMobileClient() {
  throw UnsupportedError('Cannot create a mobile HTTP client on this platform.');
}
