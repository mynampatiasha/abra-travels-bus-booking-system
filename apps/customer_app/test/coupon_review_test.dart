import 'package:customer_app/features/booking/models/booking_models.dart';
import 'package:customer_app/features/booking/repositories/booking_repository.dart';
import 'package:customer_app/features/booking/widgets/review_cards.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_localization/shared_localization.dart';
import 'package:shared_theme/shared_theme.dart';

import 'support/test_app.dart';

Widget _host(Widget child, {double width = 320}) {
  final config = AbraLocaleConfig();
  return MaterialApp(
    theme: AbraTheme.light(),
    localizationsDelegates: <LocalizationsDelegate<Object?>>[
      AbraLocalizationsDelegate(config: config, source: englishTranslations),
      ...GlobalMaterialLocalizations.delegates,
    ],
    supportedLocales: config.supportedLocales,
    home: Scaffold(
      body: Center(
        child: SizedBox(
          width: width,
          child: SingleChildScrollView(child: child),
        ),
      ),
    ),
  );
}

class _CouponHarness extends StatefulWidget {
  const _CouponHarness({
    required this.initialCoupon,
    required this.eligibleCoupons,
    required this.onApplyResult,
    this.appliedCodes,
  });

  final CouponState initialCoupon;
  final List<EligibleCoupon> eligibleCoupons;
  final CouponState Function(String code) onApplyResult;
  final List<String>? appliedCodes;

  @override
  State<_CouponHarness> createState() => _CouponHarnessState();
}

class _CouponHarnessState extends State<_CouponHarness> {
  late CouponState _coupon = widget.initialCoupon;

  @override
  Widget build(BuildContext context) {
    return CouponCard(
      coupon: _coupon,
      eligibleCoupons: widget.eligibleCoupons,
      isChecking: false,
      onApply: (code) {
        widget.appliedCodes?.add(code);
        setState(() => _coupon = widget.onApplyResult(code));
      },
      onClearError: () {
        if (_coupon.status == CouponStatus.invalid) {
          setState(() => _coupon = const CouponState());
        }
      },
      onRemove: () => setState(() => _coupon = const CouponState()),
    );
  }
}

void main() {
  const eligible = <EligibleCoupon>[
    EligibleCoupon(
      code: 'TENPC',
      title: 'Ten percent off',
      offer: '10% off up to Rs 100',
      discountPaise: 8000,
      terms: <String>[
        'Valid on bookings of Rs 500 or more.',
        'One use for each customer.',
      ],
    ),
    EligibleCoupon(
      code: 'FLAT50',
      title: 'Flat discount',
      offer: 'Rs 50 off',
      discountPaise: 5000,
      terms: <String>['One use for each customer.'],
    ),
  ];

  test('couponResultFromJson and eligibleCouponFromJson keep server fields', () {
    final refused = couponResultFromJson(<String, Object?>{
      'code': 'OLD',
      'valid': false,
      'discountPaise': 0,
      'reason': 'This coupon is not valid for this bus company.',
    });
    expect(refused.isValid, isFalse);
    expect(refused.reason, 'This coupon is not valid for this bus company.');

    final item = eligibleCouponFromJson(<String, Object?>{
      'code': 'TENPC',
      'title': 'Ten percent off',
      'offer': '10% off up to Rs 100',
      'discountPaise': 8000,
      'terms': <Object?>[
        'Valid on bookings of Rs 500 or more.',
        'One use for each customer.',
      ],
    });
    expect(item.code, 'TENPC');
    expect(item.offer, '10% off up to Rs 100');
    expect(item.discountPaise, 8000);
    expect(item.terms, hasLength(2));
  });

  testWidgets('shows full server error wrapped without truncation', (
    tester,
  ) async {
    const serverError =
        'This coupon is not valid for this bus company on the selected travel date and fare amount.';
    await tester.pumpWidget(
      _host(
        width: 300,
        _CouponHarness(
          initialCoupon: const CouponState(
            status: CouponStatus.invalid,
            code: 'BADCODE',
            message: serverError,
          ),
          eligibleCoupons: eligible,
          onApplyResult: (code) => CouponState(
            status: CouponStatus.invalid,
            code: code,
            message: serverError,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final errorFinder = find.text(serverError);
    expect(errorFinder, findsOneWidget);
    final errorText = tester.widget<Text>(errorFinder);
    expect(errorText.maxLines, isNull);
    expect(errorText.overflow, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('clears error when code is erased or a new code is typed', (
    tester,
  ) async {
    const serverError = 'This code is not valid for this bus company.';
    await tester.pumpWidget(
      _host(
        _CouponHarness(
          initialCoupon: const CouponState(
            status: CouponStatus.invalid,
            code: 'BAD',
            message: serverError,
          ),
          eligibleCoupons: eligible,
          onApplyResult: (code) => CouponState(
            status: CouponStatus.invalid,
            code: code,
            message: serverError,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(serverError), findsOneWidget);

    // Typing a new code clears the error AND keeps the typed text.
    await tester.enterText(find.byType(TextField), 'NEW1');
    await tester.pumpAndSettle();
    expect(find.text(serverError), findsNothing);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller?.text,
      'NEW1',
    );

    // Apply fails again -> error returns.
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(find.text(serverError), findsOneWidget);

    // Erasing the code clears the error.
    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();
    expect(find.text(serverError), findsNothing);
  });

  testWidgets(
    'lists eligible coupons as tappable cards and tapping applies one',
    (tester) async {
      final appliedCodes = <String>[];
      await tester.pumpWidget(
        _host(
          width: 360,
          _CouponHarness(
            initialCoupon: const CouponState(),
            eligibleCoupons: eligible,
            appliedCodes: appliedCodes,
            onApplyResult: (code) => CouponState(
              status: CouponStatus.applied,
              code: code,
              discountPaise: 8000,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Heading, codes, offer, discount and conditions are visible.
      expect(find.text('Coupons for this booking'), findsOneWidget);
      expect(find.text('TENPC'), findsOneWidget);
      expect(find.text('10% off up to Rs 100'), findsOneWidget);
      expect(find.text('You save ₹80'), findsOneWidget);
      expect(
        find.text(
          'Valid on bookings of Rs 500 or more. One use for each customer.',
        ),
        findsOneWidget,
      );
      expect(find.text('FLAT50'), findsOneWidget);

      // Tapping TENPC applies it through the existing apply flow.
      await tester.tap(find.text('TENPC'));
      await tester.pumpAndSettle();

      expect(appliedCodes, <String>['TENPC']);
      expect(find.textContaining('TENPC applied'), findsOneWidget);
      expect(find.textContaining('₹80'), findsWidgets);
    },
  );
}
