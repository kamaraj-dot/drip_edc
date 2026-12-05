import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import '../../../services/http_service.dart';

Future<LatLng?> getLatLngFromInput(String input) async {
  try {
    input = input.trim();
    if (input.isEmpty) return null;

    // 1️⃣ Google Maps URL (@lat,long)
    final regExp = RegExp(r'@(-?\d+\.\d+),(-?\d+\.\d+)');
    final match = regExp.firstMatch(input);

    if (match != null) {
      final lat = double.parse(match.group(1)!);
      final long = double.parse(match.group(2)!);
      return LatLng(lat, long);
    }

    // 2️⃣ Direct lat,long
    if (input.contains(",")) {
      final coords = input.split(",");
      if (coords.length == 2) {
        final lat = double.parse(coords[0].trim());
        final long = double.parse(coords[1].trim());
        return LatLng(lat, long);
      }
    }

    final dmsRegExp = RegExp(
      r"(\d+)[°\s]+(\d+)['\s]+(\d+(?:\.\d+)?)[""'\s]*([NSEW])",
      caseSensitive: false,
    );

    final matches = dmsRegExp.allMatches(input).toList();

    if (matches.length == 2) {
      double parseDMS(RegExpMatch m) {
        final degrees = double.parse(m.group(1)!);
        final minutes = double.parse(m.group(2)!);
        final seconds = double.parse(m.group(3)!);
        final direction = m.group(4)!.toUpperCase();

        double decimal = degrees + (minutes / 60) + (seconds / 3600);


        if (direction == 'S' || direction == 'W') {
          decimal *= -1;
        }

        return decimal;
      }

      final lat = parseDMS(matches[0]);
      final lng = parseDMS(matches[1]);

      return LatLng(lat, lng);
    }

    // 3️⃣ Area name → Backend Geocoding API / Geography API
    final httpService = HttpService();
    final response = await httpService.postRequest(
      '/user/geography/get',
      {'address': input},
    );

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body);
      if (data is Map && data["location"] != null) {
        final loc = data["location"];
        return LatLng(
          double.parse(loc["lat"].toString()),
          double.parse(loc["lng"].toString()),
        );
      }
      if (data is Map && data["results"] != null && (data["results"] as List).isNotEmpty) {
        final location = data["results"][0]["geometry"]["location"];
        return LatLng(
          double.parse(location["lat"].toString()),
          double.parse(location["lng"].toString()),
        );
      }
    }

    return null;

  } catch (e) {
    debugPrint("Location parse error: $e");
    return null;
  }
}
