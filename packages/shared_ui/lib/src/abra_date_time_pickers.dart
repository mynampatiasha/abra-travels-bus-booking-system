import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Formats [date] as `YYYY-MM-DD`.
String formatAbraIsoDate(DateTime date) {
  final y = date.year.toString().padLeft(4, '0');
  final m = date.month.toString().padLeft(2, '0');
  final d = date.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

/// Parses a `YYYY-MM-DD` or ISO-8601 string into a local date-only [DateTime].
DateTime? parseAbraIsoDate(String? raw) {
  final trimmed = raw?.trim() ?? '';
  if (trimmed.isEmpty) return null;
  final datePart = trimmed.split('T').first.split(' ').first;
  final parts = datePart.split('-');
  if (parts.length == 3) {
    final y = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    final d = int.tryParse(parts[2]);
    if (y != null && m != null && d != null && m >= 1 && m <= 12 && d >= 1 && d <= 31) {
      final candidate = DateTime(y, m, d);
      if (candidate.year == y && candidate.month == m && candidate.day == d) {
        return candidate;
      }
    }
  }
  final parsed = DateTime.tryParse(trimmed);
  if (parsed == null) return null;
  final local = parsed.isUtc ? parsed.toLocal() : parsed;
  return DateTime(local.year, local.month, local.day);
}

const _monthNames = <String>[
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// Formats [date] as `dd MMM yyyy`, e.g. `19 Dec 2026`.
String formatAbraDisplayDate(DateTime date) {
  final d = date.day.toString().padLeft(2, '0');
  return '$d ${_monthNames[date.month - 1]} ${date.year}';
}

/// Formats [time] in 24-hour `HH:mm` format, e.g. `21:30`.
String formatAbraTime24(TimeOfDay time) {
  final h = time.hour.toString().padLeft(2, '0');
  final m = time.minute.toString().padLeft(2, '0');
  return '$h:$m';
}

/// Parses a 24-hour `HH:mm` (or `H:mm`) string into a [TimeOfDay].
TimeOfDay? parseAbraTime24(String? raw) {
  final trimmed = raw?.trim() ?? '';
  if (trimmed.isEmpty) return null;
  final match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(trimmed);
  if (match == null) return null;
  final h = int.tryParse(match.group(1)!);
  final m = int.tryParse(match.group(2)!);
  if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) {
    return null;
  }
  return TimeOfDay(hour: h, minute: m);
}

DateTime _clampDate(DateTime value, DateTime firstDate, DateTime lastDate) {
  if (value.isBefore(firstDate)) return firstDate;
  if (value.isAfter(lastDate)) return lastDate;
  return value;
}

Widget _responsivePickerDialogWrapper(
  BuildContext context,
  Widget? child, {
  bool force24Hour = false,
  TransitionBuilder? innerBuilder,
}) {
  if (child == null) return const SizedBox.shrink();
  final media = MediaQuery.of(context);
  final updatedMedia = force24Hour
      ? media.copyWith(alwaysUse24HourFormat: true)
      : media;
  final built = innerBuilder != null ? innerBuilder(context, child) : child;
  return MediaQuery(
    data: updatedMedia,
    child: LayoutBuilder(
      builder: (context, constraints) {
        final isCompact =
            constraints.maxHeight < 520 || constraints.maxWidth < 360;
        if (!isCompact) return built;
        return Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: built,
          ),
        );
      },
    ),
  );
}

/// Opens a responsive calendar date picker, clamping [initialDate] into
/// `[firstDate, lastDate]` so it never throws range assertions.
Future<DateTime?> showAbraDatePicker({
  required BuildContext context,
  required DateTime initialDate,
  required DateTime firstDate,
  required DateTime lastDate,
  DateTime? currentDate,
  DatePickerEntryMode initialEntryMode = DatePickerEntryMode.calendar,
  SelectableDayPredicate? selectableDayPredicate,
  String? helpText,
  String? cancelText,
  String? confirmText,
  Locale? locale,
  bool barrierDismissible = true,
  DatePickerMode initialDatePickerMode = DatePickerMode.day,
  TransitionBuilder? builder,
}) {
  final safeInitial = _clampDate(initialDate, firstDate, lastDate);
  return showDatePicker(
    context: context,
    initialDate: safeInitial,
    firstDate: firstDate,
    lastDate: lastDate,
    currentDate: currentDate,
    initialEntryMode: initialEntryMode,
    selectableDayPredicate: selectableDayPredicate,
    helpText: helpText,
    cancelText: cancelText,
    confirmText: confirmText,
    locale: locale,
    barrierDismissible: barrierDismissible,
    initialDatePickerMode: initialDatePickerMode,
    builder: (ctx, child) => _responsivePickerDialogWrapper(
      ctx,
      child,
      innerBuilder: builder,
    ),
  );
}

