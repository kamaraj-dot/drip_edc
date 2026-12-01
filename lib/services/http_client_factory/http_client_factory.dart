import 'package:http/http.dart' as http;

import 'http_client_stub.dart'
    if (dart.library.io) 'http_client_io.dart'
    if (dart.library.js_interop) 'http_client_web.dart'
    if (dart.library.html) 'http_client_web.dart';

/// Creates a web-specific HTTP client using conditional imports.
/// On Web: returns a `BrowserClient` configured with optional `withCredentials`.
/// On Native (Android/iOS): returns a standard `http.Client`.
http.Client createBrowserClient({bool withCredentials = false}) =>
    getBrowserClient(withCredentials: withCredentials);

/// Creates a mobile-specific HTTP client using conditional imports.
/// On Native (Android/iOS): returns an `IOClient` configured with custom certificates and timeouts.
/// On Web: returns a standard `http.Client`.
http.Client createMobileClient() => getMobileClient();
