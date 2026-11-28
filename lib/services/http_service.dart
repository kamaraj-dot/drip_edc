import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/browser_client.dart';
import 'package:http/io_client.dart';

import '../utils/constants.dart';
import '../utils/helpers/encryption_helper.dart';
import '../utils/secure_storage_helper.dart';
import 'api_service.dart';

class HttpService implements ApiService {
  // ============================================================
  // SINGLETON
  // ============================================================

  HttpService._internal() {
    EncryptionHelper.init();
    debugPrint('🟢 HttpService CREATED: ${identityHashCode(this)}');
  }

  static final HttpService _instance = HttpService._internal();

  factory HttpService() => _instance;

  // ============================================================
  // CLIENTS
  // ============================================================

  IOClient? _client;

  /// Web client WITH credentials. Use only for our own API origin,
  /// because the browser rejects credentialed requests to servers
  /// that answer with `Access-Control-Allow-Origin: *`.
  BrowserClient? _browserClient;

  /// Web client WITHOUT credentials (for third-party / other origins).
  BrowserClient? _plainBrowserClient;

  // ============================================================
  // REFRESH CONTROL
  // ============================================================

  /// Single-flight refresh. If many requests get 401 together,
  /// only ONE refresh request is sent and the rest wait for it.
  Future<String?>? _refreshFuture;

  /// Called when the session can no longer be refreshed.
  Future<void> Function()? onSessionExpired;

  bool _isLoggingOut = false;

  // ============================================================
  // HTTP CLIENTS
  // ============================================================

  BrowserClient _getBrowserClient() {
    if (_browserClient != null) return _browserClient!;

    final client = BrowserClient();

    // Web refresh token lives in an HTTP-only cookie. Dart cannot read it,
    // but withCredentials=true makes the browser store and send it.
    client.withCredentials = true;

    _browserClient = client;
    debugPrint('✅ Browser HTTP client (credentials) initialized');
    return client;
  }

  BrowserClient _getPlainBrowserClient() {
    return _plainBrowserClient ??= BrowserClient(); // withCredentials = false
  }

  IOClient _getMobileClient() {
    if (_client != null) return _client!;

    try {
      final httpClient = HttpClient();

      // TEMPORARY ONLY. Remove (or wrap in kDebugMode) before production.
      httpClient.badCertificateCallback =
          (X509Certificate cert, String host, int port) => true;

      httpClient.connectionTimeout = const Duration(seconds: 30);

      _client = IOClient(httpClient);
      debugPrint('✅ Mobile HTTP client initialized');
      return _client!;
    } catch (e) {
      debugPrint('❌ HTTP client error: $e');
      rethrow;
    }
  }

  bool _isOwnApi(Uri uri) =>
      uri.origin == Uri.parse(AppConstants.apiUrl).origin;

  // ============================================================
  // ENCRYPT / DECRYPT
  // ============================================================

  String _encryptRequestBody(Map<String, dynamic> bodyData) {
    try {
      final jsonString = jsonEncode(bodyData);
      final encryptedData = EncryptionHelper.encrypt(jsonString);
      return jsonEncode({'payload': encryptedData});
    } catch (e) {
      debugPrint('❌ Failed to encrypt request body: $e');
      return jsonEncode(bodyData);
    }
  }

  dynamic _decryptResponseBody(String responseBody) {
    try {
      final jsonResponse = jsonDecode(responseBody);

      if (jsonResponse is Map && jsonResponse.containsKey('payload')) {
        final encryptedPayload = jsonResponse['payload'];

        if (encryptedPayload is String &&
            encryptedPayload.isNotEmpty &&
            EncryptionHelper.isEncrypted(encryptedPayload)) {
          final decryptedBody = EncryptionHelper.decrypt(encryptedPayload);
          return jsonDecode(decryptedBody);
        }
      }

      return jsonResponse;
    } catch (e) {
      debugPrint('❌ Failed to decrypt/parse response: $e');
      return responseBody;
    }
  }