/// Opens a responsive calendar date-range picker. On tablet/desktop widths
/// (`>= 600px`), constrains the picker into a centered dialog instead of
/// stretching edge-to-edge across the viewport.
Future<DateTimeRange?> showAbraDateRangePicker({
  required BuildContext context,
  DateTimeRange? initialDateRange,
  required DateTime firstDate,
  required DateTime lastDate,
  DateTime? currentDate,
  DatePickerEntryMode initialEntryMode = DatePickerEntryMode.calendar,
  String? helpText,
  String? cancelText,
  String? confirmText,
  String? saveText,
  Locale? locale,
  bool barrierDismissible = true,
  TransitionBuilder? builder,
}) {
  return showDateRangePicker(
    context: context,
    initialDateRange: initialDateRange,
    firstDate: firstDate,
    lastDate: lastDate,
    currentDate: currentDate,
    initialEntryMode: initialEntryMode,
    helpText: helpText,
    cancelText: cancelText,
    confirmText: confirmText,
    saveText: saveText,
    locale: locale,
    barrierDismissible: barrierDismissible,
    builder: (ctx, child) {
      if (child == null) return const SizedBox.shrink();
      final media = MediaQuery.of(ctx);
      final built = builder != null ? builder(ctx, child) : child;
      if (media.size.width < 600) {
        if (media.size.width < 360 || media.size.height < 520) {
          final safeSize = Size(
            math.max(media.size.width, 440),
            math.max(media.size.height, 600),
          );
          return Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: SizedBox(
                width: safeSize.width,
                height: safeSize.height,
                child: MediaQuery(
                  data: media.copyWith(size: safeSize),
                  child: built,
                ),
              ),
            ),
          );
        }
        return built;
      }
      final maxHeight = math.min(680.0, media.size.height * 0.9);
      return Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 520, maxHeight: maxHeight),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: built,
          ),
        ),
      );
    },
  );
}

/// Opens a responsive 24-hour clock picker (`alwaysUse24HourFormat: true`).
Future<TimeOfDay?> showAbraTimePicker({
  required BuildContext context,
  required TimeOfDay initialTime,
  TimePickerEntryMode initialEntryMode = TimePickerEntryMode.dial,
  String? helpText,
  String? cancelText,
  String? confirmText,
  Orientation? orientation,
  bool barrierDismissible = true,
  TransitionBuilder? builder,
}) {
  return showTimePicker(
    context: context,
    initialTime: initialTime,
    initialEntryMode: initialEntryMode,
    helpText: helpText,
    cancelText: cancelText,
    confirmText: confirmText,
    orientation: orientation,
    barrierDismissible: barrierDismissible,
    builder: (ctx, child) => _responsivePickerDialogWrapper(
      ctx,
      child,
      force24Hour: true,
      innerBuilder: builder,
    ),
  );
}

/// A read-only tap-to-pick calendar date field.
///
/// When [controller] is provided, it reads and writes `YYYY-MM-DD` strings so
/// existing form controllers and API payloads stay unchanged.
class AbraDatePickerField extends StatelessWidget {
  const AbraDatePickerField({
    required this.labelText,
    this.controller,
    this.value,
    this.onChanged,
    this.firstDate,
    this.lastDate,
    this.hintText = 'YYYY-MM-DD',
    this.helpText,
    this.validator,
    this.enabled = true,
    this.allowClear = true,
    this.border,
    this.fieldKey,
    super.key,
  });

  final String labelText;
  final TextEditingController? controller;
  final DateTime? value;
  final ValueChanged<DateTime?>? onChanged;
  final DateTime? firstDate;
  final DateTime? lastDate;
  final String hintText;
  final String? helpText;
  final FormFieldValidator<String>? validator;
  final bool enabled;
  final bool allowClear;
  final InputBorder? border;
  final Key? fieldKey;

  DateTime? _currentDate() {
    if (controller != null) return parseAbraIsoDate(controller!.text);
    return value;
  }

