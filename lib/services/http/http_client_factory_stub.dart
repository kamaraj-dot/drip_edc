import 'package:http/http.dart' as http;

http.Client createHttpClient({
  bool withCredentials = false,
  bool allowBadCertificates = false,
}) {
  throw UnsupportedError(
    'HTTP client is not supported on this platform.',
  );
}