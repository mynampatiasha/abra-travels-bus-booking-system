import 'package:flutter/material.dart';

import 'abra_date_time_pickers.dart';

/// The pieces of the approved list page layout, shared by the admin app and
/// the client portal:
///
/// 1. [AbraFilterBar]: the filters first (search, From/To with a calendar,
///    the page's own filters, ✕ Clear), then Export Excel and ＋ New at the
///    end of the same bar. [AbraFilterChips] under it name the active filters.
///    On a phone the filters stack and the buttons go full width.
/// 2. [AbraSummaryCards]: gradient [AbraSummaryCard]s, four a row on big
///    screens, one row that swipes sideways and snaps on a phone.
/// 3. The table: see `AbraGridTable` and `AbraTableFrame` in shared_theme.
///
/// None of these load data or decide anything: the page passes in its own
/// values and callbacks.
abstract final class AbraListPageStyle {
  static const Color barBorder = Color(0xFFE2E8F0);
  static const Color fieldBorder = Color(0xFF94A3B8);
  static const Color fieldLabel = Color(0xFF475569);
  static const Color fieldText = Color(0xFF0F172A);
  static const Color action = Color(0xFF1976D2);
  static const Color chipBackground = Color(0xFFE3EDFB);
  static const Color chipText = Color(0xFF0B4FA8);
  static const Color icon = Color(0xFF64748B);

  static const double fieldHeight = 44;
  static const double gap = 10;

  /// Below this width the bar stacks its filters and its buttons go full width.
  static const double phoneWidth = 600;

  /// The widths of the fields on a wide bar.
  static const double searchWidth = 280;
  static const double fieldWidth = 170;
  static const double dateWidth = 156;

  static const BorderRadius fieldRadius = BorderRadius.all(Radius.circular(10));

  /// The look of a filter field: a 44 px outlined box with its label on the
  /// border.
  static InputDecoration field({
    String? label,
    String? hint,
    Widget? prefixIcon,
    Widget? suffixIcon,
  }) {
    const outline = OutlineInputBorder(
      borderRadius: fieldRadius,
      borderSide: BorderSide(color: fieldBorder),
    );
    return InputDecoration(
      labelText: label,
      hintText: hint,
      isDense: true,
      filled: true,
      fillColor: Colors.white,
      floatingLabelBehavior: label == null
          ? null
          : FloatingLabelBehavior.always,
      labelStyle: const TextStyle(color: fieldLabel, fontSize: 13),
      floatingLabelStyle: const TextStyle(color: fieldLabel, fontSize: 13),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      constraints: const BoxConstraints(minHeight: fieldHeight),
      prefixIcon: prefixIcon,
      prefixIconColor: icon,
      suffixIcon: suffixIcon,
      suffixIconColor: icon,
      border: outline,
      enabledBorder: outline,
      focusedBorder: const OutlineInputBorder(
        borderRadius: fieldRadius,
        borderSide: BorderSide(color: action, width: 2),
      ),
    );
  }

  /// `dd MMM yyyy` for a filter field or chip.
  static String date(DateTime day) {
    const months = <String>[
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return '${day.day.toString().padLeft(2, '0')} '
        '${months[day.month - 1]} ${day.year}';
  }
}

/// Whether [context] is phone-sized for the list page layout.
bool abraListIsPhone(BuildContext context) =>
    MediaQuery.sizeOf(context).width < AbraListPageStyle.phoneWidth;

/// The filter bar: [filters] (each a field from this file, or any widget),
/// ✕ Clear when [onClear] is given, then [actions] (Export, ＋ New…) at the
/// end of the same bar.
///
/// On a wide bar the filters wrap on the left and the actions stay at the end
/// of the first line. On a phone every filter takes the full width, one under
/// the other, and so does every action.
class AbraFilterBar extends StatelessWidget {
  const AbraFilterBar({
    required this.filters,
    this.onClear,
    this.clearLabel = 'Clear',
    this.clearButtonKey,
    this.actions = const <Widget>[],
    this.chips,
    super.key,
  });

  final List<Widget> filters;

  /// Clears every filter; null hides ✕ Clear (nothing to clear).
  final VoidCallback? onClear;
  final String clearLabel;
  final Key? clearButtonKey;
  final List<Widget> actions;

  /// Shown under the bar: usually [AbraFilterChips].
  final Widget? chips;

