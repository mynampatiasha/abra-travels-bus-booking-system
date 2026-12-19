import 'package:flutter/material.dart';

/// The one colour system of the partner dashboard: cards, charts, legends and pop-ups.
///
/// * Series colours are categorical, handed out in this fixed order and never cycled.
/// * A category keeps its colour when the filters change: the colour depends on the category
///   (its place in the full list of the period), not on its place in the filtered chart.
/// * More than [series].length categories fold into "Other", which is neutral grey.
/// * Status colours ([success], [warning], [danger]) are only for status, never for a series.
abstract final class DashboardColors {
  static const blue = Color(0xFF257DE0);
  static const orange = Color(0xFFF47230);
  static const aqua = Color(0xFF00B894);
  static const yellow = Color(0xFFF2A600);
  static const magenta = Color(0xFFEE7FAC);
  static const green = Color(0xFF008A17);
  static const violet = Color(0xFF6A4CE2);
  static const red = Color(0xFFEC4647);

  /// Categorical series colours, in the order they are handed out.
  static const List<Color> series = <Color>[
    blue,
    orange,
    aqua,
    yellow,
    magenta,
    green,
    violet,
    red,
  ];

  /// Neutral parts: "Empty seats", "Not live", "Other".
  static const neutral = Color(0xFFCBD5E1);

  // Status only (text-safe shades, 4.5:1 or more on white).
  static const success = Color(0xFF15803D);
  static const successSoft = Color(0xFFDCFCE7);
  static const warning = Color(0xFFB45309);
  static const danger = Color(0xFFB91C1C);

  // Text (4.5:1 or more on white and on the soft tints).
  static const text = Color(0xFF0F172A);
  static const textMuted = Color(0xFF475569);
  static const title = Color(0xFF0B2A5B);
  static const line = Color(0xFFE2E8F0);
  static const axis = Color(0xFF94A3B8);
  static const surfaceMuted = Color(0xFFF8FAFC);

  /// The series colour of the n-th category (0 based); grey past the palette.
  static Color seriesAt(int index) =>
      index >= 0 && index < series.length ? series[index] : neutral;

  /// The soft tile behind a card icon.
  static Color tintOf(Color base) => Color.alphaBlend(base.withValues(alpha: 0.14), Colors.white);

  /// The icon colour on that tile: the series colour darkened so it reads (3:1 or more) on the tint.
  static Color iconOn(Color base) {
    final hsl = HSLColor.fromColor(base);
    return hsl.withLightness((hsl.lightness * 0.62).clamp(0.0, 1.0)).toColor();
  }

  /// WCAG contrast ratio of two colours.
  static double contrast(Color a, Color b) {
    final la = a.computeLuminance();
    final lb = b.computeLuminance();
    final hi = la > lb ? la : lb;
    final lo = la > lb ? lb : la;
    return (hi + 0.05) / (lo + 0.05);
  }
}

/// Hands out series colours to categories, stable across filters. Build it from the full list of
/// categories of the period (before the route, bus or seat type filters), then ask for any of them.
class CategoryColors {
  CategoryColors(Iterable<String> categories)
    : _order = (categories.toSet().toList()..sort());

  final List<String> _order;

  /// The name under which a category is drawn: itself, or "Other" past the 8th.
  static const other = 'Other';

  bool get folds => _order.length > DashboardColors.series.length;

  /// Categories past the first 7 fold into "Other" (7 + Other = 8 slots) when there are more than 8.
  String bucketOf(String category) {
    if (!folds) return category;
    final i = _order.indexOf(category);
    return i >= 0 && i < DashboardColors.series.length - 1 ? category : other;
  }

  Color colorOf(String category) {
    if (category == other) return DashboardColors.neutral;
    final i = _order.indexOf(category);
    if (i < 0) return DashboardColors.neutral;
    if (folds && i >= DashboardColors.series.length - 1) return DashboardColors.neutral;
    return DashboardColors.seriesAt(i);
  }
}