  Future<http.Response> _processResponse(http.Response response) async {
    final body = response.body;
    if (body.isEmpty) return response;

    try {
      final decryptedData = _decryptResponseBody(body);

      final newHeaders = Map<String, String>.from(response.headers)
        ..remove('content-length');

      return http.Response(
        decryptedData is String ? decryptedData : jsonEncode(decryptedData),
        response.statusCode,
        headers: newHeaders,
        request: response.request,
      );
    } catch (e) {
      debugPrint('❌ Failed to process response: $e');
      return response;
    }
  }

  // ============================================================
  // HEADERS / AUTH ENDPOINTS
  // ============================================================

  Map<String, String> _buildHeaders(String? token) {
    return {
      'Content-Type': 'application/json',
      'auth_token': token?.isNotEmpty == true ? token! : 'default_token',
    };
  }

  bool _isAuthEndpoint(String endpoint) {
    return endpoint == '/auth/signIn' ||
        endpoint == '/auth/verification' ||
        endpoint == '/auth/refreshToken' ||
        endpoint == '/auth/logout';
  }

  // ============================================================
  // REFRESH ACCESS TOKEN
  // ============================================================

  Future<String?> _refreshAccessToken() async {
    if (_refreshFuture != null) {
      debugPrint('⏳ Refresh already running. Waiting...');
      return await _refreshFuture!;
    }

    debugPrint('🔄 Starting token refresh...');
    _refreshFuture = _performRefresh();

    try {
      return await _refreshFuture!;
    } finally {
      _refreshFuture = null;
      debugPrint('🔓 Refresh lock released');
    }
  }

  Future<String?> _performRefresh() async {
    try {
      final response = await _sendRefreshRequest();
      debugPrint('🔄 Refresh status: ${response.statusCode}');

      if (response.statusCode != 200) {
        debugPrint('❌ Refresh failed: ${response.body}');
        return null;
      }

      dynamic decoded;
      try {
        decoded = jsonDecode(response.body);
      } catch (e) {
        debugPrint('❌ Invalid refresh response JSON: $e');
        return null;
      }

      dynamic newAccessToken;
      dynamic newRefreshToken;

      if (decoded is Map) {
        final data = decoded['data'];

        if (data is Map) {
          newAccessToken = data['accessToken'];
          newRefreshToken = data['refreshToken'];

          final tokens = data['tokens'];
          if (tokens is Map) {
            newAccessToken ??= tokens['accessToken'];
            newRefreshToken ??= tokens['refreshToken'];
          }
        }

        newAccessToken ??= decoded['accessToken'];
        newRefreshToken ??= decoded['refreshToken'];
      }

      if (newAccessToken == null || newAccessToken.toString().isEmpty) {
        debugPrint('❌ Refresh response does not contain accessToken');
        return null;
      }

      final accessToken = newAccessToken.toString();

      await SecureStorageHelper.saveAccessToken(accessToken);
      debugPrint('✅ New access token saved');

      // Mobile only: rotate the stored refresh token.
      if (!kIsWeb &&
          newRefreshToken != null &&
          newRefreshToken.toString().isNotEmpty) {
        await SecureStorageHelper.saveRefreshToken(newRefreshToken.toString());
        debugPrint('✅ New mobile refresh token saved');
      }

      // Web: never read/save a refresh token. The browser owns the cookie.
      return accessToken;
    } catch (e) {
      debugPrint('❌ Refresh token error: $e');
      return null;
    }
  }