  @override
  Widget build(BuildContext context) {
    final clear = onClear == null
        ? null
        : AbraClearFiltersButton(
            key: clearButtonKey,
            onPressed: onClear!,
            label: clearLabel,
          );
    final bar = DecoratedBox(
      key: const Key('abraFilterBar'),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.all(Radius.circular(16)),
        border: Border.fromBorderSide(
          BorderSide(color: AbraListPageStyle.barBorder),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: LayoutBuilder(
          builder: (context, constraints) {
            const gap = AbraListPageStyle.gap;
            final width = constraints.maxWidth;
            if (width < AbraListPageStyle.phoneWidth - 24) {
              return _AbraFilterScope(
                phone: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    for (final filter in filters) ...<Widget>[
                      filter,
                      const SizedBox(height: gap),
                    ],
                    if (clear != null)
                      Align(alignment: Alignment.centerLeft, child: clear),
                    if (actions.isNotEmpty) ...<Widget>[
                      if (filters.isNotEmpty || clear != null)
                        const SizedBox(height: gap / 2),
                      for (var i = 0; i < actions.length; i++) ...<Widget>[
                        if (i > 0) const SizedBox(height: gap),
                        actions[i],
                      ],
                    ],
                  ],
                ),
              );
            }
            final left = <Widget>[...filters, ?clear];
            final trailing = Wrap(
              spacing: gap,
              runSpacing: gap,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: actions,
            );
            // Wide: the actions keep the end of the first line when they fit
            // comfortably beside the filters; longer action rows flow cleanly.
            if (filters.isEmpty || (width >= 1000 && actions.length <= 2)) {
              return _AbraFilterScope(
                phone: false,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Expanded(
                      child: Wrap(
                        spacing: gap,
                        runSpacing: gap + 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: left,
                      ),
                    ),
                    if (actions.isNotEmpty) ...<Widget>[
                      const SizedBox(width: gap),
                      trailing,
                    ],
                  ],
                ),
              );
            }
            // Medium: one flow, the actions after the filters.
            return _AbraFilterScope(
              phone: false,
              child: Wrap(
                spacing: gap,
                runSpacing: gap + 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[...left, ...actions],
              ),
            );
          },
        ),
      ),
    );
    if (chips == null) return bar;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[bar, chips!],
    );
  }
}

/// Tells the fields inside an [AbraFilterBar] whether to take the full width.
class _AbraFilterScope extends InheritedWidget {
  const _AbraFilterScope({required this.phone, required super.child});

  final bool phone;

  static bool phoneOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_AbraFilterScope>()?.phone ??
      abraListIsPhone(context);

  @override
  bool updateShouldNotify(_AbraFilterScope oldWidget) =>
      phone != oldWidget.phone;
}

/// A filter of [width] on a wide bar, the full width on a phone.
class AbraFilterSlot extends StatelessWidget {
  const AbraFilterSlot({
    required this.child,
    this.width = AbraListPageStyle.fieldWidth,
    super.key,
  });

  final double width;
  final Widget child;

  @override
  Widget build(BuildContext context) => _AbraFilterScope.phoneOf(context)
      ? child
      : SizedBox(width: width, child: child);
}

