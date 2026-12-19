import 'package:flutter/material.dart';
import 'package:shared_ui/shared_ui.dart';

import 'dashboard_colors.dart';
import 'dashboard_data.dart';

/// The filters on the dashboard itself, in the style of the other portal pages' filter bars
/// (Captains and crew): outlined dropdowns, a Clear button, and a hint of what each filter changes.
class DashboardFilterBar extends StatelessWidget {
  const DashboardFilterBar({
    required this.filters,
    required this.view,
    required this.onChanged,
    required this.narrow,
    super.key,
  });

  final DashboardFilters filters;

  /// The current view (for the route, bus and seat type options); null while loading.
  final DashboardView? view;
  final ValueChanged<DashboardFilters> onChanged;
  final bool narrow;

  static const hint =
      'Period, route and bus apply to the cards and charts marked with a period. '
      'Seat type applies to bookings and fare only. Cards marked "now" show the current state; '
      'upcoming trips are always the next 7 days.';

  Future<void> _pickRange(BuildContext context) async {
    final now = DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30));
    final today = DateTime(now.year, now.month, now.day);
    DateTime? parse(String? d) => d == null ? null : DateTime.tryParse(d);
    final from = parse(filters.from);
    final to = parse(filters.to);
    final picked = await showAbraDateRangePicker(
      context: context,
      firstDate: DateTime(today.year - 3),
      lastDate: today,
      initialDateRange: from != null && to != null ? DateTimeRange(start: from, end: to) : null,
    );
    if (picked == null) return;
    String day(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    onChanged(filters.copyWith(period: 'custom', from: day(picked.start), to: day(picked.end)));
  }

  @override
  Widget build(BuildContext context) {
    InputDecoration deco(String label) => InputDecoration(
      labelText: label,
      isDense: true,
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
    );
    final width = narrow ? double.infinity : 190.0;

    Widget drop({
      required String key,
      required String label,
      required String? value,
      required String allLabel,
      required List<Option> options,
      required ValueChanged<String?> onPick,
    }) {
      final known = value == null || options.any((o) => o.value == value);
      return SizedBox(
        width: width,
        child: DropdownButtonFormField<String>(
          key: ValueKey('filter-$key-${value ?? 'all'}'),
          isExpanded: true,
          initialValue: known ? (value ?? '') : '',
          decoration: deco(label),
          items: [
            DropdownMenuItem(value: '', child: Text(allLabel)),
            for (final o in options)
              DropdownMenuItem(value: o.value, child: Text(o.label, overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) => onPick(v == null || v.isEmpty ? null : v),
        ),
      );
    }

    final v = view;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: DashboardColors.line),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 12,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          SizedBox(
            width: width,
            child: DropdownButtonFormField<String>(
              key: ValueKey('filter-period-${filters.period}'),
              isExpanded: true,
              initialValue: filters.period,
              decoration: deco('Period'),
              items: [
                for (final e in periodLabels.entries)
                  DropdownMenuItem(value: e.key, child: Text(e.value)),
              ],
              onChanged: (p) {
                if (p == null) return;
                if (p == 'custom') {
                  _pickRange(context);
                } else {
                  onChanged(filters.copyWith(period: p));
                }
              },
            ),
          ),
          if (filters.period == 'custom' && filters.from != null && filters.to != null)
            OutlinedButton.icon(
              key: const ValueKey('filter-custom-range'),
              icon: const Icon(Icons.date_range, size: 16),
              label: Text('${dayLabel(filters.from!)} to ${dayLabel(filters.to!)}'),
              onPressed: () => _pickRange(context),
            ),
          drop(
            key: 'route',
            label: 'Route',
            value: filters.routeId,
            allLabel: 'All routes',
            options: v?.routeOptions ?? const [],
            onPick: (x) => onChanged(filters.copyWith(routeId: () => x)),
          ),
          drop(
            key: 'bus',
            label: 'Bus',
            value: filters.busId,
            allLabel: 'All buses',
            options: v?.busOptions ?? const [],
            onPick: (x) => onChanged(filters.copyWith(busId: () => x)),
          ),
          drop(
            key: 'seat',
            label: 'Seat type',
            value: filters.seatType,
            allLabel: 'All seat types',
            options: v?.seatTypeOptions ?? const [],
            onPick: (x) => onChanged(filters.copyWith(seatType: () => x)),
          ),
          OutlinedButton.icon(
            key: const ValueKey('filter-clear'),
            icon: const Icon(Icons.close, size: 16),
            label: const Text('Clear'),
            onPressed: filters.isDefault ? null : () => onChanged(DashboardFilters.defaults),
          ),
          const SizedBox(
            width: double.infinity,
            child: Text(hint, style: TextStyle(fontSize: 12, color: DashboardColors.textMuted)),
          ),
        ],
      ),
    );
  }
}