  Future<void> _pick(BuildContext context) async {
    if (!enabled) return;
    final now = DateTime.now();
    final first = firstDate ?? DateTime(1990);
    final last = lastDate ?? DateTime(now.year + 10, 12, 31);
    final current = _currentDate() ?? DateTime(now.year, now.month, now.day);
    final picked = await showAbraDatePicker(
      context: context,
      initialDate: current,
      firstDate: first,
      lastDate: last,
      helpText: helpText,
    );
    if (picked == null) return;
    if (controller != null) {
      controller!.text = formatAbraIsoDate(picked);
    }
    onChanged?.call(picked);
  }

  void _clear() {
    if (!enabled) return;
    if (controller != null) {
      controller!.clear();
    }
    onChanged?.call(null);
  }

  Widget _buildField(BuildContext context, bool hasValue) {
    return TextFormField(
      key: fieldKey,
      controller: controller,
      initialValue: controller == null
          ? (value != null ? formatAbraIsoDate(value!) : '')
          : null,
      readOnly: true,
      enabled: enabled,
      validator: validator,
      onTap: enabled ? () => _pick(context) : null,
      decoration: InputDecoration(
        labelText: labelText,
        hintText: hintText,
        border: border,
        suffixIcon: allowClear && hasValue && enabled
            ? IconButton(
                tooltip: 'Clear $labelText',
                icon: const Icon(Icons.close, size: 18),
                onPressed: _clear,
              )
            : const Icon(Icons.calendar_today_outlined, size: 18),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (controller != null) {
      return ValueListenableBuilder<TextEditingValue>(
        valueListenable: controller!,
        builder: (context, textValue, _) =>
            _buildField(context, textValue.text.trim().isNotEmpty),
      );
    }
    return _buildField(context, value != null);
  }
}

/// A read-only tap-to-pick 24-hour clock field (`HH:mm`).
///
/// When [controller] is provided, it reads and writes `HH:mm` strings so
/// existing form controllers and API payloads stay unchanged.
class AbraTimePickerField extends StatelessWidget {
  const AbraTimePickerField({
    required this.labelText,
    this.controller,
    this.value,
    this.onChanged,
    this.hintText = 'HH:mm',
    this.helpText,
    this.validator,
    this.enabled = true,
    this.allowClear = true,
    this.border,
    this.fieldKey,
    super.key,
  });

  final String labelText;
  final TextEditingController? controller;
  final TimeOfDay? value;
  final ValueChanged<TimeOfDay?>? onChanged;
  final String hintText;
  final String? helpText;
  final FormFieldValidator<String>? validator;
  final bool enabled;
  final bool allowClear;
  final InputBorder? border;
  final Key? fieldKey;

  TimeOfDay? _currentTime() {
    if (controller != null) return parseAbraTime24(controller!.text);
    return value;
  }

  Future<void> _pick(BuildContext context) async {
    if (!enabled) return;
    final current = _currentTime() ?? TimeOfDay.now();
    final picked = await showAbraTimePicker(
      context: context,
      initialTime: current,
      helpText: helpText,
    );
    if (picked == null) return;
    if (controller != null) {
      controller!.text = formatAbraTime24(picked);
    }
    onChanged?.call(picked);
  }

  void _clear() {
    if (!enabled) return;
    if (controller != null) {
      controller!.clear();
    }
    onChanged?.call(null);
  }

  Widget _buildField(BuildContext context, bool hasValue) {
    return TextFormField(
      key: fieldKey,
      controller: controller,
      initialValue: controller == null
          ? (value != null ? formatAbraTime24(value!) : '')
          : null,
      readOnly: true,
      enabled: enabled,
      validator: validator,
      onTap: enabled ? () => _pick(context) : null,
      decoration: InputDecoration(
        labelText: labelText,
        hintText: hintText,
        border: border,
        suffixIcon: allowClear && hasValue && enabled
            ? IconButton(
                tooltip: 'Clear $labelText',
                icon: const Icon(Icons.close, size: 18),
                onPressed: _clear,
              )
            : const Icon(Icons.access_time_outlined, size: 18),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (controller != null) {
      return ValueListenableBuilder<TextEditingValue>(
        valueListenable: controller!,
        builder: (context, textValue, _) =>
            _buildField(context, textValue.text.trim().isNotEmpty),
      );
    }
    return _buildField(context, value != null);
  }
}
