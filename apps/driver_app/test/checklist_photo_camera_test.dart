import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:driver_app/app/providers.dart';
import 'package:driver_app/features/driver_rules/checklist_photo_picker.dart';
import 'package:driver_app/features/driver_rules/driver_api_helpers.dart';
import 'package:driver_app/features/driver_rules/driver_rules_driver_screen.dart';
import 'package:driver_app/routing/driver_routes.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_core/shared_core.dart';
import 'package:shared_network/shared_network.dart';

import 'support/signed_in_driver.dart';
import 'test_localizations.dart';

class _SignedIn implements AuthTokenSource {
  @override
  Future<String?> accessToken() async => 'test-driver-token';

  @override
  Future<bool> refreshAccessToken() async => false;

  @override
  Future<void> onSessionRejected() async {}
}

// A 1x1 PNG, so the preview has a real image to show.
final _png = Uint8List.fromList(<int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, //
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0xF8, 0xCF, 0xC0, 0xF0,
  0x1F, 0x00, 0x05, 0x00, 0x01, 0xFF, 0x89, 0x99, 0x3D, 0x1D, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45,
  0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

PlatformFile _file(String name) => PlatformFile(name: name, size: _png.length, bytes: _png);

/// What the fake server saw.
class _Server {
  final List<String> uploadedNames = <String>[];
  final List<Map<Object?, Object?>> checklistBodies = <Map<Object?, Object?>>[];

  Future<FakeResponse> handle(String path, RecordedRequest req) async {
    if (path == 'files/proofs') {
      final form = req.options.data as FormData;
      uploadedNames.add(form.files.single.value.filename ?? '');
      return FakeResponse.ok(<String, Object?>{'id': 'proof-${uploadedNames.length}'});
    }
    if (path == 'driver/trips/t1/checklist') {
      if (req.method == 'POST') {
        checklistBodies.add(req.body! as Map<Object?, Object?>);
        return FakeResponse.ok(<String, Object?>{'success': true});
      }
      return FakeResponse.ok(<String, Object?>{
        'route': 'A to B',
        'busRegistration': 'X',
        'items': <Object?>[
          <String, Object?>{
            'id': 'odo',
            'label': 'Odometer reading (km)',
            'type': 'number',
            'level': 'BLOCK',
            'photo': true,
          },
        ],
      });
    }
    return FakeResponse.ok(<String, Object?>{'success': true});
  }
}

Widget _app(
  _Server server, {
  required Future<PlatformFile?> Function() camera,
  required Future<List<PlatformFile>> Function() files,
}) {
  final client = ApiClient(
    config: AppConfig(
      environment: AppEnvironment.test,
      appKind: AppKind.driver,
      apiBaseUrl: Uri.parse('http://localhost:4000'),
      clientType: ClientType.mobile,
    ),
    dio: Dio()
      ..httpClientAdapter =
          FakeHttpAdapter((req) => server.handle(req.path.replaceFirst(RegExp(r'^/'), ''), req)),
    logger: DeveloperLogger(),
  )..attachTokenSource(_SignedIn());
  return ProviderScope(
    overrides: [
      driverApiClientProvider.overrideWithValue(client),
      signedInDriverOverride,
      cameraCaptureProvider.overrideWithValue(camera),
      proofPickerProvider.overrideWithValue(files),
    ],
    child: MaterialApp.router(
      localizationsDelegates: driverTestLocalizationsDelegates,
      routerConfig: GoRouter(
        initialLocation: '/under-test',
        routes: [
          GoRoute(
            path: '/under-test',
            builder: (_, _) => const Scaffold(body: DriverPreTripChecklistScreen(tripId: 't1')),
          ),
          GoRoute(path: DriverRoutes.home, builder: (_, _) => const Scaffold(body: Text('home'))),
          GoRoute(path: '/:rest(.*)', builder: (_, _) => const Scaffold(body: Text('elsewhere'))),
        ],
      ),
    ),
  );
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _open(WidgetTester tester, Widget app) async {
  tester.view.physicalSize = const Size(800, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(app);
  await _settle(tester);
}

Future<void> _tapPhotoButton(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('photo-odo')));
  await _settle(tester);
}

Future<List<Object?>> _startTripFiles(WidgetTester tester, _Server server) async {
  await tester.enterText(find.byKey(const Key('answer-odo')), '1500');
  await tester.pump();
  await tester.tap(find.byKey(const Key('start-trip')));
  await _settle(tester);
  final items = server.checklistBodies.single['items']! as List<Object?>;
  return (items.single! as Map<Object?, Object?>)['files']! as List<Object?>;
}

void main() {
  testWidgets('the odometer photo offers Take photo first, then gallery or files', (tester) async {
    final server = _Server();
    await _open(tester, _app(server, camera: () async => null, files: () async => const <PlatformFile>[]));

    await _tapPhotoButton(tester);
    final camera = find.byKey(const Key('photo-source-camera'));
    final files = find.byKey(const Key('photo-source-files'));
    expect(camera, findsOneWidget);
    expect(files, findsOneWidget);
    expect(find.text('Take photo'), findsOneWidget);
    expect(find.text('Choose from gallery or files'), findsOneWidget);
    expect(tester.getTopLeft(camera).dy, lessThan(tester.getTopLeft(files).dy));
  });

  testWidgets('a camera photo is previewed, can be retaken, and is attached like a picked file', (tester) async {
    final server = _Server();
    var shots = 0;
    var filePicks = 0;
    await _open(
      tester,
      _app(
        server,
        camera: () async => _file('shot-${++shots}.jpg'),
        files: () async {
          filePicks++;
          return const <PlatformFile>[];
        },
      ),
    );

    await _tapPhotoButton(tester);
    await tester.tap(find.byKey(const Key('photo-source-camera')));
    await _settle(tester);
    expect(find.byType(PhotoPreviewScreen), findsOneWidget);
    expect(find.text('Retake'), findsOneWidget);
    expect(find.text('Use photo'), findsOneWidget);
    expect(server.uploadedNames, isEmpty, reason: 'nothing is sent before Use photo');

    await tester.tap(find.byKey(const Key('photo-retake')));
    await _settle(tester);
    expect(shots, 2);
    expect(find.byType(PhotoPreviewScreen), findsOneWidget);

    await tester.tap(find.byKey(const Key('photo-use')));
    await _settle(tester);
    expect(find.byType(PhotoPreviewScreen), findsNothing);
    expect(server.uploadedNames, <String>['shot-2.jpg']);
    expect(filePicks, 0);
    expect(find.text('1 attached'), findsOneWidget);

    expect(await _startTripFiles(tester, server), <Object?>['proof-1']);
  });

  testWidgets('gallery or files goes through the same upload and attach', (tester) async {
    final server = _Server();
    var shots = 0;
    await _open(
      tester,
      _app(
        server,
        camera: () async {
          shots++;
          return null;
        },
        files: () async => <PlatformFile>[_file('odometer.png')],
      ),
    );

    await _tapPhotoButton(tester);
    await tester.tap(find.byKey(const Key('photo-source-files')));
    await _settle(tester);
    expect(find.byType(PhotoPreviewScreen), findsNothing);
    expect(shots, 0);
    expect(server.uploadedNames, <String>['odometer.png']);
    expect(find.text('1 attached'), findsOneWidget);

    expect(await _startTripFiles(tester, server), <Object?>['proof-1']);
  });

  testWidgets('a denied camera says so and attaches nothing', (tester) async {
    final server = _Server();
    await _open(
      tester,
      _app(
        server,
        camera: () async => throw const CameraUnavailableException(denied: true),
        files: () async => const <PlatformFile>[],
      ),
    );

    await _tapPhotoButton(tester);
    await tester.tap(find.byKey(const Key('photo-source-camera')));
    await _settle(tester);
    expect(find.byKey(const Key('checklist-error')), findsOneWidget);
    expect(find.textContaining('Camera access is off'), findsWidgets);
    expect(find.text('Open app settings'), findsOneWidget);
    expect(server.uploadedNames, isEmpty);
    expect(find.text('1 attached'), findsNothing);
  });

  testWidgets('closing the camera or the preview attaches nothing', (tester) async {
    final server = _Server();
    await _open(tester, _app(server, camera: () async => _file('shot.jpg'), files: () async => const <PlatformFile>[]));

    await _tapPhotoButton(tester);
    await tester.tap(find.byKey(const Key('photo-source-camera')));
    await _settle(tester);
    Navigator.of(tester.element(find.byType(PhotoPreviewScreen))).pop();
    await _settle(tester);
    expect(find.byType(PhotoPreviewScreen), findsNothing);
    expect(server.uploadedNames, isEmpty);
  });
}
