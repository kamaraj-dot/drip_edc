import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'http_service.dart';

class AIService {
  final HttpService _httpService = HttpService();

  Future<String> sendTextToAI(String text, String selectedLanguage) async {
    try {
      final response = await _httpService.postRequest(
        '/user/deviceList/aiAdvisory/get',
        {
          'text': text,
          'selectedLanguage': selectedLanguage,
        },
      );

      if (response.statusCode >= 200 && response.statusCode < 300) {
        final data = jsonDecode(response.body);
        if (data is Map && data['data'] != null) {
          final content = data['data']['content'] ?? data['data'];
          return content.toString();
        }
        if (data is Map && data['choices'] != null) {
          return data['choices'][0]['message']['content'].toString();
        }
        return 'Analysis completed successfully.';
      } else {
        debugPrint('AI service request failed with status: ${response.statusCode}');
        return 'Unable to complete crop advisory request at this time.';
      }
    } catch (e) {
      debugPrint('AI Service error: $e');
      return 'Unable to connect to crop advisory service.';
    }
  }
}