  Future<http.Response> _sendRefreshRequest() async {
    final uri = Uri.parse('${AppConstants.apiUrl}/auth/refreshToken');

    late http.Response response;

    if (kIsWeb) {
      debugPrint('🌐 Sending web refresh request with browser cookies');

      response = await _getBrowserClient()
          .post(
        uri,
        headers: {'Content-Type': 'application/json'},
        body: _encryptRequestBody({}), // passes the decrypt middleware; the cookie still carries the token
      ).timeout(const Duration(seconds: 60));
    } else {
      final refreshToken = await SecureStorageHelper.getRefreshToken();

      if (refreshToken == null || refreshToken.isEmpty) {
        debugPrint('❌ No refresh token found in secure storage');
        throw Exception('Refresh token not found');
      }

      response = await _getMobileClient().post(
        uri,
        headers: {'Content-Type': 'application/json'},
        body: _encryptRequestBody({'refreshToken': refreshToken}),
      ).timeout(const Duration(seconds: 60));
    }

    return await _processResponse(response);
  }

  // ============================================================
  // SESSION: RESTORE / LOGOUT / EXPIRED
  // ============================================================

  /// Call once on app start.
  ///
  /// Web:    uses the HTTP-only cookie to get a fresh access token.
  /// Mobile: uses the refresh token from secure storage.
  ///
  /// Returns true if a valid session was restored.
  Future<bool> tryRestoreSession() async {
    final token = await _refreshAccessToken();
    return token != null && token.isNotEmpty;
  }

  /// Logs out on the server (clears the HTTP-only cookie on web)
  /// and wipes local storage. Never throws.
  Future<void> logout() async {
    try {
      if (kIsWeb) {
        final uri = Uri.parse('${AppConstants.apiUrl}/auth/logout');
        await _getBrowserClient()
            .post(uri, headers: {'Content-Type': 'application/json'})
            .timeout(const Duration(seconds: 30));
      }
    } catch (e) {
      debugPrint('❌ Logout request failed: $e');
    } finally {
      try {
        await SecureStorageHelper.clearAll();
      } catch (e) {
        debugPrint('❌ Failed to clear session: $e');
      }
    }
  }

  Future<void> _handleSessionExpired() async {
    if (_isLoggingOut) return;
    _isLoggingOut = true;

    debugPrint('🚪 Session expired. Logging out...');
    try {
      await logout();
      if (onSessionExpired != null) {
        await onSessionExpired!();
      }
    } finally {
      _isLoggingOut = false;
    }
  }

  // ============================================================
  // COMMON REQUEST
  // ============================================================

  Future<http.Response> _dispatch(
      http.Client client,
      String method,
      Uri uri,
      Map<String, String> headers,
      String? body,
      ) {
    switch (method) {
      case 'GET':
        return client.get(uri, headers: headers);
      case 'POST':
        return client.post(uri, headers: headers, body: body);
      case 'PUT':
        return client.put(uri, headers: headers, body: body);
      case 'DELETE':
        return client.delete(uri, headers: headers, body: body);
      default:
        throw UnsupportedError('HTTP method not supported: $method');
    }
  }

  Future<http.Response> _sendRequest({
    required String method,
    required String endpoint,
    required String? token,
    Map<String, dynamic>? bodyData,
    Map<String, String>? queryParams,
    String? type,
  }) async {

    final isFullUrl = type == 'MQTTCONFIG';
    final Uri uri = isFullUrl
        ? Uri.parse(endpoint)
        : Uri.parse('${AppConstants.apiUrl}$endpoint').replace(queryParameters: queryParams);

    final isExternal = isFullUrl && !_isOwnApi(uri);
    final headers = isExternal ? <String, String>{} : _buildHeaders(token);

    final String? body = bodyData == null ? null : _encryptRequestBody(bodyData);

    final http.Client client;

    if (kIsWeb) {
      // Cookies only for our own API. Other origins get a plain client.
      client = (!isFullUrl || _isOwnApi(uri))
          ? _getBrowserClient()
          : _getPlainBrowserClient();
    } else {
      client = _getMobileClient();
    }

    final response = await _dispatch(client, method, uri, headers, body)
        .timeout(const Duration(seconds: 60));

    return await _processResponse(response);
  }