/// The universal search field.
class AbraFilterSearch extends StatelessWidget {
  const AbraFilterSearch({
    required this.controller,
    required this.onChanged,
    this.onSubmitted,
    this.hint = 'Search…',
    this.label,
    this.width = AbraListPageStyle.searchWidth,
    this.fieldKey,
    super.key,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  /// Enter (or the keyboard's search key) pressed.
  final ValueChanged<String>? onSubmitted;
  final String hint;
  final String? label;
  final double width;
  final Key? fieldKey;

  @override
  Widget build(BuildContext context) => AbraFilterSlot(
    width: width,
    child: TextField(
      key: fieldKey,
      controller: controller,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      textInputAction: TextInputAction.search,
      style: const TextStyle(fontSize: 15, color: AbraListPageStyle.fieldText),
      decoration: AbraListPageStyle.field(
        label: label,
        hint: hint,
        prefixIcon: const Icon(Icons.search, size: 20),
      ),
    ),
  );
}

/// A choice among fixed values. [items] maps each value to its label; the
/// first entry, with the value `''` (or null), is "All".
class AbraFilterDropdown<T> extends StatelessWidget {
  const AbraFilterDropdown({
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
    this.width = AbraListPageStyle.fieldWidth,
    this.fieldKey,
    super.key,
  });

  final String label;
  final T? value;
  final Map<T?, String> items;
  final ValueChanged<T?> onChanged;
  final double width;
  final Key? fieldKey;

  @override
  Widget build(BuildContext context) => AbraFilterSlot(
    key: fieldKey,
    width: width,
    // A new value from outside (✕ Clear, a summary card) starts a fresh field.
    child: DropdownButtonFormField<T?>(
      key: ValueKey<Object?>(value),
      initialValue: items.containsKey(value) ? value : null,
      isExpanded: true,
      style: const TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w500,
        color: AbraListPageStyle.fieldText,
      ),
      decoration: AbraListPageStyle.field(label: label),
      items: <DropdownMenuItem<T?>>[
        for (final entry in items.entries)
          DropdownMenuItem<T?>(
            value: entry.key,
            child: Text(entry.value, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: onChanged,
    ),
  );
}

/// A day, picked on a calendar. Shows `dd MMM yyyy`, or nothing.
class AbraFilterDate extends StatelessWidget {
  const AbraFilterDate({
    required this.label,
    required this.value,
    required this.onChanged,
    this.firstDate,
    this.lastDate,
    this.width = AbraListPageStyle.dateWidth,
    this.fieldKey,
    super.key,
  });

  final String label;
  final DateTime? value;

  /// The picked day, or null when the field is cleared.
  final ValueChanged<DateTime?> onChanged;
  final DateTime? firstDate;
  final DateTime? lastDate;
  final double width;
  final Key? fieldKey;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final first = firstDate ?? DateTime(2020);
    final last = lastDate ?? DateTime(now.year + 5, 12, 31);
    return AbraFilterSlot(
      width: width,
      child: InkWell(
        key: fieldKey,
        borderRadius: AbraListPageStyle.fieldRadius,
        onTap: () async {
          var initial = value ?? now;
          if (initial.isBefore(first)) initial = first;
          if (initial.isAfter(last)) initial = last;
          final picked = await showAbraDatePicker(
            context: context,
            initialDate: initial,
            firstDate: first,
            lastDate: last,
          );
          if (picked != null) onChanged(picked);
        },
        child: InputDecorator(
          isEmpty: false,
          decoration: AbraListPageStyle.field(
            label: label,
            suffixIcon: value == null
                ? const Icon(Icons.calendar_today_outlined, size: 18)
                : IconButton(
                    tooltip: 'Clear $label',
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () => onChanged(null),
                  ),
          ),
          child: Text(
            value == null ? 'dd mmm yyyy' : AbraListPageStyle.date(value!),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: value == null
                  ? AbraListPageStyle.icon
                  : AbraListPageStyle.fieldText,
            ),
          ),
        ),
      ),
    );
  }
}

/// ✕ Clear: removes every filter.
class AbraClearFiltersButton extends StatelessWidget {
  const AbraClearFiltersButton({
    required this.onPressed,
    this.label = 'Clear',
    super.key,
  });

  final VoidCallback onPressed;
  final String label;

  @override
  Widget build(BuildContext context) => TextButton(
    key: const Key('abraClearFilters'),
    onPressed: onPressed,
    style: TextButton.styleFrom(
      foregroundColor: AbraListPageStyle.action,
      minimumSize: const Size(0, AbraListPageStyle.fieldHeight),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
    ),
    child: Text('✕ $label'),
  );
}

/// An action at the end of the filter bar: [primary] is the filled ＋ New
/// button, otherwise an outlined one (Export Excel, Import…). On a phone it
/// takes the full width.
class AbraBarButton extends StatelessWidget {
  const AbraBarButton({
    required this.label,
    required this.onPressed,
    this.icon,
    this.primary = false,
    this.busy = false,
    this.tooltip,
    super.key,
  });

  /// ＋ New … (or Add): the page's create action.
  const AbraBarButton.create({
    required String label,
    required VoidCallback? onPressed,
    IconData icon = Icons.add,
    Key? key,
  }) : this(
         label: label,
         onPressed: onPressed,
         icon: icon,
         primary: true,
         key: key,
       );

  /// Export Excel.
  const AbraBarButton.export({
    required VoidCallback? onPressed,
    String label = 'Export Excel',
    bool busy = false,
    Key? key,
  }) : this(
         label: label,
         onPressed: onPressed,
         icon: Icons.download,
         busy: busy,
         key: key,
       );

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool primary;
  final bool busy;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final phone = _AbraFilterScope.phoneOf(context);
    final iconWidget = busy
        ? const SizedBox.square(
            dimension: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : icon == null
        ? null
        : Icon(icon, size: 18);
    final minimum = Size(phone ? double.infinity : 0, 44);
    const shape = RoundedRectangleBorder(
      borderRadius: AbraListPageStyle.fieldRadius,
    );
    final Widget button = primary
        ? FilledButton.icon(
            onPressed: onPressed,
            icon: iconWidget,
            label: Text(label),
            style: FilledButton.styleFrom(
              backgroundColor: AbraListPageStyle.action,
              foregroundColor: Colors.white,
              minimumSize: minimum,
              shape: shape,
              padding: const EdgeInsets.symmetric(horizontal: 18),
              textStyle: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 15,
              ),
            ),
          )
        : OutlinedButton.icon(
            onPressed: onPressed,
            icon: iconWidget,
            label: Text(label),
            style: OutlinedButton.styleFrom(
              foregroundColor: AbraListPageStyle.action,
              backgroundColor: Colors.white,
              side: const BorderSide(color: AbraListPageStyle.action),
              minimumSize: minimum,
              shape: shape,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              textStyle: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 14,
              ),
            ),
          );
    return tooltip == null ? button : Tooltip(message: tooltip, child: button);
  }
}

