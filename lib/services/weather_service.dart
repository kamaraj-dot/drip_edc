import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'http_service.dart';

class WeatherService {
  final HttpService _httpService = HttpService();

  Future<Map<String, dynamic>> fetchWeather({String? city, double? lat, double? lon}) async {
    try {
      final bodyData = <String, dynamic>{};
      if (city != null && city.isNotEmpty) {
        bodyData['city'] = city;
      }
      if (lat != null && lon != null) {
        bodyData['lat'] = lat;
        bodyData['lon'] = lon;
      }

      final response = await _httpService.postRequest(
        '/user/live/weather/get',
        bodyData,
      );

      if (response.statusCode >= 200 && response.statusCode < 300) {
        final data = jsonDecode(response.body);
        if (data is Map && data['data'] != null) {
          return Map<String, dynamic>.from(data['data']);
        }
        if (data is Map) {
          return Map<String, dynamic>.from(data);
        }
      }

      return {
        'statusCode': '${response.statusCode}',
        'message': 'Failed to fetch weather data from backend.',
      };
    } catch (e) {
      debugPrint('WeatherService fetchWeather error: $e');
      return {
        'statusCode': '500',
        'message': 'Weather service connection error.',
      };
    }
  }

  Future<List<Map<String, dynamic>>> fetchWeatherForecast({String? city, double? lat, double? lon}) async {
    try {
      final bodyData = <String, dynamic>{};
      if (city != null && city.isNotEmpty) {
        bodyData['city'] = city;
      }
      if (lat != null && lon != null) {
        bodyData['lat'] = lat;
        bodyData['lon'] = lon;
      }

      final response = await _httpService.postRequest(
        '/user/log/weatherHourly/get',
        bodyData,
      );

      if (response.statusCode >= 200 && response.statusCode < 300) {
        final data = jsonDecode(response.body);
        if (data is Map && data['data'] is List) {
          return List<Map<String, dynamic>>.from(data['data']);
        }
        if (data is List) {
          return List<Map<String, dynamic>>.from(data);
        }
      }

      return [];
    } catch (e) {
      debugPrint('WeatherService fetchWeatherForecast error: $e');
      return [];
    }
  }

  Future<Map<String, dynamic>> fetchSoilData({required double lat, required double lon}) async {
    throw UnimplementedError('Soil data integration not implemented');
  }
}
