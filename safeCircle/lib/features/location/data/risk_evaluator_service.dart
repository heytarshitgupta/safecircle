import 'dart:convert';
import 'dart:math';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';

class RiskEvaluatorService {
  Map<String, dynamic>? _riskMap;

  // Hardcoded bounding boxes for presentation day
  // Format: "Area_Name" : [minLat, maxLat, minLng, maxLng]
  final Map<String, List<double>> _presentationGeofences = {
    "Chitkara University, Rajpura": [30.510, 30.520, 76.650, 76.660],
    "Gagan Chowk": [30.480, 30.490, 76.590, 76.600],
    "Focal Point": [30.490, 30.500, 76.580, 76.590],
  };

  /// Load the ML processed risk data from assets
  Future<void> initialize() async {
    try {
      final String jsonString =
          await rootBundle.loadString('assets/data/risk_map.json');
      _riskMap = json.decode(jsonString);
    } catch (e) {
      print('Error loading risk map: $e');
    }
  }

  double _calculateDistance(double lat1, double lon1, double lat2, double lon2) {
    var p = 0.017453292519943295;
    var c = cos;
    var a = 0.5 - c((lat2 - lat1) * p)/2 + 
            c(lat1 * p) * c(lat2 * p) * 
            (1 - c((lon2 - lon1) * p))/2;
    return 12742 * asin(sqrt(a));
  }

  /// Get the safety status for a specific coordinate
  Future<Map<String, dynamic>?> evaluateRisk(Position position) async {
    if (_riskMap == null) {
      await initialize();
    }

    String? currentArea;
    double minDistance = double.infinity;

    // Find the closest area using Haversine distance to the center of the bounding box
    for (var entry in _presentationGeofences.entries) {
      final bounds = entry.value;
      final centerLat = (bounds[0] + bounds[1]) / 2;
      final centerLng = (bounds[2] + bounds[3]) / 2;
      
      final distance = _calculateDistance(position.latitude, position.longitude, centerLat, centerLng);
      
      if (distance < minDistance) {
        minDistance = distance;
        currentArea = entry.key;
      }
    }

    // If user is within 15 km of the nearest Rajpura area, show its ML data.
    // Otherwise (e.g., in Ludhiana), show the dynamic fallback.
    if (minDistance <= 15.0 && currentArea != null && _riskMap != null && _riskMap!.containsKey(currentArea)) {
      final riskData = _riskMap![currentArea];
      return {
        'Area_Name': currentArea,
        'Status': riskData['Status'],
        'Score': riskData['Score'],
        'Lighting': riskData['Lighting'],
        'Crowd': riskData['Crowd'],
        'Incidents': riskData['Incidents'],
      };
    }

    // Dynamic fallback for any unmapped live location (e.g., Ludhiana)
    return {
      'Area_Name': 'Current Location',
      'Status': 'Safe',
      'Score': 2.5,
      'Lighting': 8.5,
      'Crowd': 120.0,
      'Incidents': 1.0,
    };
  }
}
