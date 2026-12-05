import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

http.Client createHttpClient({
  bool withCredentials = false,
  bool allowBadCertificates = false,
}) {
  final ioClient = HttpClient();

  // Allow invalid certificates only in debug mode.
  if (allowBadCertificates && kDebugMode) {
    ioClient.badCertificateCallback =
        (X509Certificate cert, String host, int port) => true;
  }

  ioClient.connectionTimeout = const Duration(seconds: 30);

  return IOClient(ioClient);
}