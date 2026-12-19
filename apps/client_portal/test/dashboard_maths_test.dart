// The partner dashboard's maths: cards, chart totals and pop-up totals are added up from the
// same filtered rows, so they always agree; each filter changes them the way it should.
import 'package:client_portal/features/dashboard/dashboard_cards.dart';
import 'package:client_portal/features/dashboard/dashboard_colors.dart';
import 'package:client_portal/features/dashboard/dashboard_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/dashboard_fixtures.dart';

DashboardView viewOf(Map<String, Object?> json, [DashboardFilters f = DashboardFilters.defaults]) =>
    DashboardView(DashboardRows.fromJson(json), f);

DashCardSpec card(String key) => dashboardCards.firstWhere((c) => c.key == key);

num sumPoints(List<Point> p) => p.fold<num>(0, (s, x) => s + x.value);
num sumSlices(List<Slice> s) => s.fold<num>(0, (a, x) => a + x.value);

/// Cards, charts and pop-ups agree with each other for this view.
void expectConsistent(DashboardView v) {
  // bookings: card = line chart = seat type pie = pop-up rows
  expect(sumPoints(v.bookingsPerDay), v.bookingCount);
  expect(sumSlices(v.bookingsBySeatType), v.bookingCount);
  expect(card('bookings').rows(v).length, v.bookingCount);
  expect(sumSlices(card('bookings').pie(v).slices), v.bookingCount);
  // money: your fare + commission + refunds you bore = gross, everywhere
  expect(v.yourFarePaise + v.commissionPaise + v.refundBorePaise, v.grossPaise);
  expect(sumSlices(v.grossSplit), v.grossPaise);
  expect(sumPoints(v.farePerDay), v.yourFarePaise);
  expect(card('fare').value(v), inr(v.yourFarePaise));
  final foot = card('fare').foot!(v);
  if (v.bookings.isNotEmpty) expect(foot![7], inr(v.yourFarePaise));
  // occupancy: card = pie = pop-up foot
  expect(sumSlices(v.seatsSoldSplit), v.seatsTotal);
  expect(card('occupancy').value(v), pctText(v.occupancy));
  expect(card('occupancy').rows(v).length, v.trips.length);
  expect(sumSlices(v.captainAssigned), v.trips.length);
}

