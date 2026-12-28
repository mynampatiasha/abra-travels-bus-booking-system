// The small faults found in the full test of December 2026, one test for each.
import 'dart:async';
import 'dart:typed_data';

import 'package:client_portal/routing/portal_routes.dart';
import 'package:file_picker/file_picker.dart';
// The plugin has no public way to stand in for the file window.
// ignore: implementation_imports
import 'package:file_picker/src/platform/file_picker_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_network/shared_network.dart';
import 'package:shared_ui/shared_ui.dart';

import 'support/test_portal.dart';

/// Gives back the next prepared choice instead of opening the file window.
class _FakePicker extends FilePickerPlatform {
  final choices = <List<String>>[];

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    void Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
    bool cancelUploadOnWindowBlur = true,
  }) async => FilePickerResult(<PlatformFile>[
    for (final name in choices.removeAt(0))
      PlatformFile(name: name, size: 3, bytes: Uint8List.fromList(<int>[1, 2, 3])),
  ]);
}

Future<void> tapOn(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await settle(tester);
}

Finder inDialog(Finder finder) => find.descendant(of: find.byType(AlertDialog), matching: finder);

const _busOwner = Persona(
  name: 'Omar Operator',
  userType: 'OPERATOR_STAFF',
  roleKey: 'OPERATOR_ADMIN',
  operatorId: operatorAId,
  permissions: <String>{
    'buses.read', 'buses.create', 'buses.update', 'routes.read', 'routes.create', 'routes.update',
    'trips.read', 'trips.create', 'trips.update', 'trips.publish', 'fares.read',
    'operators.read', 'operators.update',
  },
);