  // ============================================================
  // REQUEST + REFRESH + RETRY
  // ============================================================

  Future<http.Response> _requestWithRefresh({
    required String method,
    required String endpoint,
    Map<String, dynamic>? bodyData,
    Map<String, String>? queryParams,
    String? type,
    bool isRetry = false,
    String? retryToken,
  }) async {
    final token = retryToken ?? await SecureStorageHelper.getToken();

    final response = await _sendRequest(
      method: method,
      endpoint: endpoint,
      token: token,
      bodyData: bodyData,
      queryParams: queryParams,
      type: type,
    );

    if (response.statusCode != 401) return response;

    if (_isAuthEndpoint(endpoint)) return response;

    if (isRetry) {
      await _handleSessionExpired();
      return response;
    }

    debugPrint('⚠️ API returned 401: $endpoint');

    final newAccessToken = await _refreshAccessToken();

    if (newAccessToken == null || newAccessToken.isEmpty) {
      await _handleSessionExpired();
      return response;
    }

    debugPrint('🔁 Retrying API request: $endpoint');

    return await _requestWithRefresh(
      method: method,
      endpoint: endpoint,
      bodyData: bodyData,
      queryParams: queryParams,
      type: type,
      isRetry: true,
      retryToken: newAccessToken,
    );
  }

  // ============================================================
  // PUBLIC API
  // ============================================================

  @override
  Future<http.Response> getRequest(
      String endpoint, {
        String? type,
        Map<String, String>? queryParams,
      }) async {
    try {
      return await _requestWithRefresh(
        method: 'GET',
        endpoint: endpoint,
        type: type,
        queryParams: queryParams,
      );
    } catch (e) {
      debugPrint('❌ GET request error: $e');
      rethrow;
    }
  }

  @override
  Future<http.Response> postRequest(
      String endpoint,
      Map<String, dynamic> bodyData,
      ) async {
    try {
      return await _requestWithRefresh(
        method: 'POST',
        endpoint: endpoint,
        bodyData: bodyData,
      );
    } catch (e) {
      debugPrint('❌ POST request error: $e');
      rethrow;
    }
  }

  @override
  Future<http.Response> putRequest(
      String endpoint,
      Map<String, dynamic> bodyData,
      ) async {
    try {
      return await _requestWithRefresh(
        method: 'PUT',
        endpoint: endpoint,
        bodyData: bodyData,
      );
    } catch (e) {
      debugPrint('❌ PUT request error: $e');
      rethrow;
    }
  }

  @override
  Future<http.Response> deleteRequest(
      String endpoint,
      Map<String, dynamic> bodyData,
      ) async {
    try {
      return await _requestWithRefresh(
        method: 'DELETE',
        endpoint: endpoint,
        bodyData: bodyData,
      );
    } catch (e) {
      debugPrint('❌ DELETE request error: $e');
      rethrow;
    }
  }

  // ============================================================
  // RESPONSE HELPERS
  // ============================================================

  static int? extractInnerCode(http.Response response) {
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map && decoded['code'] != null) {
        return int.tryParse(decoded['code'].toString());
      }
    } catch (_) {}
    return null;
  }

  static bool isSuccess(http.Response response) {
    final code = extractInnerCode(response);

    if (code == null) {
      return response.statusCode >= 200 && response.statusCode < 300;
    }
    return code >= 200 && code < 300;
  }

  static String extractErrorMessage(http.Response response) {
    try {
      final decoded = jsonDecode(response.body);

      if (decoded is Map) {
        final errors = decoded['errors'];

        if (errors is List && errors.isNotEmpty) {
          final first = errors.first;
          if (first is Map && first['msg'] != null) {
            return first['msg'].toString();
          }
        }

        if (decoded['message'] != null) {
          return decoded['message'].toString();
        }
      }

      return 'Something went wrong. Please try again.';
    } catch (_) {
      return 'Something went wrong. Please try again.';
    }
  }

  // ============================================================
  // CLEANUP
  // ============================================================

  void dispose() {
    debugPrint('🛑 HttpService disposed: ${identityHashCode(this)}');

    _client?.close();
    _client = null;

    _browserClient?.close();
    _browserClient = null;

    _plainBrowserClient?.close();
    _plainBrowserClient = null;

    _refreshFuture = null;
  }
}