void main() {
  group('the brief fixture (2 bookings × ₹880 gross, 6 trips of 28 seats)', () {
    final v = viewOf(briefRows());

    test('cards', () {
      expect(card('bookings').value(v), '2');
      expect(card('fare').value(v), '₹1,600');
      expect(v.grossPaise, 176000);
      expect(inr(v.grossPaise), '₹1,760');
      expect(inr(v.commissionPaise), '₹160');
      expect(v.refundBorePaise, 0);
      expect(v.seatsSold, 2);
      expect(v.seatsTotal, 168);
      expect(card('occupancy').value(v), '1.2%');
      expect(card('upcoming').value(v), '0');
      expect(card('buses').value(v), '1');
      expect(card('live').value(v), '0');
      expect(card('captains').value(v), '0');
      expect(card('rating').value(v), '–', reason: 'no ratings: a dash, never a made-up number');
    });

    test('cards, charts and pop-ups agree', () => expectConsistent(v));

    test('labels name the period; "now" cards do not', () {
      expect(card('bookings').label(v), 'Bookings, last 30 days');
      expect(card('fare').label(v), 'Your fare, last 30 days');
      expect(card('upcoming').label(v), 'Upcoming trips, next 7 days');
      expect(card('buses').label(v), 'Active buses');
      expect([for (final c in dashboardCards) if (c.now) c.key], ['buses', 'live', 'captains']);
      final today = viewOf(briefRows(period: 'today'), const DashboardFilters(period: 'today'));
      expect(card('rating').label(today), 'Customer rating, today');
    });

    test('pop-up line names every filter', () {
      expect(v.filterText(), 'Last 30 days · All routes · All buses · All seat types');
    });

    test('captain donut: 3 of 6 trips have a captain', () {
      expect(v.captainAssigned.map((s) => s.value), [3, 3]);
    });
  });

  group('filters', () {
    test('seat type changes bookings and fare only', () {
      final all = viewOf(briefRows());
      final v = viewOf(briefRows(), const DashboardFilters(seatType: 'AC Seater'));
      expect(v.bookingCount, 1);
      expect(card('fare').value(v), '₹800');
      expect(v.grossPaise, 88000);
      expect(card('occupancy').value(v), card('occupancy').value(all), reason: 'seat type does not touch trips');
      expect(v.trips.length, all.trips.length);
      expect(v.filterText(), contains('AC Seater'));
      expectConsistent(v);
    });

    test('a bus with no rows empties bookings, fare and occupancy (shown as –)', () {
      final json = briefRows();
      (json['buses']! as List).add(<String, Object?>{
        'id': busTs, 'reg': 'TS09XY0001', 'name': 'Second', 'status': 'INACTIVE', 'active': false, 'liveNow': false,
      });
      final v = viewOf(json, const DashboardFilters(busId: busTs));
      expect(v.bookingCount, 0);
      expect(card('fare').value(v), '₹0');
      expect(card('occupancy').value(v), '–');
      expect(card('buses').value(v), '0', reason: 'the bus filter applies to active buses');
      expect(card('captains').rows(v).length, 3, reason: 'captains are not filtered by bus');
      expectConsistent(v);
    });

    test('route filter keeps only that route\'s bookings and trips', () {
      final json = briefRows();
      (json['trips']! as List).add(
        tripJson('TRP-2001', day: '2026-12-13', routeId: routeHydChn, route: 'Hyderabad to Chennai', booked: 14),
      );
      (json['bookings']! as List).add(
        bookingJson('PNR-2001A', day: '2026-12-10', tripCode: 'TRP-2001', routeId: routeHydChn, gross: 110000, commission: 10000),
      );
      final all = viewOf(json);
      expect(all.bookingCount, 3);
      expect(all.seatsTotal, 196);
      expect(all.seatsSold, 16);
      expect(card('occupancy').value(all), '8.2%');
      final chn = viewOf(json, const DashboardFilters(routeId: routeHydChn));
      expect(chn.bookingCount, 1);
      expect(card('fare').value(chn), '₹1,000');
      expect(card('occupancy').value(chn), '50%');
      final blr = viewOf(json, const DashboardFilters(routeId: routeHydBlr));
      expect(card('fare').value(blr), '₹1,600');
      expect(card('occupancy').value(blr), '1.2%');
      for (final v in [all, chn, blr]) {
        expectConsistent(v);
      }
      expect(all.routeOptions.map((o) => o.label), ['Hyderabad to Bengaluru', 'Hyderabad to Chennai']);
    });

    test('period goes to the server; clear returns the default', () {
      expect(periodQuery(const DashboardFilters().periodKey), {'period': '30d'});
      expect(periodQuery(const DashboardFilters(period: 'all').periodKey), {'period': 'all'});
      expect(
        periodQuery(const DashboardFilters(period: 'custom', from: '2026-12-07', to: '2026-12-09').periodKey),
        {'period': 'custom', 'from': '2026-12-07', 'to': '2026-12-09'},
      );
      expect(const DashboardFilters(seatType: 'x').isDefault, isFalse);
      expect(DashboardFilters.defaults.isDefault, isTrue);
    });

    test('all time runs the day charts from the first row to today', () {
      final json = briefRows(period: 'all');
      (json['period']! as Map)['fromDay'] = null;
      final v = viewOf(json, const DashboardFilters(period: 'all'));
      expect(v.days.first, '2026-12-05');
      expect(v.days.last, '2026-12-18');
      expectConsistent(v);
    });
  });

  group('ST-6002: one booking of 2 seats, seat 2 refunded by Abra', () {
    final v = viewOf(st6002Rows());

    test('1 booking and 2 seats, counted apart', () {
      expect(card('bookings').value(v), '1');
      expect(v.seatCount, 2);
      expect(card('bookings').caption!(v), '1 booking · 2 seats');
    });

    test('the Abra refund does not reduce your fare and is not a refund you bore', () {
      expect(card('fare').value(v), '₹1,600');
      expect(inr(v.grossPaise), '₹1,760');
      expect(inr(v.commissionPaise), '₹160');
      expect(v.grossSplit.map((s) => s.value), [160000, 16000, 0]);
      expect(inr(v.refundedByAbraPaise), '₹880');
      final cols = card('fare').columns(v).map((c) => c.title).toList();
      expect(cols.last, 'Refunded by Abra (not charged to you)');
      expect(card('fare').foot!(v)!.last, '₹880');
      expectConsistent(v);
    });
  });

  group('colours', () {
    test('a seat type keeps its colour when the filters change', () {
      final all = viewOf(briefRows());
      final one = viewOf(briefRows(), const DashboardFilters(seatType: 'AC Seater'));
      Color colorOf(DashboardView v, String label) => v.bookingsBySeatType.firstWhere((s) => s.label == label).color;
      expect(colorOf(one, 'AC Seater'), colorOf(all, 'AC Seater'));
      expect(colorOf(all, 'AC Seater'), DashboardColors.blue);
      expect(colorOf(all, 'AC Semi-sleeper'), DashboardColors.orange);
    });

    test('series colours come in the fixed order; past 8 categories fold into a grey "Other"', () {
      expect(DashboardColors.series.map((c) => c.toARGB32()), [
        0xFF257DE0, 0xFFF47230, 0xFF00B894, 0xFFF2A600, 0xFFEE7FAC, 0xFF008A17, 0xFF6A4CE2, 0xFFEC4647,
      ]);
      final eight = CategoryColors([for (var i = 0; i < 8; i++) 'T$i']);
      expect(eight.colorOf('T7'), DashboardColors.red);
      expect(eight.bucketOf('T7'), 'T7');
      final nine = CategoryColors([for (var i = 0; i < 9; i++) 'T$i']);
      expect(nine.bucketOf('T6'), 'T6');
      expect(nine.bucketOf('T7'), 'Other');
      expect(nine.bucketOf('T8'), 'Other');
      expect(nine.colorOf('Other'), DashboardColors.neutral);
    });

    test('each card has its own icon tint', () {
      expect(dashboardCards.map((c) => c.tint).toSet().length, 8);
    });

    test('text colours meet 4.5:1 on white and on the soft tints', () {
      for (final t in [DashboardColors.text, DashboardColors.textMuted, DashboardColors.title, DashboardColors.success]) {
        expect(DashboardColors.contrast(t, Colors.white), greaterThanOrEqualTo(4.5));
      }
      expect(DashboardColors.contrast(DashboardColors.success, DashboardColors.successSoft), greaterThanOrEqualTo(4.5));
      for (final c in DashboardColors.series) {
        expect(DashboardColors.contrast(DashboardColors.iconOn(c), DashboardColors.tintOf(c)), greaterThanOrEqualTo(3));
      }
    });
  });

  test('money and percent texts', () {
    expect(inr(176000), '₹1,760');
    expect(inr(12345678), '₹1,23,456.78');
    expect(pct1(2, 168), 1.2);
    expect(pctText(pct1(2, 168)), '1.2%');
    expect(pctText(pct1(0, 0)), '–');
    expect(pctText(100), '100%');
  });
}
