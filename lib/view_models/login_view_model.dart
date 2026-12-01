import 'dart:convert';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';

import '../repository/repository.dart';
import '../utils/secure_storage_helper.dart';

class LoginViewModel extends ChangeNotifier {
  bool isLoading = false;
  String errorMessage = "";

  String countryCode = '91';

  late TextEditingController mobileNoController;
  late TextEditingController passwordController;

  bool isObscure = true;

  final ApiRepository repository;
  final Function(String) onLoginSuccess;

  LoginViewModel({
    required this.repository,
    required this.onLoginSuccess,
  }) {
    initState();
  }

// ============================================================
// INIT
// ============================================================

  void initState() {
    mobileNoController = TextEditingController();
    passwordController = TextEditingController();
  }

// ============================================================
// PASSWORD VISIBILITY
// ============================================================

  void onIsObscureChanged() {
    isObscure = !isObscure;
    notifyListeners();
  }

// ============================================================
// LOGIN
// ============================================================

  Future<void> login() async {
// ----------------------------------------------------------
// FIREBASE DEVICE TOKEN
// ----------------------------------------------------------

    if (!kIsWeb) {
      final messaging = FirebaseMessaging.instance;

      await messaging.getToken().then((String? token) async {
        if (token != null && token.isNotEmpty) {
          await SecureStorageHelper.saveDeviceToken(token);
        }
      });
    }

    final deviceToken = await SecureStorageHelper.getDeviceToken();

// ----------------------------------------------------------
// LOADING
// ----------------------------------------------------------

    isLoading = true;
    errorMessage = "";
    notifyListeners();

    try {
// --------------------------------------------------------
// INPUT
// --------------------------------------------------------

      final mobileNumber = mobileNoController.text.trim();
      final password = passwordController.text.trim();

// --------------------------------------------------------
// VALIDATION
// --------------------------------------------------------

      if (mobileNumber.isEmpty || password.isEmpty) {
        isLoading = false;
        errorMessage = "Both fields are required!";
        notifyListeners();
        return;
      }

      if (mobileNumber.length < 6 || password.length < 5) {
        isLoading = false;
        errorMessage = "Invalid Mobile number or Password!";
        notifyListeners();
        return;
      }

      if (!kIsWeb && (deviceToken == null || deviceToken.isEmpty)) {
        isLoading = false;
        errorMessage = "Device token not generated";
        notifyListeners();
        return;
      }

      final cleanedCountryCode = countryCode.replaceAll("+", "");

      final Map<String, Object> body = {
        'countryCode': cleanedCountryCode,
        'mobileNumber': mobileNumber,
        'password': password,
        'deviceToken': deviceToken ?? '',
        'isMobile': kIsWeb ? false : true,
      };

      debugPrint('🔐 Login platform: ${kIsWeb ? 'WEB' : 'MOBILE'}');

      final response = await repository.checkLoginAuth(body);

      debugPrint('🔐 Login status: ${response.statusCode}');
      debugPrint('🔐 Login headers: ${response.headers}');

      final data = jsonDecode(response.body);

      debugPrint('🔐 Login response: ${response.body}');


      if (response.statusCode == 200) {
        final userData = data['data']['user'];
        final tokenData = data['data']['tokens'];

        final accessToken = tokenData['accessToken']?.toString();

        if (accessToken == null || accessToken.isEmpty) {
          isLoading = false;
          errorMessage = "Access token not received.";
          notifyListeners();
          return;
        }

// ------------------------------------------------------
// REFRESH TOKEN
// ------------------------------------------------------
//
// Web:
//   refresh token is stored in HTTP-only cookie.
//   Flutter does NOT read it.
//
// Mobile:
//   backend returns refreshToken.
//   Flutter stores it in secure storage.
// ------------------------------------------------------

        String? refreshToken;

        if (!kIsWeb) {
          refreshToken = tokenData['refreshToken']?.toString();

          if (refreshToken == null || refreshToken.isEmpty) {
            debugPrint('❌ Mobile login did not return refreshToken');

            isLoading = false;
            errorMessage = "Refresh token not received.";
            notifyListeners();
            return;
          }

          debugPrint('✅ Mobile refresh token received');
        } else {
          debugPrint('🌐 Web refresh token is expected in HTTP-only cookie');
        }

        await SecureStorageHelper.saveUserDetails(
          accessToken: accessToken,
          refreshToken: refreshToken,
          userId: userData['userId'],
          userName: userData['userName'],
          password: password,
          role: userData['userType'],
          countryCode: cleanedCountryCode,
          mobileNumber: mobileNumber,
          email: userData['email'],
          configPermission: userData['havePermissionToAccess'] ?? false,
        );

        debugPrint('✅ Login session saved successfully');

        isLoading = false;
        notifyListeners();

        onLoginSuccess(
          data['message']?.toString() ?? 'Login successful',
        );
      }
      else {
        isLoading = false;
        errorMessage = data['message']?.toString() ?? 'Login failed.';
        notifyListeners();
      }
    } catch (error, stackTrace) {
      debugPrint('❌ Login error: $error');
      debugPrint('❌ Login stack trace: $stackTrace');

      isLoading = false;
      errorMessage = 'Unable to login. Please try again.';
      notifyListeners();
    }
  }

  @override
  void dispose() {
    mobileNoController.dispose();
    passwordController.dispose();
    super.dispose();
  }
}