void main() {
  group('papers with more than one file', () {
    late _FakePicker picker;

    Future<TestPortal> openFile(
      WidgetTester tester, {
      String status = 'PENDING',
      int maxFiles = 2,
      String fileStatus = 'DRAFT',
    }) async {
      final before = FilePickerPlatform.instance;
      picker = _FakePicker();
      FilePickerPlatform.instance = picker;
      addTearDown(() => FilePickerPlatform.instance = before);
      final backend = FakeBackend(Persona.owner);
      final file = backend.addCompanyFile(
        status: fileStatus,
        documents: <Map<String, Object?>>[
          FakeBackend.document('GST certificate', 'gst-type', status, reason: status == 'REJECTED' ? 'Blurred' : null),
        ],
      );
      (file['checklist']! as List<Object?>)[0] = <String, Object?>{
        'documentTypeId': 'gst-type',
        'name': 'GST certificate',
        'isRequired': true,
        'maxFiles': maxFiles,
        'state': status,
      };
      final app = TestPortal.signedIn(backend);
      await app.pump(tester, size: const Size(1440, 1400));
      await open(tester, PortalRoutes.onboardingOf('${file['id']}'));
      return app;
    }

    List<Object?> savedIds(TestPortal app) {
      final request = app.adapter.requests.lastWhere(
        (r) => r.options.method == 'PUT' && r.path.endsWith('/documents/gst-type'),
      );
      return (request.body! as Map)['fileIds'] as List<Object?>;
    }

    testWidgets('a second file is added to the saved one, which stays', (tester) async {
      final app = await openFile(tester);
      picker.choices.add(<String>['back.pdf']);
      await tapOn(tester, find.text('Add file'));
      expect(find.textContaining('scan.pdf'), findsOneWidget);
      expect(find.textContaining('back.pdf'), findsOneWidget);
      await tapOn(tester, find.text('Save document'));
      expect(savedIds(app), <Object?>['file-gst-type', 'uploaded-file']);
    });

    testWidgets('one file too many is refused in words, nothing is dropped', (tester) async {
      await openFile(tester);
      picker.choices.add(<String>['back.pdf', 'third.pdf']);
      await tapOn(tester, find.text('Add file'));
      expect(find.text('You can add at most 2 file(s) here.'), findsOneWidget);
      expect(find.textContaining('scan.pdf'), findsOneWidget);
      expect(find.textContaining('third.pdf'), findsNothing);
    });

    testWidgets('a paper with one file is replaced', (tester) async {
      final app = await openFile(tester, maxFiles: 1);
      picker.choices.add(<String>['new.pdf']);
      await tapOn(tester, find.text('Replace file'));
      expect(find.textContaining('scan.pdf'), findsNothing);
      await tapOn(tester, find.text('Save document'));
      expect(savedIds(app), <Object?>['uploaded-file']);
    });

    testWidgets('a rejected paper starts again without the refused file', (tester) async {
      final app = await openFile(tester, status: 'REJECTED', fileStatus: 'REJECTED');
      picker.choices.add(<String>['clear.pdf']);
      await tapOn(tester, find.text('Replace file'));
      await tapOn(tester, find.text('Save document'));
      expect(savedIds(app), <Object?>['uploaded-file']);
    });
  });

  group('add bus', () {
    FakeBackend withTypes() {
      final backend = FakeBackend(_busOwner);
      backend.overrides['GET client/buses'] = (_) => FakeResponse.ok(<Object?>[]);
      backend.overrides['GET client/buses/kpis'] = (_) => FakeResponse.ok(<String, Object?>{'totalBuses': 0});
      backend.overrides['GET catalogue/bus-types'] = (_) => FakeResponse.ok(<Object?>[
        <String, Object?>{'id': 'bt-1', 'name': 'AC Sleeper', 'berthType': 'SLEEPER', 'isActive': true},
        <String, Object?>{'id': 'bt-2', 'name': 'Two in one', 'berthType': 'MIXED', 'isActive': true},
      ]);
      backend.overrides['GET catalogue/amenities'] = (_) => FakeResponse.ok(<Object?>[]);
      backend.overrides['POST client/buses'] = (_) => FakeResponse.ok(<String, Object?>{'id': 'b-1'});
      return backend;
    }

    Future<TestPortal> openForm(WidgetTester tester, String plate, String type) async {
      final app = TestPortal.signedIn(withTypes());
      await app.pump(tester);
      await open(tester, PortalRoutes.buses);
      await tapOn(tester, find.text('Add bus').first);
      await tester.enterText(inDialog(find.byType(TextField)).at(0), plate);
      await tester.enterText(inDialog(find.byType(TextField)).at(1), 'Night Rider');
      await tapOn(tester, inDialog(find.text('Bus Type*')));
      await tapOn(tester, find.text(type).last);
      await tester.enterText(inDialog(find.byType(TextField)).last, '30');
      return app;
    }

    testWidgets('a number that is not a number plate is refused', (tester) async {
      final app = await openForm(tester, 'HELLO', 'AC Sleeper');
      await tapOn(tester, find.text('Save bus'));
      expect(find.textContaining('Enter the registration number as on the number plate'), findsOneWidget);
      expect(app.requestsTo('client/buses', 'POST'), isEmpty);
      await tester.enterText(inDialog(find.byType(TextField)).at(0), '22 BH 1234 AA');
      await tapOn(tester, find.text('Save bus'));
      expect(app.requestsTo('client/buses', 'POST'), hasLength(1));
    });

    testWidgets('a sleeper offers sleeper layouts only', (tester) async {
      await openForm(tester, 'KA01AB1234', 'AC Sleeper');
      expect(inDialog(find.text('2+1 Sleeper')), findsWidgets);
      await tapOn(tester, inDialog(find.text('2+1 Sleeper')).last);
      expect(find.text('1+1 Sleeper'), findsWidgets);
      expect(find.text('2+2 Seater'), findsNothing);
    });

    testWidgets('a bus with seats and berths can be added', (tester) async {
      final app = await openForm(tester, 'KA01AB1234', 'Two in one');
      expect(inDialog(find.text('Seater + Sleeper')), findsWidgets);
      await tapOn(tester, find.text('Save bus'));
      final sent = app.requestsTo('client/buses', 'POST').single.body! as Map;
      expect(sent.values, contains('Seater + Sleeper'));
    });
  });

  group('new trip', () {
    FakeBackend withTrips({int drafts = 0}) {
      final backend = FakeBackend(_busOwner);
      backend.overrides['GET client/trips'] = (_) => FakeResponse.ok(<String, Object?>{
        'items': <Object?>[],
        'kpis': <String, Object?>{'onSale': 0, 'drafts': drafts, 'running': 0, 'noDriver': 0},
      });
      backend.overrides['GET client/routes'] = (_) => FakeResponse.ok(<Object?>[
        <String, Object?>{'id': 'r1', 'name': 'Chennai to Tirupati'},
      ]);
      backend.overrides['GET client/buses'] = (_) => FakeResponse.ok(<Object?>[
        <String, Object?>{'id': 'b1', 'registrationNumber': 'KA01AB1234', 'busTypeName': 'AC Sleeper', 'seatCapacity': 30},
      ]);
      backend.overrides['GET client/fares'] = (_) => FakeResponse.ok(<Object?>[
        <String, Object?>{'id': 'f1', 'routeId': 'r1', 'seatType': 'AC Sleeper', 'weekday': 85000, 'weekend': 85000, 'status': 'ACTIVE'},
      ]);
      backend.overrides['POST client/trips'] = (_) => FakeResponse.ok(<String, Object?>{'id': 't1'});
      return backend;
    }

    testWidgets('the saved fare is filled in; a missing time is asked for before sending', (tester) async {
      final app = TestPortal.signedIn(withTrips());
      await app.pump(tester);
      await open(tester, PortalRoutes.trips);
      await tapOn(tester, find.text('New trip').first);
      final fare = inDialog(find.widgetWithText(TextField, 'Starting Fare (₹)'));
      expect(tester.widget<TextField>(fare).controller!.text, '850');
      await tapOn(tester, find.text('Create trip'));
      expect(find.text('Choose the departure time.'), findsOneWidget);
      expect(app.requestsTo('client/trips', 'POST'), isEmpty);
      await tester.pump(const Duration(seconds: 10));
      await settle(tester);
    });

    testWidgets('an empty list says that there are drafts', (tester) async {
      final app = TestPortal.signedIn(withTrips(drafts: 2));
      await app.pump(tester);
      await open(tester, PortalRoutes.trips);
      expect(find.text('No upcoming trips on this list'), findsOneWidget);
      expect(find.textContaining('You have 2 draft trips'), findsOneWidget);
      expect(find.text('No trips yet'), findsNothing);
    });
  });

  testWidgets('new route: the first stop is in the from city, the next in the to city', (tester) async {
    final backend = FakeBackend(_busOwner);
    backend.overrides['GET client/routes'] = (_) => FakeResponse.ok(<Object?>[]);
    backend.overrides['GET client/place-requests/cities'] = (_) => FakeResponse.ok(<Object?>[
      <String, Object?>{'id': 'c1', 'name': 'Chennai'},
      <String, Object?>{'id': 'c2', 'name': 'Tirupati'},
    ]);
    backend.overrides['GET catalogue/locations'] = (_) => FakeResponse.ok(<Object?>[
      <String, Object?>{'id': 'p2', 'name': 'Tirupati Stand', 'cityId': 'c2'},
      <String, Object?>{'id': 'p1', 'name': 'Koyambedu', 'cityId': 'c1'},
    ]);
    final app = TestPortal.signedIn(backend);
    await app.pump(tester);
    await open(tester, PortalRoutes.routes);
    await tapOn(tester, find.text('New route').first);
    await tapOn(tester, find.text('Add stop'));
    await tapOn(tester, find.text('Add stop'));
    final chosen = <String?>[
      for (final box in tester.widgetList<DropdownButton<String>>(inDialog(find.byType(DropdownButton<String>))))
        if (box.value == 'p1' || box.value == 'p2') box.value,
    ];
    expect(chosen, <String?>['p1', 'p2']);
  });

  testWidgets('bus papers: the answer of Abra shows as soon as its notification arrives', (tester) async {
    final backend = FakeBackend(Persona.owner);
    final file = backend.addCompanyFile(status: 'PENDING');
    var status = 'PENDING';
    backend.overrides['GET client/kyc/buses/b-1'] = (_) => FakeResponse.ok(<String, Object?>{
      'submissionId': file['id'],
      'registrationNumber': 'KA01AB1234',
      'status': status,
      'hasQuestions': false,
      'kyc': <String, Object?>{'answers': <String, Object?>{}},
    });
    final app = TestPortal.signedIn(backend);
    await app.pump(tester);
    await open(tester, PortalRoutes.busKycOf('b-1'));
    expect(find.text('Abra is reviewing the documents. You will be told here.'), findsOneWidget);
    expect(find.text('Bus papers'), findsOneWidget);

    status = 'APPROVED';
    backend.overrides['GET notifications/unread-count'] = (_) => FakeResponse.ok(<String, Object?>{'count': 1});
    backend.overrides['GET notifications'] = (_) => FakeResponse.ok(<Object?>[
      <String, Object?>{
        'id': 'n1',
        'type': 'onboarding.approved',
        'title': 'Bus approved',
        'body': 'KA01AB1234 can run trips.',
        'data': <String, Object?>{},
        'read': false,
        'createdAt': DateTime.now().toUtc().toIso8601String(),
      },
    ], meta: <String, Object?>{'page': 1, 'pageSize': 20, 'total': 1});
    unawaited(app.dependencies.notifications.catchUp());
    await settle(tester);
    expect(find.text('Verified. This bus can run trips.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
    await settle(tester);
  });

  testWidgets('on a phone the page name has its own line and is not cut', (tester) async {
    final backend = FakeBackend(Persona.owner);
    backend.overrides['GET client/routes'] = (_) => FakeResponse.ok(<Object?>[]);
    final app = TestPortal.signedIn(backend);
    await app.pump(tester, size: const Size(375, 812));
    await open(tester, PortalRoutes.routes);
    final title = find.descendant(of: find.byType(AppBar), matching: find.text('Routes and stops'));
    expect(title, findsOneWidget);
    expect(tester.getSize(title).width, greaterThan(100));
  });

  testWidgets('earnings: seat fare, coupon share and commission are separate', (tester) async {
    final backend = FakeBackend(
      const Persona(
        name: 'Omar Operator',
        userType: 'OPERATOR_STAFF',
        roleKey: 'OPERATOR_ADMIN',
        operatorId: operatorAId,
        permissions: <String>{'settlements.read'},
      ),
    );
    const settlement = <String, Object?>{
      'id': 's1', 'settlementNo': 'ST-1', 'cycleKey': '2026-10-01..2026-10-07', 'status': 'PAID',
      'grossPaise': 90000, 'commissionPaise': 9000, 'refundsPaise': 0, 'adjustmentsPaise': 0,
      'carriedForwardPaise': 0, 'netPaise': 81000, 'paymentReference': null, 'queryOpen': false,
    };
    backend.overrides['GET client/settlements/summary'] = (_) => FakeResponse.ok(<String, Object?>{
      'grossPaise': 0, 'commissionPaise': 0, 'refundsBorePaise': 0, 'netPaise': 0,
    });
    backend.overrides['GET client/settlements'] = (_) =>
        FakeResponse.ok(<Object?>[settlement], meta: <String, Object?>{'page': 1, 'pageSize': 20, 'total': 1});
    backend.overrides['GET client/settlements/s1'] = (_) => FakeResponse.ok(<String, Object?>{
      ...settlement,
      'operatorNote': '',
      'hold': null,
      'lines': <Object?>[
        <String, Object?>{
          'kind': 'BOOKING', 'pnr': 'ABRP1', 'route': 'A to B', 'farePaise': 90000, 'couponSharePaise': 10000,
          'commissionPaise': 9000, 'refundPaise': 0, 'operatorGetsPaise': 81000,
        },
      ],
      'queries': <Object?>[],
    });
    final app = TestPortal.signedIn(backend);
    await app.pump(tester, size: const Size(1600, 1000));
    await open(tester, PortalRoutes.earnings);
    await tapOn(tester, find.text('View').first);
    expect(find.text('Seat fare'), findsOneWidget);
    expect(find.text('Coupon (your share)'), findsOneWidget);
    expect(find.text('Coupon share'), findsOneWidget);
    // The full fare, in the summary and on the line
    expect(find.text('₹1,000'), findsNWidgets(2));
  });

  group('request a place', () {
    Future<TestPortal> openRequest(WidgetTester tester) async {
      final backend = FakeBackend(_busOwner);
      FakeResponse page(List<Object?> rows) =>
          FakeResponse.ok(rows, meta: <String, Object?>{'page': 1, 'pageSize': 10, 'total': rows.length});
      backend.overrides['GET client/place-requests'] = (_) => page(<Object?>[]);
      backend.overrides['GET catalogue/locations'] = (_) => page(<Object?>[]);
      backend.overrides['GET client/place-requests/cities'] = (_) => FakeResponse.ok(<Object?>[
        <String, Object?>{'id': 'c1', 'name': 'Chennai'},
      ]);
      backend.overrides['POST client/place-requests'] = (_) => FakeResponse.ok(<String, Object?>{'id': 'r1'});
      final app = TestPortal.signedIn(backend);
      await app.pump(tester);
      await open(tester, PortalRoutes.places);
      await tapOn(tester, find.text('Request a place').first);
      await tester.enterText(find.widgetWithText(TextFormField, 'Place name *'), 'Gate 2');
      await tester.enterText(find.widgetWithText(TextFormField, 'Address *'), 'Main Road');
      return app;
    }

    Finder send() => inDialog(find.byType(AbraButton)).last;

    testWidgets('sends the map position typed as Google Maps copies it', (tester) async {
      final app = await openRequest(tester);
      await tester.enterText(find.byKey(const Key('place-request-position')), '13.067439, 80.195641');
      await tapOn(tester, send());
      final sent = app.requestsTo('client/place-requests', 'POST').single.body! as Map;
      expect(sent['latitude'], 13.067439);
      expect(sent['longitude'], 80.195641);
    });

    testWidgets('without a position it asks first', (tester) async {
      final app = await openRequest(tester);
      await tapOn(tester, send());
      expect(find.text('Send without the map position?'), findsOneWidget);
      expect(app.requestsTo('client/place-requests', 'POST'), isEmpty);
      await tapOn(tester, find.text('Send without it'));
      final sent = app.requestsTo('client/place-requests', 'POST').single.body! as Map;
      expect(sent.containsKey('latitude'), isFalse);
    });
  });
}
