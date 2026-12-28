import 'package:admin_app/features/places/places_admin_manage_screen.dart';
import 'package:admin_app/routing/admin_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:shared_ui/shared_ui.dart';

import 'places_test.dart';
import 'support/test_admin.dart';

class _FakePlaceSearchService implements PlaceSearchService {
  _FakePlaceSearchService({
    this.placesAvailable = true,
    this.geocodingAvailable = true,
  });

  final bool placesAvailable;
  final bool geocodingAvailable;

  @override
  bool get isPlacesAvailable => placesAvailable;

  @override
  bool get isGeocodingAvailable => geocodingAvailable;

  @override
  Future<List<PlaceSuggestion>> autocomplete(
    String query, {
    String? cityBias,
  }) async =>
      const <PlaceSuggestion>[
        PlaceSuggestion(
          placeId: 'place-1',
          description: 'MGBS Bus Station, Hyderabad, Telangana',
          mainText: 'MGBS Bus Station',
          secondaryText: 'Hyderabad, Telangana',
        ),
      ];

  @override
  Future<PlaceDetails?> getPlaceDetails(String placeId) async =>
      const PlaceDetails(
        name: 'MGBS Bus Station',
        formattedAddress: 'Gowliguda, Hyderabad, Telangana 500012',
        latitude: 17.378215,
        longitude: 78.481024,
      );

  @override
  Future<String?> reverseGeocode(double latitude, double longitude) async =>
      'Reverse Geocoded Address, Hyderabad';
}

Future<TestAdmin> _openPlacesWithOverrides(
  WidgetTester tester,
  FakeBackend backend, {
  required bool mapsReady,
  required PlaceSearchService service,
}) async {
  final app = TestAdmin.signedIn(backend);
  await app.pump(
    tester,
    size: const Size(1440, 1000),
    overrides: [
      placeMapsReadyProvider.overrideWithValue(() => mapsReady),
      placeSearchServiceProvider.overrideWithValue(service),
    ],
  );
  await open(tester, AdminRoutes.places);
  return app;
}

void main() {
  testWidgets('choosing a suggestion fills name, address, lat/lng, and moves pin', (
    tester,
  ) async {
    final backend = withPlaces(Persona.superAdmin);
    await _openPlacesWithOverrides(
      tester,
      backend,
      mapsReady: true,
      service: _FakePlaceSearchService(),
    );

    await tapOn(tester, find.text('Add place'));
    expect(find.byType(GoogleMap), findsOneWidget);

    await tester.enterText(
      inDialog(find.widgetWithText(TextField, 'Search Google Maps')),
      'MGBS',
    );
    await tester.pump(const Duration(milliseconds: 300));
    await settle(tester);

    expect(find.text('MGBS Bus Station'), findsOneWidget);
    await tester.tap(find.text('MGBS Bus Station'));
    await settle(tester);

    expect(
      inDialog(find.widgetWithText(TextFormField, 'MGBS Bus Station')),
      findsOneWidget,
    );
    expect(
      inDialog(
        find.widgetWithText(
          TextFormField,
          'Gowliguda, Hyderabad, Telangana 500012',
        ),
      ),
      findsOneWidget,
    );
    expect(
      inDialog(find.widgetWithText(TextFormField, '17.378215')),
      findsOneWidget,
    );
    expect(
      inDialog(find.widgetWithText(TextFormField, '78.481024')),
      findsOneWidget,
    );

    final map = tester.widget<GoogleMap>(inDialog(find.byType(GoogleMap)));
    expect(map.markers.length, 1);
    expect(map.markers.first.position.latitude, closeTo(17.378215, 0.00001));
    expect(map.markers.first.position.longitude, closeTo(78.481024, 0.00001));
  });

  testWidgets('typing lat/lng updates pin and save sends expected payload', (
    tester,
  ) async {
    final backend = withPlaces(Persona.superAdmin);
    final app = await _openPlacesWithOverrides(
      tester,
      backend,
      mapsReady: true,
      service: _FakePlaceSearchService(),
    );

    await tapOn(tester, find.text('Add place'));

    // Select city
    await tester.tap(inDialog(find.byType(DropdownButtonFormField<String>).first));
    await settle(tester);
    await tester.tap(find.text('Hyderabad').last);
    await settle(tester);

    // Enter name, address, lat, lng
    await tester.enterText(
      inDialog(find.byType(TextFormField)).at(0),
      'Kukatpally',
    );
    await tester.enterText(
      inDialog(find.byType(TextFormField)).at(1),
      'NH65, Kukatpally, Hyderabad',
    );
    await tester.enterText(
      inDialog(find.byType(TextFormField)).at(3),
      '17.494800',
    );
    await tester.enterText(
      inDialog(find.byType(TextFormField)).at(4),
      '78.399600',
    );
    await tester.pump();

    final map = tester.widget<GoogleMap>(inDialog(find.byType(GoogleMap)));
    expect(map.markers.first.position.latitude, closeTo(17.4948, 0.00001));
    expect(map.markers.first.position.longitude, closeTo(78.3996, 0.00001));

    await tapOn(tester, inDialog(find.text('Save')));
    final posts = app
        .requestsTo('catalogue/locations')
        .where((r) => r.method == 'POST')
        .toList();
    expect(posts, hasLength(1));
    final body = posts.single.body! as Map<String, dynamic>;
    expect(body['name'], 'Kukatpally');
    expect(body['address'], 'NH65, Kukatpally, Hyderabad');
    expect(body['usedFor'], 'BOTH');
    expect(body['latitude'], 17.4948);
    expect(body['longitude'], 78.3996);
    expect(body['cityId'], isNotNull);
  });

  testWidgets('no key falls back to typed fields only without crashing', (
    tester,
  ) async {
    final backend = withPlaces(Persona.superAdmin);
    await _openPlacesWithOverrides(
      tester,
      backend,
      mapsReady: false,
      service: _FakePlaceSearchService(
        placesAvailable: false,
        geocodingAvailable: false,
      ),
    );

    await tapOn(tester, find.text('Add place'));
    expect(inDialog(find.text('Map search is not available')), findsOneWidget);
    expect(inDialog(find.byType(GoogleMap)), findsNothing);
    expect(
      inDialog(find.widgetWithText(TextField, 'Search Google Maps')),
      findsNothing,
    );
  });

  testWidgets('Places unavailable keeps map and draggable pin working', (
    tester,
  ) async {
    final backend = withPlaces(Persona.superAdmin);
    await _openPlacesWithOverrides(
      tester,
      backend,
      mapsReady: true,
      service: _FakePlaceSearchService(
        placesAvailable: false,
        geocodingAvailable: false,
      ),
    );

    await tapOn(tester, find.text('Add place'));
    expect(inDialog(find.byType(GoogleMap)), findsOneWidget);
    expect(
      inDialog(find.text('Place search is not available')),
      findsOneWidget,
    );
  });
}