/*
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import '../utils/constants.dart';
import '../utils/helpers/encryption_helper.dart';
import '../utils/secure_storage_helper.dart';
import 'api_service.dart';

class HttpService implements ApiService {
  IOClient? _client;

  HttpService() {
    EncryptionHelper.init();
  }

  // ------------------------------------------------------------
  // SSL CLIENT - Use Server Certificate as Client Certificate
  // ------------------------------------------------------------
  Future<IOClient> _getClient1() async {
    if (_client != null) {
      return _client!;
    }

    // DEVELOPMENT ONLY - Complete SSL bypass
    final httpClient = HttpClient();
    httpClient.badCertificateCallback = (cert, host, port) => true;

    _client = IOClient(httpClient);
    print('⚠️ DEVELOPMENT MODE: SSL verification disabled');
    return _client!;
  }

  Future<IOClient> _getClient() async {
    if (_client != null) return _client!;

    try {
      final httpClient = HttpClient();

      // Temp — certificate bypass
      httpClient.badCertificateCallback =
          (X509Certificate cert, String host, int port) => true;

      httpClient.connectionTimeout = const Duration(seconds: 30);
      _client = IOClient(httpClient);

      print('✅ Simple client initialized');
      return _client!;
    } catch (e) {
      print('❌ Client error: $e');
      rethrow;
    }
  }

  // ------------------------------------------------------------
  // REQUEST ENCRYPTION
  // ------------------------------------------------------------
  String _encryptRequestBody(Map<String, dynamic> bodyData) {
    try {
      final jsonString = jsonEncode(bodyData);
      final encryptedData = EncryptionHelper.encrypt(jsonString);
      return jsonEncode({'payload': encryptedData});
    } catch (e) {
      print('❌ Failed to encrypt request body: $e');
      return jsonEncode(bodyData);
    }
  }

  // ------------------------------------------------------------
  // RESPONSE DECRYPTION
  // ------------------------------------------------------------
  dynamic _decryptResponseBody(String responseBody) {
    try {
      final jsonResponse = jsonDecode(responseBody);

      if (jsonResponse is Map && jsonResponse.containsKey('payload')) {
        final encryptedPayload = jsonResponse['payload'] as String;

        if (encryptedPayload.isNotEmpty &&
            EncryptionHelper.isEncrypted(encryptedPayload)) {
          final decryptedBody = EncryptionHelper.decrypt(encryptedPayload);
          return jsonDecode(decryptedBody);
        }
      }

      return jsonResponse;
    } catch (e) {
      print('❌ Failed to decrypt/parse response: $e');
      return responseBody;
    }
  }

  // ------------------------------------------------------------
  // PROCESS RESPONSE
  // ------------------------------------------------------------
  Future<http.Response> _processResponse(http.Response response) async {
    final body = response.body;

    if (body.isEmpty) {
      return response;
    }

    try {
      final decryptedData = _decryptResponseBody(body);

      final newHeaders = Map<String, String>.from(response.headers)
        ..remove('content-length');

      return http.Response(
        decryptedData is String ? decryptedData : jsonEncode(decryptedData),
        response.statusCode,
        headers: newHeaders,
        request: response.request,
      );
    } catch (e) {
      print('❌ Failed to process response: $e');
      return response;
    }
  }

  // ------------------------------------------------------------
  // COMMON HEADERS
  // ------------------------------------------------------------
  Map<String, String> _buildHeaders(String? token) {
    return {
      'Content-Type': 'application/json',
      'auth_token': token?.isNotEmpty == true ? token! : 'default_token',
    };
  }

  // ------------------------------------------------------------
  // RESPONSE HELPERS
  // ------------------------------------------------------------
  static int? extractInnerCode(http.Response response) {
    try {
      final decoded = jsonDecode(response.body);

      if (decoded is Map && decoded['code'] != null) {
        return int.tryParse(decoded['code'].toString());
      }
    } catch (_) {}

    return null;
  }

  static bool isSuccess(http.Response response) {
    final code = extractInnerCode(response);

    if (code == null) {
      return response.statusCode >= 200 && response.statusCode < 300;
    }

    return code >= 200 && code < 300;
  }

  static String extractErrorMessage(http.Response response) {
    try {
      final decoded = jsonDecode(response.body);

      if (decoded is Map) {
        final errors = decoded['errors'];

        if (errors is List && errors.isNotEmpty) {
          final first = errors.first;

          if (first is Map && first['msg'] != null) {
            return first['msg'].toString();
          }
        }

        if (decoded['message'] != null) {
          return decoded['message'].toString();
        }
      }

      return 'Something went wrong. Please try again.';
    } catch (_) {
      return 'Something went wrong. Please try again.';
    }
  }

  // ------------------------------------------------------------
  // GET
  // ------------------------------------------------------------
  @override
  Future<http.Response> getRequest(
      String endpoint, {
        String? type,
        Map<String, String>? queryParams,
      }) async {
    final token = await SecureStorageHelper.getToken();

    final headers = _buildHeaders(token);

    if (type == 'MQTTCONFIG') {
      final response = await http.get(
        Uri.parse(endpoint),
        headers: headers,
      );
      return _processResponse(response);
    }

    final uri = Uri.parse(
      '${AppConstants.apiUrl}$endpoint',
    ).replace(
      queryParameters: queryParams,
    );

    late http.Response response;

    if (kIsWeb) {
      response = await http.get(
        uri,
        headers: headers,
      ).timeout(
        const Duration(seconds: 60),
      );
    } else {
      final client = await _getClient();

      response = await client.get(
        uri,
        headers: headers,
      ).timeout(
        const Duration(seconds: 60),
      );
    }

    return _processResponse(response);
  }

  // ------------------------------------------------------------
  // POST
  // ------------------------------------------------------------
  @override
  Future<http.Response> postRequest(
      String endpoint,
      Map<String, dynamic> bodyData,
      ) async {
    final token = await SecureStorageHelper.getToken();

    final headers = _buildHeaders(token);

    final encryptedBody = _encryptRequestBody(bodyData);

    final uri = Uri.parse(
      '${AppConstants.apiUrl}$endpoint',
    );

    try {
      late http.Response response;

      if (kIsWeb) {
        response = await http
            .post(
          uri,
          headers: headers,
          body: encryptedBody,
        )
            .timeout(
          const Duration(seconds: 60),
        );
      } else {
        final client = await _getClient();

        response = await client
            .post(
          uri,
          headers: headers,
          body: encryptedBody,
        )
            .timeout(
          const Duration(seconds: 60),
        );
      }

      return _processResponse(response);
    } catch (e) {
      print('❌ POST request error: $e');
      rethrow;
    }
  }

  // ------------------------------------------------------------
  // PUT
  // ------------------------------------------------------------
  @override
  Future<http.Response> putRequest(
      String endpoint,
      Map<String, dynamic> bodyData,
      ) async {
    final token = await SecureStorageHelper.getToken();

    final headers = _buildHeaders(token);

    final encryptedBody = _encryptRequestBody(bodyData);

    final uri = Uri.parse(
      '${AppConstants.apiUrl}$endpoint',
    );

    try {
      late http.Response response;

      if (kIsWeb) {
        response = await http
            .put(
          uri,
          headers: headers,
          body: encryptedBody,
        )
            .timeout(
          const Duration(seconds: 60),
        );
      } else {
        final client = await _getClient();

        response = await client
            .put(
          uri,
          headers: headers,
          body: encryptedBody,
        )
            .timeout(
          const Duration(seconds: 60),
        );
      }

      return _processResponse(response);
    } catch (e) {
      print('❌ PUT request error: $e');
      rethrow;
    }
  }

  // ------------------------------------------------------------
  // DELETE
  // ------------------------------------------------------------
  @override
  Future<http.Response> deleteRequest(
      String endpoint,
      Map<String, dynamic> bodyData,
      ) async {
    final token = await SecureStorageHelper.getToken();

    final headers = _buildHeaders(token);

    final encryptedBody = _encryptRequestBody(bodyData);

    final uri = Uri.parse(
      '${AppConstants.apiUrl}$endpoint',
    );

    try {
      late http.Response response;

      if (kIsWeb) {
        response = await http
            .delete(
          uri,
          headers: headers,
          body: encryptedBody,
        )
            .timeout(
          const Duration(seconds: 60),
        );
      } else {
        final client = await _getClient();

        response = await client
            .delete(
          uri,
          headers: headers,
          body: encryptedBody,
        )
            .timeout(
          const Duration(seconds: 60),
        );
      }

      return _processResponse(response);
    } catch (e) {
      print('❌ DELETE request error: $e');
      rethrow;
    }
  }

  // ------------------------------------------------------------
  // CLEANUP
  // ------------------------------------------------------------
  void dispose() {
    _client?.close();
    _client = null;
  }
}

*/
/*
import 'package:http/http.dart' as http;
import 'dart:convert';
import '../utils/constants.dart';
import '../utils/helpers/encryption_helper.dart';
import '../utils/secure_storage_helper.dart';
import 'api_service.dart';


class HttpService implements ApiService {

  // Initialize encryption helper
  HttpService() {
    EncryptionHelper.init();
  }

  // Helper method to encrypt request body
  String _encryptRequestBody(Map<String, dynamic> bodyData) {
    try {
      final jsonString = jsonEncode(bodyData);
      final encryptedData = EncryptionHelper.encrypt(jsonString);
      return jsonEncode({'payload': encryptedData});
    } catch (e) {
      print('❌ Failed to encrypt request body: $e');
      return jsonEncode(bodyData);
    }
  }

  // Helper method to decrypt response body
  dynamic _decryptResponseBody(String responseBody) {
    try {
      // Parse the response JSON
      final jsonResponse = jsonDecode(responseBody);

      // Check if response has a payload field
      if (jsonResponse is Map && jsonResponse.containsKey('payload')) {
        final encryptedPayload = jsonResponse['payload'] as String;

        if (encryptedPayload.isNotEmpty && EncryptionHelper.isEncrypted(encryptedPayload)) {
          final decryptedBody = EncryptionHelper.decrypt(encryptedPayload);
          // Parse the decrypted JSON string
          return jsonDecode(decryptedBody);
        }
      }

      // If no payload field or not encrypted, return original response
      return jsonResponse;
    } catch (e) {
      print('❌ Failed to decrypt/parse response: $e');
      return responseBody;
    }
  }

  // Helper method to process response (decrypt if needed)
  Future<http.Response> _processResponse(http.Response response) async {

    final body = response.body;

    if (body.isEmpty) {
      return response;
    }

    try {
      final decryptedData = _decryptResponseBody(body);

      final newHeaders = Map<String, String>.from(response.headers)
        ..remove('content-length');

      return http.Response(
        decryptedData is String ? decryptedData : jsonEncode(decryptedData),
        response.statusCode,
        headers: newHeaders,
        request: response.request,
      );
    } catch (e) {
      print('❌ Failed to process response: $e');
      return response;
    }
  }

  // ---------------------------------------------------------------------
  // Helpers for reading the decrypted body's inner "code"/"message" so the
  // UI can show a proper alert, e.g.:
  static int? extractInnerCode(http.Response response) {
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map && decoded['code'] != null) {
        return int.tryParse(decoded['code'].toString());
      }
    } catch (e) {
      // ignore, fall through to null
    }
    return null;
  }

  // True if the inner code represents success (2xx range).
  // Falls back to the raw HTTP status if no inner code is present.
  static bool isSuccess(http.Response response) {
    final code = extractInnerCode(response);
    if (code == null) {
      return response.statusCode >= 200 && response.statusCode < 300;
    }
    return code >= 200 && code < 300;
  }

  // Extracts a human-readable message for display in an alert/snackbar.
  // Prefers the first field-level validation message (more specific),
  static String extractErrorMessage(http.Response response) {
    try {
      final decoded = jsonDecode(response.body);

      if (decoded is Map) {
        final errors = decoded['errors'];
        if (errors is List && errors.isNotEmpty) {
          final first = errors.first;
          if (first is Map && first['msg'] != null) {
            return first['msg'].toString();
          }
        }

        if (decoded['message'] != null) {
          return decoded['message'].toString();
        }
      }

      return 'Something went wrong. Please try again.';
    } catch (e) {
      return 'Something went wrong. Please try again.';
    }
  }

  @override
  Future<http.Response> getRequest(String endpoint, {String? type, Map<String, String>? queryParams}) async {
    final token = await SecureStorageHelper.getToken();
    final uri = Uri.parse('${AppConstants.apiUrl}$endpoint').replace(queryParameters: queryParams);

    final headers = {
      'Content-Type': 'application/json',
      'auth_token': token?.isNotEmpty == true ? token! : 'default_token',
    };

    http.Response response = type == 'MQTTCONFIG'
        ? await http.get(Uri.parse(endpoint), headers: headers)
        : await http.get(uri, headers: headers);

    return await _processResponse(response);
  }

  @override
  Future<http.Response> postRequest(String endpoint, Map<String, dynamic> bodyData) async {
    final token = await SecureStorageHelper.getToken();

    final headers = {
      'Content-Type': 'application/json',
      'auth_token': token?.isNotEmpty == true ? token! : 'default_token',
    };

    // Encrypt the request body
    final encryptedBody = _encryptRequestBody(bodyData);

    try {
      http.Response response = await http.post(
        Uri.parse('${AppConstants.apiUrl}$endpoint'),
        headers: headers,
        body: encryptedBody,
      ).timeout(const Duration(seconds: 60));

      return await _processResponse(response);
    } catch (e) {
      print('Request error: $e');
      rethrow;
    }
  }

  @override
  Future<http.Response> putRequest(String endpoint, Map<String, dynamic> bodyData) async {
    final token = await SecureStorageHelper.getToken();

    final headers = {
      'Content-Type': 'application/json',
      'auth_token': token?.isNotEmpty == true ? token! : 'default_token',
    };

    final encryptedBody = _encryptRequestBody(bodyData);

    try {
      http.Response response = await http.put(
        Uri.parse('${AppConstants.apiUrl}$endpoint'),
        headers: headers,
        body: encryptedBody,
      ).timeout(const Duration(seconds: 60));

      return await _processResponse(response);
    } catch (e) {
      print('Request error: $e');
      rethrow;
    }
  }

  @override
  Future<http.Response> deleteRequest(String endpoint, Map<String, dynamic> bodyData) async {
    final token = await SecureStorageHelper.getToken();

    final headers = {
      'Content-Type': 'application/json',
      'auth_token': token?.isNotEmpty == true ? token! : 'default_token',
    };

    final encryptedBody = _encryptRequestBody(bodyData);

    http.Response response = await http.delete(
      Uri.parse('${AppConstants.apiUrl}$endpoint'),
      headers: headers,
      body: encryptedBody,
    ).timeout(const Duration(seconds: 60));

    return await _processResponse(response);
  }
}*/

