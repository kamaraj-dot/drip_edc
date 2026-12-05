import 'package:http/browser_client.dart';
import 'package:http/http.dart' as http;

http.Client createHttpClient({
  bool withCredentials = false,
  bool allowBadCertificates = false,
}) {
  final client = BrowserClient();

  // true for our own API (HTTP-only refresh cookie).
  // false for third-party requests.
  client.withCredentials = withCredentials;

  return client;
}