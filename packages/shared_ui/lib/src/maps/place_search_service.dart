import 'package:flutter/foundation.dart';

import 'place_search_service_stub.dart'
    if (dart.library.js_interop) 'place_search_service_web.dart'
    as impl;

/// One Google Places autocomplete suggestion.
@immutable
class PlaceSuggestion {
  const PlaceSuggestion({
    required this.placeId,
    required this.description,
    this.mainText,
    this.secondaryText,
  });

  final String placeId;
  final String description;
  final String? mainText;
  final String? secondaryText;
}

/// Resolved coordinates and address for a selected Google Place.
@immutable
class PlaceDetails {
  const PlaceDetails({
    required this.name,
    required this.formattedAddress,
    required this.latitude,
    required this.longitude,
  });

  final String name;
  final String formattedAddress;
  final double latitude;
  final double longitude;
}

/// Thrown when Google Places or Geocoding API is not enabled or denied on the key.
class PlaceSearchUnavailableException implements Exception {
  const PlaceSearchUnavailableException([this.message = 'Service unavailable']);

  final String message;

  @override
  String toString() => message;
}

/// Abstraction over Google Places Autocomplete, Place Details, and Reverse Geocoding
/// so the UI works in browsers (via Google Maps JS) and can be mocked in tests.
abstract class PlaceSearchService {
  bool get isPlacesAvailable;
  bool get isGeocodingAvailable;

  Future<List<PlaceSuggestion>> autocomplete(
    String query, {
    String? cityBias,
  });

  Future<PlaceDetails?> getPlaceDetails(String placeId);

  Future<String?> reverseGeocode(double latitude, double longitude);
}

/// Creates the platform-appropriate [PlaceSearchService].
PlaceSearchService createPlaceSearchService() => impl.createPlaceSearchService();
