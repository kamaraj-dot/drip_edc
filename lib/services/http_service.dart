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

    debugPrint(
      '🟢 HttpService CREATED: ${identityHashCode(this)}',
    );
  }

  static final HttpService _instance = HttpService._internal();

  factory HttpService() => _instance;

  // ============================================================
  // CLIENTS
  // ============================================================

  IOClient? _client;

  /// Flutter Web browser client.
  ///
  /// withCredentials = true allows the browser to send
  /// HTTP-only cookies with cross-origin requests.
  BrowserClient? _browserClient;

  // ============================================================
  // REFRESH CONTROL
  // ============================================================

  /// Single-flight refresh.
  ///
  /// If multiple API requests receive 401 at the same time,
  /// only ONE refresh request is sent.
  ///
  /// All other requests wait for the same Future.
  Future<String?>? _refreshFuture;

  /// Called when the session can no longer be refreshed.
  Future<void> Function()? onSessionExpired;

  // ============================================================
  // WEB HTTP CLIENT
  // ============================================================

  BrowserClient _getBrowserClient() {
    if (_browserClient != null) {
      return _browserClient!;
    }

    final client = BrowserClient();

    // IMPORTANT:
    //
    // On Web, the refresh token is stored as an HTTP-only cookie.
    //
    // Flutter/Dart cannot read an HTTP-only cookie.
    //
    // withCredentials=true tells the browser to automatically
    // include cookies when calling the API.
    client.withCredentials = true;

    _browserClient = client;

    debugPrint(
      '✅ Browser HTTP client initialized: '
          '${identityHashCode(this)}',
    );

    return client;
  }

  // ============================================================
  // MOBILE HTTP CLIENT
  // ============================================================

  IOClient _getMobileClient() {
    if (_client != null) {
      return _client!;
    }

    try {
      final httpClient = HttpClient();

      // TEMPORARY ONLY.
      //
      // Remove this in production.
      httpClient.badCertificateCallback =
          (X509Certificate cert, String host, int port) {
        return true;
      };

      httpClient.connectionTimeout =
      const Duration(seconds: 30);

      _client = IOClient(httpClient);

      debugPrint(
        '✅ Mobile HTTP client initialized',
      );

      return _client!;
    } catch (e) {
      debugPrint(
        '❌ HTTP client error: $e',
      );

      rethrow;
    }
  }

  // ============================================================
  // ENCRYPT REQUEST
  // ============================================================

  String _encryptRequestBody(
      Map<String, dynamic> bodyData,
      ) {
    try {
      final jsonString = jsonEncode(bodyData);

      final encryptedData =
      EncryptionHelper.encrypt(jsonString);

      return jsonEncode({
        'payload': encryptedData,
      });
    } catch (e) {
      debugPrint(
        '❌ Failed to encrypt request body: $e',
      );

      return jsonEncode(bodyData);
    }
  }

  // ============================================================
  // DECRYPT RESPONSE
  // ============================================================

  dynamic _decryptResponseBody(
      String responseBody,
      ) {
    try {
      final jsonResponse = jsonDecode(responseBody);

      if (jsonResponse is Map &&
          jsonResponse.containsKey('payload')) {
        final encryptedPayload =
        jsonResponse['payload'];

        if (encryptedPayload is String &&
            encryptedPayload.isNotEmpty &&
            EncryptionHelper.isEncrypted(
              encryptedPayload,
            )) {
          final decryptedBody =
          EncryptionHelper.decrypt(
            encryptedPayload,
          );

          return jsonDecode(decryptedBody);
        }
      }

      return jsonResponse;
    } catch (e) {
      debugPrint(
        '❌ Failed to decrypt/parse response: $e',
      );

      return responseBody;
    }
  }

  // ============================================================
  // PROCESS RESPONSE
  // ============================================================

  Future<http.Response> _processResponse(
      http.Response response,
      ) async {
    final body = response.body;

    if (body.isEmpty) {
      return response;
    }

    try {
      final decryptedData =
      _decryptResponseBody(body);

      final newHeaders =
      Map<String, String>.from(response.headers)
        ..remove('content-length');

      return http.Response(
        decryptedData is String
            ? decryptedData
            : jsonEncode(decryptedData),
        response.statusCode,
        headers: newHeaders,
        request: response.request,
      );
    } catch (e) {
      debugPrint(
        '❌ Failed to process response: $e',
      );

      return response;
    }
  }

  // ============================================================
  // HEADERS
  // ============================================================

  Map<String, String> _buildHeaders(
      String? token,
      ) {
    return {
      'Content-Type': 'application/json',
      'auth_token':
      token?.isNotEmpty == true
          ? token!
          : 'default_token',
    };
  }

  // ============================================================
  // AUTH ENDPOINT
  // ============================================================

  bool _isAuthEndpoint(
      String endpoint,
      ) {
    return endpoint == '/auth/signIn' ||
        endpoint == '/auth/verification' ||
        endpoint == '/auth/refreshToken';
  }

  // ============================================================
  // REFRESH ACCESS TOKEN
  // ============================================================

  Future<String?> _refreshAccessToken() async {
    // ----------------------------------------------------------
    // Another refresh is already running.
    // ----------------------------------------------------------

    if (_refreshFuture != null) {
      debugPrint(
        '⏳ Refresh already running. '
            'Waiting for existing refresh...',
      );

      return await _refreshFuture!;
    }

    debugPrint(
      '🔄 Starting token refresh...',
    );

    _refreshFuture = _performRefresh();

    try {
      return await _refreshFuture!;
    } finally {
      _refreshFuture = null;

      debugPrint(
        '🔓 Refresh lock released',
      );
    }
  }

  // ============================================================
  // ACTUAL REFRESH REQUEST
  // ============================================================

  Future<String?> _performRefresh() async {
    try {
      debugPrint(
        '🔄 Access token expired. '
            'Refreshing token...',
      );

      final response =
      await _sendRefreshRequest();

      debugPrint(
        '🔄 Refresh status: '
            '${response.statusCode}',
      );

      if (response.statusCode != 200) {
        debugPrint(
          '❌ Refresh failed: ${response.body}',
        );

        return null;
      }

      dynamic decoded;

      try {
        decoded = jsonDecode(response.body);
      } catch (e) {
        debugPrint(
          '❌ Invalid refresh response JSON: $e',
        );

        return null;
      }

      dynamic newAccessToken;
      dynamic newRefreshToken;

      // ========================================================
      // RESPONSE DATA
      // ========================================================

      if (decoded is Map) {
        final data = decoded['data'];

        if (data is Map) {
          // ----------------------------------------------------
          // data.accessToken
          // ----------------------------------------------------

          newAccessToken =
          data['accessToken'];

          newRefreshToken =
          data['refreshToken'];

          // ----------------------------------------------------
          // data.tokens.accessToken
          // ----------------------------------------------------

          final tokens =
          data['tokens'];

          if (tokens is Map) {
            newAccessToken ??=
            tokens['accessToken'];

            newRefreshToken ??=
            tokens['refreshToken'];
          }
        }

        // ------------------------------------------------------
        // Root-level tokens
        // ------------------------------------------------------

        newAccessToken ??=
        decoded['accessToken'];

        newRefreshToken ??=
        decoded['refreshToken'];
      }

      // ========================================================
      // CHECK ACCESS TOKEN
      // ========================================================

      if (newAccessToken == null ||
          newAccessToken.toString().isEmpty) {
        debugPrint(
          '❌ Refresh response does not '
              'contain accessToken',
        );

        return null;
      }

      final accessToken =
      newAccessToken.toString();

      // ========================================================
      // SAVE NEW ACCESS TOKEN
      // ========================================================

      await SecureStorageHelper.saveAccessToken(
        accessToken,
      );

      debugPrint(
        '✅ New access token saved',
      );

      // ========================================================
      // MOBILE REFRESH TOKEN ROTATION
      // ========================================================

      if (!kIsWeb &&
          newRefreshToken != null &&
          newRefreshToken.toString().isNotEmpty) {
        await SecureStorageHelper.saveRefreshToken(
          newRefreshToken.toString(),
        );

        debugPrint(
          '✅ New mobile refresh token saved',
        );
      }

      // ========================================================
      // WEB
      // ========================================================
      //
      // DO NOT read or save refreshToken on Web.
      //
      // The browser manages the HTTP-only cookie.
      // ========================================================

      if (kIsWeb) {
        debugPrint(
          '🌐 Web refresh cookie remains '
              'browser-managed',
        );
      }

      return accessToken;
    } catch (e) {
      debugPrint(
        '❌ Refresh token error: $e',
      );

      return null;
    }
  }

  // ============================================================
  // SEND REFRESH REQUEST
  // ============================================================

  Future<http.Response> _sendRefreshRequest() async {
    final uri = Uri.parse(
      '${AppConstants.apiUrl}/auth/refreshToken',
    );

    late http.Response response;

    // ==========================================================
    // WEB
    // ==========================================================
    //
    // IMPORTANT:
    //
    // DO NOT send:
    //
    // body: _encryptRequestBody({})
    //
    // DO NOT send:
    //
    // body: _encryptRequestBody({
    //   'refreshToken': ...
    // })
    //
    // The refresh token is an HTTP-only browser cookie.
    //
    // BrowserClient + withCredentials=true causes the browser
    // to automatically attach the cookie.
    // ==========================================================

    if (kIsWeb) {
      final client =
      _getBrowserClient();

      debugPrint(
        '🌐 Sending Web refresh request '
            'with browser cookies',
      );

      response = await client
          .post(
        uri,
        headers: {
          'Content-Type':
          'application/json',
        },
      )
          .timeout(
        const Duration(seconds: 60),
      );
    }

    // ==========================================================
    // MOBILE
    // ==========================================================

    else {
      final refreshToken =
      await SecureStorageHelper
          .getRefreshToken();

      if (refreshToken == null ||
          refreshToken.isEmpty) {
        debugPrint(
          '❌ No refresh token found '
              'in secure storage',
        );

        throw Exception(
          'Refresh token not found',
        );
      }

      debugPrint(
        '📱 Mobile refresh token found',
      );

      final client =
      _getMobileClient();

      response = await client
          .post(
        uri,
        headers: {
          'Content-Type':
          'application/json',
        },
        body: _encryptRequestBody({
          'refreshToken':
          refreshToken,
        }),
      )
          .timeout(
        const Duration(seconds: 60),
      );
    }

    return await _processResponse(
      response,
    );
  }

  // ============================================================
  // SESSION EXPIRED
  // ============================================================

  Future<void> _handleSessionExpired() async {
    debugPrint(
      '🚪 Session expired. Logging out...',
    );

    try {
      await SecureStorageHelper.clearAll();
    } catch (e) {
      debugPrint(
        '❌ Failed to clear session: $e',
      );
    }

    if (onSessionExpired != null) {
      await onSessionExpired!();
    }
  }

  // ============================================================
  // COMMON REQUEST
  // ============================================================

  Future<http.Response> _sendRequest({
    required String method,
    required String endpoint,
    required String? token,
    Map<String, dynamic>? bodyData,
    Map<String, String>? queryParams,
    String? type,
  }) async {
    final headers =
    _buildHeaders(token);

    // ==========================================================
    // MQTT CONFIG / FULL URL
    // ==========================================================

    if (type == 'MQTTCONFIG') {
      final uri =
      Uri.parse(endpoint);

      if (kIsWeb) {
        final client =
        _getBrowserClient();

        switch (method) {
          case 'GET':
            final response =
            await client.get(
              uri,
              headers: headers,
            );

            return await _processResponse(
              response,
            );

          case 'POST':
            final response =
            await client.post(
              uri,
              headers: headers,
              body: bodyData == null
                  ? null
                  : _encryptRequestBody(
                bodyData,
              ),
            );

            return await _processResponse(
              response,
            );

          case 'PUT':
            final response =
            await client.put(
              uri,
              headers: headers,
              body: bodyData == null
                  ? null
                  : _encryptRequestBody(
                bodyData,
              ),
            );

            return await _processResponse(
              response,
            );

          case 'DELETE':
            final response =
            await client.delete(
              uri,
              headers: headers,
              body: bodyData == null
                  ? null
                  : _encryptRequestBody(
                bodyData,
              ),
            );

            return await _processResponse(
              response,
            );

          default:
            throw UnsupportedError(
              'HTTP method not supported: $method',
            );
        }
      } else {
        final client =
        _getMobileClient();

        switch (method) {
          case 'GET':
            final response =
            await client.get(
              uri,
              headers: headers,
            );

            return await _processResponse(
              response,
            );

          case 'POST':
            final response =
            await client.post(
              uri,
              headers: headers,
              body: bodyData == null
                  ? null
                  : _encryptRequestBody(
                bodyData,
              ),
            );

            return await _processResponse(
              response,
            );

          case 'PUT':
            final response =
            await client.put(
              uri,
              headers: headers,
              body: bodyData == null
                  ? null
                  : _encryptRequestBody(
                bodyData,
              ),
            );

            return await _processResponse(
              response,
            );

          case 'DELETE':
            final response =
            await client.delete(
              uri,
              headers: headers,
              body: bodyData == null
                  ? null
                  : _encryptRequestBody(
                bodyData,
              ),
            );

            return await _processResponse(
              response,
            );

          default:
            throw UnsupportedError(
              'HTTP method not supported: $method',
            );
        }
      }
    }

    // ==========================================================
    // NORMAL API URL
    // ==========================================================

    final uri = Uri.parse(
      '${AppConstants.apiUrl}$endpoint',
    ).replace(
      queryParameters: queryParams,
    );

    final encryptedBody =
    bodyData == null
        ? null
        : _encryptRequestBody(
      bodyData,
    );

    late http.Response response;

    // ==========================================================
    // WEB
    // ==========================================================

    if (kIsWeb) {
      final client =
      _getBrowserClient();

      switch (method) {
        case 'GET':
          response = await client
              .get(
            uri,
            headers: headers,
          )
              .timeout(
            const Duration(seconds: 60),
          );
          break;

        case 'POST':
          response = await client
              .post(
            uri,
            headers: headers,
            body: encryptedBody,
          )
              .timeout(
            const Duration(seconds: 60),
          );
          break;

        case 'PUT':
          response = await client
              .put(
            uri,
            headers: headers,
            body: encryptedBody,
          )
              .timeout(
            const Duration(seconds: 60),
          );
          break;

        case 'DELETE':
          response = await client
              .delete(
            uri,
            headers: headers,
            body: encryptedBody,
          )
              .timeout(
            const Duration(seconds: 60),
          );
          break;

        default:
          throw UnsupportedError(
            'HTTP method not supported: $method',
          );
      }
    }

    // ==========================================================
    // MOBILE
    // ==========================================================

    else {
      final client =
      _getMobileClient();

      switch (method) {
        case 'GET':
          response = await client
              .get(
            uri,
            headers: headers,
          )
              .timeout(
            const Duration(seconds: 60),
          );
          break;

        case 'POST':
          response = await client
              .post(
            uri,
            headers: headers,
            body: encryptedBody,
          )
              .timeout(
            const Duration(seconds: 60),
          );
          break;

        case 'PUT':
          response = await client
              .put(
            uri,
            headers: headers,
            body: encryptedBody,
          )
              .timeout(
            const Duration(seconds: 60),
          );
          break;

        case 'DELETE':
          response = await client
              .delete(
            uri,
            headers: headers,
            body: encryptedBody,
          )
              .timeout(
            const Duration(seconds: 60),
          );
          break;

        default:
          throw UnsupportedError(
            'HTTP method not supported: $method',
          );
      }
    }

    return await _processResponse(
      response,
    );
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
    final token =
        retryToken ??
            await SecureStorageHelper.getToken();

    final response =
    await _sendRequest(
      method: method,
      endpoint: endpoint,
      token: token,
      bodyData: bodyData,
      queryParams: queryParams,
      type: type,
    );

    // ==========================================================
    // NOT 401
    // ==========================================================

    if (response.statusCode != 401) {
      return response;
    }

    // ==========================================================
    // AUTH ENDPOINT
    // ==========================================================

    if (_isAuthEndpoint(endpoint)) {
      return response;
    }

    // ==========================================================
    // RETRY ALREADY DONE
    // ==========================================================

    if (isRetry) {
      await _handleSessionExpired();

      return response;
    }

    debugPrint(
      '⚠️ API returned 401: $endpoint',
    );

    // ==========================================================
    // REFRESH
    // ==========================================================

    final newAccessToken =
    await _refreshAccessToken();

    if (newAccessToken == null ||
        newAccessToken.isEmpty) {
      await _handleSessionExpired();

      return response;
    }

    // ==========================================================
    // RETRY ORIGINAL REQUEST
    // ==========================================================

    debugPrint(
      '🔁 Retrying API request: $endpoint',
    );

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
  // GET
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
      debugPrint(
        '❌ GET request error: $e',
      );

      rethrow;
    }
  }

  // ============================================================
  // POST
  // ============================================================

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
      debugPrint(
        '❌ POST request error: $e',
      );

      rethrow;
    }
  }

  // ============================================================
  // PUT
  // ============================================================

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
      debugPrint(
        '❌ PUT request error: $e',
      );

      rethrow;
    }
  }

  // ============================================================
  // DELETE
  // ============================================================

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
      debugPrint(
        '❌ DELETE request error: $e',
      );

      rethrow;
    }
  }

  // ============================================================
  // RESPONSE HELPERS
  // ============================================================

  static int? extractInnerCode(
      http.Response response,
      ) {
    try {
      final decoded =
      jsonDecode(response.body);

      if (decoded is Map &&
          decoded['code'] != null) {
        return int.tryParse(
          decoded['code'].toString(),
        );
      }
    } catch (_) {}

    return null;
  }

  // ============================================================
  // SUCCESS
  // ============================================================

  static bool isSuccess(
      http.Response response,
      ) {
    final code =
    extractInnerCode(response);

    if (code == null) {
      return response.statusCode >= 200 &&
          response.statusCode < 300;
    }

    return code >= 200 &&
        code < 300;
  }

  // ============================================================
  // ERROR MESSAGE
  // ============================================================

  static String extractErrorMessage(
      http.Response response,
      ) {
    try {
      final decoded =
      jsonDecode(response.body);

      if (decoded is Map) {
        final errors =
        decoded['errors'];

        if (errors is List &&
            errors.isNotEmpty) {
          final first =
              errors.first;

          if (first is Map &&
              first['msg'] != null) {
            return first['msg']
                .toString();
          }
        }

        if (decoded['message'] != null) {
          return decoded['message']
              .toString();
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
    debugPrint(
      '🛑 HttpService disposed: '
          '${identityHashCode(this)}',
    );

    _client?.close();
    _client = null;

    _browserClient?.close();
    _browserClient = null;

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

