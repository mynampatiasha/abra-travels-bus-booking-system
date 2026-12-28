import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'google_maps_ready.dart';
import 'place_search_service.dart';

PlaceSearchService createPlaceSearchService() => _WebPlaceSearchService();

class _WebPlaceSearchService implements PlaceSearchService {
  bool _placesDisabled = false;
  bool _geocodingDisabled = false;

  JSObject? get _maps {
    if (!googleMapsScriptReady) return null;
    final google = globalContext['google'] as JSObject?;
    return google?['maps'] as JSObject?;
  }

  JSObject? get _placesNs {
    final maps = _maps;
    if (maps == null || !maps.has('places')) return null;
    final places = maps['places'];
    return places.isA<JSObject>() ? places as JSObject : null;
  }

  /// Places API (New): `AutocompleteSuggestion` and `Place.fetchFields`.
  /// Used when the loaded Maps script offers it; the legacy
  /// `AutocompleteService` / `PlacesService` remain the fallback.
  bool get _hasNewPlaces =>
      (_placesNs?.has('AutocompleteSuggestion') ?? false) &&
      (_placesNs?.has('Place') ?? false);

  @override
  bool get isPlacesAvailable =>
      !_placesDisabled &&
      (_hasNewPlaces || (_placesNs?.has('AutocompleteService') ?? false));

  String? _text(JSAny? value) {
    if (value == null || !value.isA<JSObject>()) {
      return value?.dartify()?.toString();
    }
    return (value as JSObject)['text']?.dartify()?.toString();
  }

  Future<List<PlaceSuggestion>> _autocompleteNew(String input) async {
    final places = _placesNs!;
    final suggestionCls = places['AutocompleteSuggestion'] as JSObject;
    final request = <String, Object?>{
      'input': input,
      'includedRegionCodes': <String>['in'],
    }.jsify();
    try {
      final promise =
          suggestionCls.callMethod<JSPromise<JSObject>>(
            'fetchAutocompleteSuggestions'.toJS,
            request,
          );
      final response = await promise.toDart;
      final raw = response['suggestions'];
      if (raw == null || !raw.isA<JSArray>()) return const <PlaceSuggestion>[];
      final arr = raw as JSArray;
      final list = <PlaceSuggestion>[];
      for (var i = 0; i < arr.length; i++) {
        final s = arr[i];
        if (!s.isA<JSObject>()) continue;
        final prediction = (s as JSObject)['placePrediction'];
        if (prediction == null || !prediction.isA<JSObject>()) continue;
        final p = prediction as JSObject;
        final placeId = p['placeId']?.dartify()?.toString() ?? '';
        final description = _text(p['text']) ?? '';
        if (placeId.isEmpty || description.isEmpty) continue;
        list.add(
          PlaceSuggestion(
            placeId: placeId,
            description: description,
            mainText: _text(p['mainText']),
            secondaryText: _text(p['secondaryText']),
          ),
        );
      }
      return list;
    } catch (error) {
      _placesDisabled = true;
      throw PlaceSearchUnavailableException('Places (New) error: $error');
    }
  }

  Future<PlaceDetails?> _detailsNew(String placeId) async {
    final places = _placesNs!;
    final placeCtor = places['Place'] as JSFunction;
    final place = placeCtor.callAsConstructor<JSObject>(
      <String, Object?>{'id': placeId}.jsify(),
    );
    try {
      await place
          .callMethod<JSPromise<JSAny?>>(
            'fetchFields'.toJS,
            <String, Object?>{
              'fields': <String>['displayName', 'formattedAddress', 'location'],
            }.jsify(),
          )
          .toDart;
    } catch (error) {
      _placesDisabled = true;
      throw PlaceSearchUnavailableException('Places (New) error: $error');
    }
    final loc = place['location'];
    if (loc == null || !loc.isA<JSObject>()) return null;
    final locObj = loc as JSObject;
    final lat = (locObj.callMethod('lat'.toJS)?.dartify() as num?)?.toDouble();
    final lng = (locObj.callMethod('lng'.toJS)?.dartify() as num?)?.toDouble();
    if (lat == null || lng == null) return null;
    return PlaceDetails(
      name: place['displayName']?.dartify()?.toString() ?? '',
      formattedAddress: place['formattedAddress']?.dartify()?.toString() ?? '',
      latitude: lat,
      longitude: lng,
    );
  }

  @override
  bool get isGeocodingAvailable =>
      !_geocodingDisabled &&
      (_maps?.has('Geocoder') ?? false);

