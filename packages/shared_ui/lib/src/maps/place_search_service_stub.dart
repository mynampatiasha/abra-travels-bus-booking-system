import 'place_search_service.dart';

PlaceSearchService createPlaceSearchService() => const _StubPlaceSearchService();

class _StubPlaceSearchService implements PlaceSearchService {
  const _StubPlaceSearchService();

  @override
  bool get isPlacesAvailable => false;

  @override
  bool get isGeocodingAvailable => false;

  @override
  Future<List<PlaceSuggestion>> autocomplete(
    String query, {
    String? cityBias,
  }) async =>
      const <PlaceSuggestion>[];

  @override
  Future<PlaceDetails?> getPlaceDetails(String placeId) async => null;

  @override
  Future<String?> reverseGeocode(double latitude, double longitude) async => null;
}
