import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../app/app.dart';
import 'secure_storage_helper.dart';
import 'routes.dart';

class AuthLogoutHelper {
  static bool _isLoggingOut = false;

  static Future<void> logout() async {
    if (_isLoggingOut) return;

    _isLoggingOut = true;

    try {
      await SecureStorageHelper.clearAll();

      final navigator = navigatorKey.currentState;

      if (navigator != null) {
        final route = kIsWeb ? Routes.login : Routes.loginOtp;

        navigator.pushNamedAndRemoveUntil(
          route,
              (route) => false,
        );
      }
    } finally {
      _isLoggingOut = false;
    }
  }
}