  @override
  Future<List<PlaceSuggestion>> autocomplete(
    String query, {
    String? cityBias,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const <PlaceSuggestion>[];
    final places = _placesNs;
    final effectiveInput =
        (cityBias != null &&
            cityBias.trim().isNotEmpty &&
            !trimmed.toLowerCase().contains(cityBias.trim().toLowerCase()))
        ? '$trimmed, ${cityBias.trim()}'
        : trimmed;
    if (_hasNewPlaces) return _autocompleteNew(effectiveInput);
    if (places == null || !places.has('AutocompleteService')) {
      throw const PlaceSearchUnavailableException('Places library not loaded');
    }

    final ctor = places['AutocompleteService'] as JSFunction;
    final service = ctor.callAsConstructor<JSObject>();

    final request = <String, Object?>{
      'input': effectiveInput,
      'componentRestrictions': <String, Object?>{'country': 'in'},
    }.jsify();

    final completer = Completer<List<PlaceSuggestion>>();
    final callback = ((JSAny? results, JSAny? status) {
      final statusStr = status?.dartify()?.toString() ?? '';
      if (statusStr == 'OK' && results.isA<JSArray>()) {
        final list = <PlaceSuggestion>[];
        final arr = results! as JSArray;
        final length = arr.length;
        for (var i = 0; i < length; i++) {
          final item = arr[i];
          if (!item.isA<JSObject>()) continue;
          final obj = item as JSObject;
          final placeId = obj['place_id']?.dartify()?.toString() ?? '';
          final description = obj['description']?.dartify()?.toString() ?? '';
          String? mainText;
          String? secondaryText;
          final fmt = obj['structured_formatting'];
          if (fmt.isA<JSObject>()) {
            final fmtObj = fmt! as JSObject;
            mainText = fmtObj['main_text']?.dartify()?.toString();
            secondaryText = fmtObj['secondary_text']?.dartify()?.toString();
          }
          if (placeId.isNotEmpty && description.isNotEmpty) {
            list.add(
              PlaceSuggestion(
                placeId: placeId,
                description: description,
                mainText: mainText,
                secondaryText: secondaryText,
              ),
            );
          }
        }
        completer.complete(list);
      } else if (statusStr == 'ZERO_RESULTS') {
        completer.complete(const <PlaceSuggestion>[]);
      } else if (statusStr == 'REQUEST_DENIED' ||
          statusStr == 'NOT_FOUND' ||
          statusStr == 'UNKNOWN_ERROR') {
        _placesDisabled = true;
        completer.completeError(
          PlaceSearchUnavailableException('Places status: $statusStr'),
        );
      } else {
        completer.complete(const <PlaceSuggestion>[]);
      }
    }).toJS;

    service.callMethod('getPlacePredictions'.toJS, request, callback);
    return completer.future;
  }

  @override
  Future<PlaceDetails?> getPlaceDetails(String placeId) async {
    if (_hasNewPlaces) return _detailsNew(placeId);
    final places = _placesNs;
    if (places == null || !places.has('PlacesService')) {
      throw const PlaceSearchUnavailableException('Places library not loaded');
    }

    final div = web.document.createElement('div');
    final ctor = places['PlacesService'] as JSFunction;
    final service = ctor.callAsConstructor<JSObject>(div);

    final request = <String, Object?>{
      'placeId': placeId,
      'fields': <String>['name', 'formatted_address', 'geometry'],
    }.jsify();

    final completer = Completer<PlaceDetails?>();
    final callback = ((JSAny? place, JSAny? status) {
      final statusStr = status?.dartify()?.toString() ?? '';
      if (statusStr == 'OK' && place.isA<JSObject>()) {
        final obj = place! as JSObject;
        final name = obj['name']?.dartify()?.toString() ?? '';
        final addr = obj['formatted_address']?.dartify()?.toString() ?? '';
        final geom = obj['geometry'];
        if (geom.isA<JSObject>()) {
          final loc = (geom! as JSObject)['location'];
          if (loc.isA<JSObject>()) {
            final locObj = loc! as JSObject;
            final latAny = locObj.callMethod('lat'.toJS);
            final lngAny = locObj.callMethod('lng'.toJS);
            final lat = (latAny?.dartify() as num?)?.toDouble();
            final lng = (lngAny?.dartify() as num?)?.toDouble();
            if (lat != null && lng != null) {
              completer.complete(
                PlaceDetails(
                  name: name,
                  formattedAddress: addr,
                  latitude: lat,
                  longitude: lng,
                ),
              );
              return;
            }
          }
        }
        completer.complete(null);
      } else if (statusStr == 'REQUEST_DENIED') {
        _placesDisabled = true;
        completer.completeError(
          PlaceSearchUnavailableException('Places status: $statusStr'),
        );
      } else {
        completer.complete(null);
      }
    }).toJS;

    service.callMethod('getDetails'.toJS, request, callback);
    return completer.future;
  }

  @override
  Future<String?> reverseGeocode(double latitude, double longitude) async {
    final maps = _maps;
    if (maps == null || !maps.has('Geocoder')) {
      throw const PlaceSearchUnavailableException('Geocoder not available');
    }

    final ctor = maps['Geocoder'] as JSFunction;
    final geocoder = ctor.callAsConstructor<JSObject>();

    final request = <String, Object?>{
      'location': <String, Object?>{'lat': latitude, 'lng': longitude},
    }.jsify();

    final completer = Completer<String?>();
    final callback = ((JSAny? results, JSAny? status) {
      final statusStr = status?.dartify()?.toString() ?? '';
      if (statusStr == 'OK' && results.isA<JSArray>()) {
        final arr = results! as JSArray;
        if (arr.length > 0 && arr[0].isA<JSObject>()) {
          final first = arr[0]! as JSObject;
          final addr = first['formatted_address']?.dartify()?.toString();
          completer.complete(addr);
          return;
        }
        completer.complete(null);
      } else if (statusStr == 'REQUEST_DENIED') {
        _geocodingDisabled = true;
        completer.completeError(
          PlaceSearchUnavailableException('Geocoding status: $statusStr'),
        );
      } else {
        completer.complete(null);
      }
    }).toJS;

    geocoder.callMethod('geocode'.toJS, request, callback);
    return completer.future;
  }
}