/// One active filter under the bar: `Status: SENT`.
class AbraFilterChipData {
  const AbraFilterChipData(this.label, this.value, {this.onRemove});

  final String label;
  final String value;

  /// Removes just this filter; null shows the chip without a ✕.
  final VoidCallback? onRemove;
}

/// The active filters, as small chips under the filter bar. Shows nothing
/// when [chips] is empty.
class AbraFilterChips extends StatelessWidget {
  const AbraFilterChips({required this.chips, super.key});

  final List<AbraFilterChipData> chips;

  @override
  Widget build(BuildContext context) {
    if (chips.isEmpty) return const SizedBox.shrink();
    return Padding(
      key: const Key('abraFilterChips'),
      padding: const EdgeInsets.fromLTRB(2, 10, 2, 0),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: <Widget>[
          for (final chip in chips)
            Container(
              padding: EdgeInsets.fromLTRB(
                10,
                4,
                chip.onRemove == null ? 10 : 4,
                4,
              ),
              decoration: const BoxDecoration(
                color: AbraListPageStyle.chipBackground,
                borderRadius: BorderRadius.all(Radius.circular(99)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    '${chip.label}: ${chip.value}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AbraListPageStyle.chipText,
                    ),
                  ),
                  if (chip.onRemove != null) ...<Widget>[
                    const SizedBox(width: 2),
                    InkWell(
                      onTap: chip.onRemove,
                      customBorder: const CircleBorder(),
                      child: const Padding(
                        padding: EdgeInsets.all(2),
                        child: Icon(
                          Icons.close,
                          size: 12,
                          color: AbraListPageStyle.chipText,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// The colour of a summary card.
enum AbraCardTone {
  blue(Color(0xFF1D63D8), Color(0xFF3B82F6)),
  green(Color(0xFF15803D), Color(0xFF22C55E)),
  amber(Color(0xFFB45309), Color(0xFFF59E0B)),
  violet(Color(0xFF6D28D9), Color(0xFFA78BFA));

  const AbraCardTone(this.start, this.end);

  final Color start;
  final Color end;

  /// blue, green, amber, violet, blue… for the card at [index].
  static AbraCardTone at(int index) => values[index % values.length];
}

/// A summary card: about 80 px tall, a gradient, the icon in a soft white
/// rounded square beside the number and its label. [onTap] null makes it a
/// plain count; [selected] marks the card whose filter is on.
class AbraSummaryCard extends StatefulWidget {
  const AbraSummaryCard({
    required this.icon,
    required this.value,
    required this.label,
    this.tone = AbraCardTone.blue,
    this.selected = false,
    this.onTap,
    super.key,
  });

  final IconData icon;

  /// The number, already formatted (`-` while it loads).
  final String value;
  final String label;
  final AbraCardTone tone;
  final bool selected;
  final VoidCallback? onTap;

  @override
  State<AbraSummaryCard> createState() => _AbraSummaryCardState();
}

class _AbraSummaryCardState extends State<AbraSummaryCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final lift = _hover && widget.onTap != null;
    final card = AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      transform: Matrix4.translationValues(0, lift ? -2 : 0, 0),
      constraints: const BoxConstraints(minHeight: 80),
      decoration: BoxDecoration(
        borderRadius: const BorderRadius.all(Radius.circular(14)),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[widget.tone.start, widget.tone.end],
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Color.fromRGBO(15, 23, 42, lift ? 0.16 : 0.10),
            blurRadius: lift ? 26 : 20,
            offset: Offset(0, lift ? 12 : 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: const BorderRadius.all(Radius.circular(14)),
        child: Stack(
          children: <Widget>[
            const Positioned(
              right: -26,
              top: -26,
              child: SizedBox.square(
                dimension: 90,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Color(0x1FFFFFFF),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 16, 14),
              child: Row(
                children: <Widget>[
                  Container(
                    width: 42,
                    height: 42,
                    decoration: const BoxDecoration(
                      color: Color(0x38FFFFFF),
                      borderRadius: BorderRadius.all(Radius.circular(12)),
                    ),
                    child: Icon(widget.icon, color: Colors.white, size: 20),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          widget.value,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 26,
                            fontWeight: FontWeight.w800,
                            height: 1,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          widget.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xF2FFFFFF),
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    // The selected outline sits 2 px outside the card, as a CSS outline:
    // it takes no room, so a selected card stays in line with the others.
    final outlined = Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        card,
        if (widget.selected)
          const Positioned(
            left: -5,
            top: -5,
            right: -5,
            bottom: -5,
            child: IgnorePointer(
              child: DecoratedBox(
                key: Key('abraSummaryCardSelected'),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.all(Radius.circular(19)),
                  border: Border.fromBorderSide(
                    BorderSide(color: Color(0xFF0F172A), width: 3),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
    return Semantics(
      button: widget.onTap != null,
      selected: widget.selected,
      label: '${widget.value} ${widget.label}',
      excludeSemantics: true,
      child: MouseRegion(
        cursor: widget.onTap == null
            ? MouseCursor.defer
            : SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(onTap: widget.onTap, child: outlined),
      ),
    );
  }
}

/// The summary cards: four a row on big screens; on a phone (under 760 px
/// of room) one row that swipes sideways and snaps each card into place.
class AbraSummaryCards extends StatelessWidget {
  const AbraSummaryCards({required this.cards, super.key});

  final List<Widget> cards;

  static const double _gap = 14;

  @override
  Widget build(BuildContext context) {
    if (cards.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      key: const Key('abraSummaryCards'),
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        if (width > 760) {
          final rows = <List<Widget>>[];
          for (var i = 0; i < cards.length; i += 4) {
            rows.add(
              cards.sublist(i, i + 4 > cards.length ? cards.length : i + 4),
            );
          }
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              for (var r = 0; r < rows.length; r++) ...<Widget>[
                if (r > 0) const SizedBox(height: _gap),
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      for (var c = 0; c < 4; c++) ...<Widget>[
                        if (c > 0) const SizedBox(width: _gap),
                        Expanded(
                          child: c < rows[r].length
                              ? rows[r][c]
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          );
        }
        final cardWidth = (width * 0.72).clamp(0, 220).toDouble();
        const gap = 12.0;
        return SizedBox(
          height: 80 + 14 + 10,
          child: ListView.separated(
            key: const Key('abraSummaryCardsScroll'),
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(2, 4, 2, 10),
            clipBehavior: Clip.none,
            physics: _SnapPhysics(extent: cardWidth + gap),
            itemCount: cards.length,
            separatorBuilder: (context, _) => const SizedBox(width: gap),
            itemBuilder: (context, i) =>
                SizedBox(width: cardWidth, child: cards[i]),
          ),
        );
      },
    );
  }
}

/// Lets a sideways row of cards come to rest with a card at its start.
class _SnapPhysics extends ScrollPhysics {
  const _SnapPhysics({required this.extent, super.parent});

  final double extent;

  @override
  _SnapPhysics applyTo(ScrollPhysics? ancestor) =>
      _SnapPhysics(extent: extent, parent: buildParent(ancestor));

  double _target(ScrollMetrics position, double velocity) {
    var page = position.pixels / extent;
    if (velocity < -tolerance.velocity) {
      page -= 0.5;
    } else if (velocity > tolerance.velocity) {
      page += 0.5;
    }
    return (page.roundToDouble() * extent).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
  }

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    if ((velocity <= 0 && position.pixels <= position.minScrollExtent) ||
        (velocity >= 0 && position.pixels >= position.maxScrollExtent)) {
      return super.createBallisticSimulation(position, velocity);
    }
    final target = _target(position, velocity);
    if ((target - position.pixels).abs() < tolerance.distance) return null;
    return ScrollSpringSimulation(
      spring,
      position.pixels,
      target,
      velocity,
      tolerance: tolerance,
    );
  }

  @override
  bool get allowImplicitScrolling => false;
}
