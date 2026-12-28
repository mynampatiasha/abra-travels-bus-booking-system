import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_models/shared_models.dart';
import 'package:shared_permissions/shared_permissions.dart';
import 'package:shared_theme/shared_theme.dart';
import 'package:shared_ui/shared_ui.dart';

import '../../app/providers.dart';
import '../../core/browser_files.dart';
import '../../routing/admin_routes.dart';
import '../../shell/admin_refresh_provider.dart';
import 'dashboard_detail_overlay.dart';
import 'dashboard_scope.dart';
import 'insights_api.dart';

/// Dashboard (master plan D.1): number cards, what needs attention, bookings
/// over time, booking status, top routes and operators, latest activity.
/// Every value comes from GET /admin/dashboard.
///
/// Tapping a number card or an attention row opens an overlay on top of the
/// dashboard (see dashboard_detail_overlay.dart) instead of leaving the page;
/// the overlay has an "Open full page" button for real navigation.
///
/// The page title and subtitle are NOT repeated here: the shell's top bar
/// (AdminShell > AbraTopBar) already shows them.
class AdminDashboardPage extends ConsumerStatefulWidget {
  const AdminDashboardPage({super.key});

  @override
  ConsumerState<AdminDashboardPage> createState() => _AdminDashboardPageState();
}

enum _DatePreset {
  today('today', 'Today'),
  week('week', 'This Week'),
  month('month', 'This Month'),
  lastmonth('lastmonth', 'Last Month'),
  quarter('quarter', 'This Quarter'),
  lastquarter('lastquarter', 'Last Quarter'),
  fy('fy', 'This Financial Year'),
  lastfy('lastfy', 'Last Financial Year'),
  custom('custom', 'Custom Range');

  const _DatePreset(this.key, this.label);
  final String key;
  final String label;
}

DateTime _indiaToday() {
  final ist = DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30));
  return DateTime(ist.year, ist.month, ist.day);
}

String _ymd(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime _parseYmd(String s) {
  final parts = s.split('-').map(int.parse).toList();
  return DateTime(parts[0], parts[1], parts[2]);
}

const List<String> _monthsShort = <String>[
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

String _niceDate(DateTime d) =>
    '${d.day} ${_monthsShort[d.month - 1]} ${d.year}';

(DateTime, DateTime) _presetRange(_DatePreset preset, DateTime today) {
  final y = today.year;
  final m = today.month;
  final qStart = ((m - 1) ~/ 3) * 3 + 1;
  final fyStart = m >= 4 ? y : y - 1;
  return switch (preset) {
    _DatePreset.today => (today, today),
    _DatePreset.week => (
      today.subtract(Duration(days: (today.weekday - 1) % 7)),
      today,
    ),
    _DatePreset.month => (DateTime(y, m, 1), today),
    _DatePreset.lastmonth => (DateTime(y, m - 1, 1), DateTime(y, m, 0)),
    _DatePreset.quarter => (DateTime(y, qStart, 1), today),
    _DatePreset.lastquarter => (
      DateTime(y, qStart - 3, 1),
      DateTime(y, qStart, 0),
    ),
    _DatePreset.fy => (DateTime(fyStart, 4, 1), today),
    _DatePreset.lastfy => (DateTime(fyStart - 1, 4, 1), DateTime(fyStart, 3, 31)),
    _DatePreset.custom => (DateTime(y, m, 1), today),
  };
}

class _AdminDashboardPageState extends ConsumerState<AdminDashboardPage> {
  late _DatePreset _preset = _DatePreset.month;
  late String _fromDay;
  late String _toDay;
  String? _operatorId;
  String? _routeId;
  String? _busType;
  DashboardFilterOptions _filterOptions = const DashboardFilterOptions();

  late final bool _allowed = ref
      .read(accessProvider)
      .can(PermissionKeys.bookingsRead);
  late Future<DashboardData> _future;

  /// Counts the questions sent: a late answer to an older one changes nothing.
  int _asked = 0;

  @override
  void initState() {
    super.initState();
    final (f, t) = _presetRange(_DatePreset.month, _indiaToday());
    _fromDay = _ymd(f);
    _toDay = _ymd(t);
    _future = _load();
  }

  /// Roles without bookings.read still land here: a plain note, and no server call.
  Future<DashboardData> _load() async {
    if (!_allowed) {
      return Future<DashboardData>.error(_NoAccess());
    }
    final asked = ++_asked;
    final data = await ref.read(insightsApiProvider).dashboard(
      from: _fromDay,
      to: _toDay,
      operatorId: _operatorId,
      routeId: _routeId,
      busType: _busType,
    );
    if (mounted && asked == _asked) {
      setState(() => _filterOptions = data.filterOptions);
    }
    return data;
  }

  void _reload() => setState(() => _future = _load());

  void _selectPreset(_DatePreset preset) {
    setState(() {
      _preset = preset;
      if (preset != _DatePreset.custom) {
        final (f, t) = _presetRange(preset, _indiaToday());
        _fromDay = _ymd(f);
        _toDay = _ymd(t);
      }
      _future = _load();
    });
  }

  void _clearFilters() {
    final (f, t) = _presetRange(_DatePreset.month, _indiaToday());
    setState(() {
      _preset = _DatePreset.month;
      _fromDay = _ymd(f);
      _toDay = _ymd(t);
      _operatorId = null;
      _routeId = null;
      _busType = null;
      _future = _load();
    });
  }

  Future<void> _pickDate({required bool isFrom}) async {
    final today = _indiaToday();
    final current = _parseYmd(isFrom ? _fromDay : _toDay);
    final first = isFrom ? DateTime(today.year - 2, 1, 1) : _parseYmd(_fromDay);
    final initial = current.isBefore(first)
        ? first
        : (current.isAfter(today) ? today : current);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: today,
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (isFrom) {
        _fromDay = _ymd(picked);
        if (_fromDay.compareTo(_toDay) > 0) {
          _toDay = _fromDay;
        }
      } else {
        _toDay = _ymd(picked);
        if (_fromDay.compareTo(_toDay) > 0) {
          _fromDay = _toDay;
        }
      }
      _future = _load();
    });
  }

  /// Pull-to-refresh (mobile) keeps the chosen filters.
  Future<void> _refresh() async {
    setState(() => _future = _load());
    try {
      await _future;
    } on Object {
      // The error is shown by the FutureBuilder below.
    }
  }

  Future<void> _export() async {
    try {
      final bytes = await ref.read(insightsApiProvider).dashboardCsv(
        from: _fromDay,
        to: _toDay,
        operatorId: _operatorId,
        routeId: _routeId,
        busType: _busType,
      );
      downloadBytesFile(
        'dashboard-$_fromDay-to-$_toDay.csv',
        bytes,
        mimeType: 'text/csv',
      );
    } on Object catch (error) {
      if (mounted) {
        AbraToast.error(context, problemText(error));
      }
    }
  }

  DashboardScope get _filterState {
    String? opName;
    if (_operatorId != null) {
      for (final o in _filterOptions.operators) {
        if (o.id == _operatorId) {
          opName = o.name;
          break;
        }
      }
    }
    String? rtName;
    if (_routeId != null) {
      for (final r in _filterOptions.routes) {
        if (r.id == _routeId) {
          rtName = r.name;
          break;
        }
      }
    }
    String? btName;
    if (_busType != null) {
      for (final b in _filterOptions.busTypes) {
        if (b.key == _busType) {
          btName = b.name;
          break;
        }
      }
    }
    return DashboardScope(
      card: '',
      from: _fromDay,
      to: _toDay,
      operatorId: _operatorId ?? '',
      operatorName: opName ?? '',
      routeId: _routeId ?? '',
      routeName: rtName ?? '',
      busType: _busType ?? '',
      busTypeName: btName ?? '',
    );
  }

  @override
  Widget build(BuildContext context) => AdminPageRefreshHook(
    onRefresh: _refresh,
    child: _refreshable(context),
  );

  Widget _refreshable(BuildContext context) {
    final tone = _Tone.of(context);
    final narrow = MediaQuery.sizeOf(context).width < 600;
    final fs = _filterState;
    final fromD = _parseYmd(_fromDay);
    final toD = _parseYmd(_toDay);
    final days = toD.difference(fromD).inDays + 1;
    final extras = <String>[
      if (fs.operatorName.isNotEmpty) fs.operatorName,
      if (fs.routeName.isNotEmpty) fs.routeName,
      if (fs.busTypeName.isNotEmpty) fs.busTypeName,
    ];

    return Scaffold(
      backgroundColor: tone.background,
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.all(narrow ? AbraSpacing.md : AbraSpacing.xl),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1600),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  _FilterBar(
                    tone: tone,
                    preset: _preset,
                    fromDay: _fromDay,
                    toDay: _toDay,
                    operatorId: _operatorId,
                    routeId: _routeId,
                    busType: _busType,
                    options: _filterOptions,
                    onPresetChanged: _selectPreset,
                    onPickFrom: () => _pickDate(isFrom: true),
                    onPickTo: () => _pickDate(isFrom: false),
                    onOperatorChanged: (v) {
                      _operatorId = v;
                      _reload();
                    },
                    onRouteChanged: (v) {
                      _routeId = v;
                      _reload();
                    },
                    onBusTypeChanged: (v) {
                      _busType = v;
                      _reload();
                    },
                    onClear: _clearFilters,
                    onExport: _export,
                  ),
                  const SizedBox(height: 10),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: Text.rich(
                      TextSpan(
                        style: TextStyle(fontSize: 13, color: tone.muted),
                        children: <InlineSpan>[
                          const TextSpan(text: 'Showing '),
                          TextSpan(
                            text: '${_niceDate(fromD)} – ${_niceDate(toD)}',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: tone.title,
                            ),
                          ),
                          TextSpan(
                            text:
                                ' ($days ${days == 1 ? 'day' : 'days'}) · ${extras.isEmpty ? 'all operators' : extras.join(' · ')} · compared with the $days ${days == 1 ? 'day' : 'days'} before',
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: AbraSpacing.lg),
                  FutureBuilder<DashboardData>(
                    future: _future,
                    builder: (context, snapshot) {
                      if (snapshot.error is _NoAccess) {
                        return _Panel(
                          child: _Message(
                            icon: Icons.lock_outline,
                            text: '${snapshot.error}',
                          ),
                        );
                      }
                      if (snapshot.hasError) {
                        return _Panel(
                          child: Column(
                            children: <Widget>[
                              _Message(
                                icon: Icons.cloud_off_outlined,
                                text: problemText(snapshot.error!),
                              ),
                              const SizedBox(height: 12),
                              FilledButton(
                                onPressed: _reload,
                                child: const Text('Try again'),
                              ),
                            ],
                          ),
                        );
                      }
                      if (snapshot.connectionState != ConnectionState.done ||
                          !snapshot.hasData) {
                        return const _Skeleton();
                      }
                      return _Body(data: snapshot.data!, filters: fs);
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NoAccess implements Exception {
  @override
  String toString() =>
      'Your role does not include the dashboard numbers. Use the menu to open your pages.';
}

// ---------------------------------------------------------------------------
// Filter bar (matches approved design)
// ---------------------------------------------------------------------------

class _FilterBar extends StatelessWidget {
  const _FilterBar({
    required this.tone,
    required this.preset,
    required this.fromDay,
    required this.toDay,
    required this.operatorId,
    required this.routeId,
    required this.busType,
    required this.options,
    required this.onPresetChanged,
    required this.onPickFrom,
    required this.onPickTo,
    required this.onOperatorChanged,
    required this.onRouteChanged,
    required this.onBusTypeChanged,
    required this.onClear,
    required this.onExport,
  });

  final _Tone tone;
  final _DatePreset preset;
  final String fromDay;
  final String toDay;
  final String? operatorId;
  final String? routeId;
  final String? busType;
  final DashboardFilterOptions options;
  final ValueChanged<_DatePreset> onPresetChanged;
  final VoidCallback onPickFrom;
  final VoidCallback onPickTo;
  final ValueChanged<String?> onOperatorChanged;
  final ValueChanged<String?> onRouteChanged;
  final ValueChanged<String?> onBusTypeChanged;
  final VoidCallback onClear;
  final VoidCallback onExport;

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < 620;
    return Container(
      decoration: BoxDecoration(
        color: tone.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tone.border),
      ),
      padding: const EdgeInsets.all(12),
      child: Wrap(
        spacing: 10,
        runSpacing: 10,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          _DateRangeDropdown(
            tone: tone,
            selected: preset,
            onChanged: onPresetChanged,
          ),
          if (preset == _DatePreset.custom) ...<Widget>[
            _LabeledField(
              tone: tone,
              label: 'From',
              child: InkWell(
                key: const Key('filter-from'),
                borderRadius: BorderRadius.circular(10),
                onTap: onPickFrom,
                child: Container(
                  height: 40,
                  constraints: BoxConstraints(minWidth: narrow ? 120 : 140),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  alignment: Alignment.centerLeft,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        _niceDate(_parseYmd(fromDay)),
                        style: TextStyle(fontSize: 13.5, color: tone.title),
                      ),
                      const SizedBox(width: 6),
                      Icon(Icons.calendar_today, size: 14, color: tone.muted),
                    ],
                  ),
                ),
              ),
            ),
            Text('–', style: TextStyle(color: tone.muted)),
            _LabeledField(
              tone: tone,
              label: 'To',
              child: InkWell(
                key: const Key('filter-to'),
                borderRadius: BorderRadius.circular(10),
                onTap: onPickTo,
                child: Container(
                  height: 40,
                  constraints: BoxConstraints(minWidth: narrow ? 120 : 140),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  alignment: Alignment.centerLeft,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        _niceDate(_parseYmd(toDay)),
                        style: TextStyle(fontSize: 13.5, color: tone.title),
                      ),
                      const SizedBox(width: 6),
                      Icon(Icons.calendar_today, size: 14, color: tone.muted),
                    ],
                  ),
                ),
              ),
            ),
          ],
          _SelectField(
            key: const Key('filter-operator'),
            tone: tone,
            label: 'Operator',
            allLabel: 'All operators',
            value: operatorId,
            items: <({String value, String label})>[
              for (final o in options.operators) (value: o.id, label: o.name),
            ],
            onChanged: onOperatorChanged,
          ),
          _SelectField(
            key: const Key('filter-route'),
            tone: tone,
            label: 'Route',
            allLabel: 'All routes',
            value: routeId,
            items: <({String value, String label})>[
              for (final r in options.routes) (value: r.id, label: r.name),
            ],
            onChanged: onRouteChanged,
          ),
          _SelectField(
            key: const Key('filter-bus-type'),
            tone: tone,
            label: 'Bus type',
            allLabel: 'All bus types',
            value: busType,
            items: <({String value, String label})>[
              for (final b in options.busTypes) (value: b.key, label: b.name),
            ],
            onChanged: onBusTypeChanged,
          ),
          TextButton(
            key: const Key('filter-clear'),
            onPressed: onClear,
            style: TextButton.styleFrom(
              foregroundColor: AbraColors.blue,
              minimumSize: const Size(0, 40),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              textStyle: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
            child: const Text('✕ Clear'),
          ),
          OutlinedButton.icon(
            key: const Key('dashboard-export'),
            onPressed: onExport,
            style: OutlinedButton.styleFrom(
              foregroundColor: AbraColors.blue,
              side: const BorderSide(color: AbraColors.blue),
              minimumSize: const Size(0, 40),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              textStyle: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
            icon: const Icon(Icons.download, size: 17),
            label: const Text('Export'),
          ),
        ],
      ),
    );
  }
}

class _LabeledField extends StatelessWidget {
  const _LabeledField({
    required this.tone,
    required this.label,
    required this.child,
    this.focused = false,
  });

  final _Tone tone;
  final String label;
  final Widget child;
  final bool focused;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        Container(
          decoration: BoxDecoration(
            color: tone.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: focused ? AbraColors.blue : tone.border,
            ),
          ),
          child: child,
        ),
        Positioned(
          top: -7,
          left: 10,
          child: Container(
            color: tone.surface,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              label,
              style: TextStyle(fontSize: 11, color: tone.muted),
            ),
          ),
        ),
      ],
    );
  }
}

class _SelectField extends StatelessWidget {
  const _SelectField({
    required this.tone,
    required this.label,
    required this.allLabel,
    required this.value,
    required this.items,
    required this.onChanged,
    super.key,
  });

  final _Tone tone;
  final String label;
  final String allLabel;
  final String? value;
  final List<({String value, String label})> items;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final validValue =
        value != null && items.any((item) => item.value == value)
            ? value
            : null;
    return _LabeledField(
      tone: tone,
      label: label,
      child: DropdownButtonHideUnderline(
        child: ButtonTheme(
          alignedDropdown: true,
          child: DropdownButton<String?>(
            value: validValue,
            isDense: true,
            borderRadius: BorderRadius.circular(12),
            dropdownColor: tone.surface,
            icon: Icon(Icons.arrow_drop_down, color: tone.muted),
            style: TextStyle(fontSize: 14, color: tone.title),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            items: <DropdownMenuItem<String?>>[
              DropdownMenuItem<String?>(
                value: null,
                child: Text(allLabel),
              ),
              for (final item in items)
                DropdownMenuItem<String?>(
                  value: item.value,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 220),
                    child: Text(
                      item.label,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
            ],
            onChanged: onChanged,
          ),
        ),
      ),
    );
  }
}

class _DateRangeDropdown extends StatefulWidget {
  const _DateRangeDropdown({
    required this.tone,
    required this.selected,
    required this.onChanged,
  });

  final _Tone tone;
  final _DatePreset selected;
  final ValueChanged<_DatePreset> onChanged;

  @override
  State<_DateRangeDropdown> createState() => _DateRangeDropdownState();
}

class _DateRangeDropdownState extends State<_DateRangeDropdown> {
  final LayerLink _link = LayerLink();
  OverlayEntry? _entry;

  bool get _open => _entry != null;

  @override
  void dispose() {
    _entry?.remove();
    _entry = null;
    super.dispose();
  }

  void _toggle() {
    if (_open) {
      _close();
    } else {
      _show();
    }
  }

  void _close() {
    _entry?.remove();
    _entry = null;
    if (mounted) setState(() {});
  }

  void _show() {
    final overlay = Overlay.of(context);
    final tone = widget.tone;
    _entry = OverlayEntry(
      builder: (ctx) => CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          const SingleActivator(LogicalKeyboardKey.escape): _close,
        },
        child: Focus(
          autofocus: true,
          child: Stack(
            children: <Widget>[
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: _close,
                ),
              ),
              CompositedTransformFollower(
                link: _link,
                showWhenUnlinked: false,
                offset: const Offset(0, 46),
                child: Material(
                  color: Colors.transparent,
                  child: Container(
                    width: 245,
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    decoration: BoxDecoration(
                      color: tone.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: tone.border),
                      boxShadow: <BoxShadow>[
                        BoxShadow(
                          color: Colors.black.withAlpha(40),
                          blurRadius: 24,
                          offset: const Offset(0, 10),
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        for (final p in _DatePreset.values)
                          _RadioMenuItem(
                            key: Key('preset-${p.key}'),
                            label: p.label,
                            selected: p == widget.selected,
                            tone: tone,
                            onTap: () {
                              _close();
                              widget.onChanged(p);
                            },
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    overlay.insert(_entry!);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final tone = widget.tone;
    return CompositedTransformTarget(
      link: _link,
      child: _LabeledField(
        tone: tone,
        label: 'Date range',
        focused: _open,
        child: InkWell(
          key: const Key('date-range-dropdown'),
          borderRadius: BorderRadius.circular(10),
          onTap: _toggle,
          child: Container(
            constraints: const BoxConstraints(minWidth: 210, minHeight: 40),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Text('📅', style: TextStyle(fontSize: 14)),
                const SizedBox(width: 8),
                Text(
                  widget.selected.label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: tone.title,
                  ),
                ),
                const SizedBox(width: 14),
                Text('▾', style: TextStyle(fontSize: 13, color: tone.muted)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RadioMenuItem extends StatelessWidget {
  const _RadioMenuItem({
    required this.label,
    required this.selected,
    required this.tone,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool selected;
  final _Tone tone;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bg = selected
        ? (tone.isDark ? _tint(AbraColors.blue, 0.22) : const Color(0xFFE8EEF8))
        : Colors.transparent;
    return InkWell(
      onTap: onTap,
      child: Container(
        color: bg,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: <Widget>[
            Container(
              width: 16,
              height: 16,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? AbraColors.blue : tone.muted,
                  width: 2,
                ),
              ),
              padding: const EdgeInsets.all(2),
              child: selected
                  ? const DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: AbraColors.blue,
                      ),
                    )
                  : null,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
                  color: selected ? tone.title : tone.body,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Look and feel
// ---------------------------------------------------------------------------

/// Colours that follow the light/dark theme chosen in the top bar.
class _Tone {
  const _Tone(this.isDark);

  factory _Tone.of(BuildContext context) =>
      _Tone(Theme.of(context).brightness == Brightness.dark);

  final bool isDark;

  Color get background =>
      isDark ? const Color(0xFF0B1620) : const Color(0xFFF3F5F7);
  Color get surface => isDark ? const Color(0xFF13222F) : Colors.white;
  Color get surfaceAlt =>
      isDark ? const Color(0xFF0F1C27) : const Color(0xFFF8FAFC);
  Color get border =>
      isDark ? const Color(0xFF2A3E50) : const Color(0xFFE2E8F0);
  Color get title => isDark ? Colors.white : AbraColors.navy;
  Color get body => isDark ? const Color(0xFFD3E2EE) : AbraColors.textPrimary;
  Color get muted => isDark ? const Color(0xFF9FB6C9) : AbraColors.textSecondary;
}

const Color _green = Color(0xFF16A34A);
const Color _red = Color(0xFFDC2626);
const Color _amber = Color(0xFFF59E0B);

Color _tint(Color color, double opacity) =>
    color.withAlpha((opacity * 255).round());

/// Icon and accent colour of a number card, chosen from its key and label.
({IconData icon, Color color}) _look(NumberCard card) {
  final text = '${card.key} ${card.label}'.toLowerCase();
  bool has(String s) => text.contains(s);
  if (has('refund')) {
    return (icon: Icons.currency_exchange_outlined, color: _amber);
  }
  if (has('commission')) {
    return (icon: Icons.percent_outlined, color: const Color(0xFF0D9488));
  }
  if (has('cancel')) {
    return (icon: Icons.cancel_outlined, color: _red);
  }
  if (has('revenue') || has('sales') || has('gross') || has('payment')) {
    return (icon: Icons.payments_outlined, color: _green);
  }
  if (has('booking')) {
    return (icon: Icons.confirmation_number_outlined, color: AbraColors.blue);
  }
  if (has('operator')) {
    return (
      icon: Icons.business_center_outlined,
      color: const Color(0xFF7C3AED),
    );
  }
  if (has('trip')) {
    return (icon: Icons.event_note_outlined, color: const Color(0xFF0D9488));
  }
  if (has('bus')) {
    return (
      icon: Icons.directions_bus_outlined,
      color: const Color(0xFF0EA5E9),
    );
  }
  if (has('customer') || has('user') || has('traveller')) {
    return (icon: Icons.people_outline, color: const Color(0xFFEC4899));
  }
  if (has('occupancy') || has('seat')) {
    return (icon: Icons.layers_outlined, color: const Color(0xFF6366F1));
  }
  return switch (card.unit) {
    'paise' => (icon: Icons.payments_outlined, color: _green),
    'percent' => (icon: Icons.percent_outlined, color: const Color(0xFF6366F1)),
    _ => (icon: Icons.analytics_outlined, color: AbraColors.blue),
  };
}

Color _statusColor(String status) {
  final s = status.toLowerCase();
  if (s.contains('confirm') ||
      s.contains('complete') ||
      s.contains('paid') ||
      s.contains('success')) {
    return _green;
  }
  if (s.contains('cancel') || s.contains('fail') || s.contains('reject')) {
    return _red;
  }
  if (s.contains('pend') ||
      s.contains('hold') ||
      s.contains('wait') ||
      s.contains('process') ||
      s.contains('refund')) {
    return _amber;
  }
  return AbraColors.blue;
}

String _when(String iso) {
  final at = DateTime.tryParse(iso)?.toLocal();
  if (at == null) {
    return '';
  }
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(at.day)}/${two(at.month)} ${two(at.hour)}:${two(at.minute)}';
}

String _dayLabel(String day) {
  if (day.length == 7 && day[4] == '-') {
    final y = int.tryParse(day.substring(0, 4));
    final m = int.tryParse(day.substring(5, 7));
    if (y != null && m != null && m >= 1 && m <= 12) {
      return '${_monthsShort[m - 1]} ${y.toString().substring(2)}';
    }
  }
  final date = DateTime.tryParse(day);
  if (date == null) {
    return day.length > 6 ? day.substring(day.length - 5) : day;
  }
  return '${date.day} ${_monthsShort[date.month - 1]}';
}

String _tipLabel(String day) {
  if (day.length == 7 && day[4] == '-') {
    final y = int.tryParse(day.substring(0, 4));
    final m = int.tryParse(day.substring(5, 7));
    if (y != null && m != null && m >= 1 && m <= 12) {
      return '${_monthsShort[m - 1]} $y';
    }
  }
  final date = DateTime.tryParse(day);
  if (date != null) {
    return _niceDate(date);
  }
  return day;
}

// ---------------------------------------------------------------------------
// Body
// ---------------------------------------------------------------------------

class _Body extends StatelessWidget {
  const _Body({required this.data, required this.filters});

  final DashboardData data;
  final DashboardScope filters;

  @override
  Widget build(BuildContext context) {
    final monthly = data.granularity == 'month';
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth;
        final wide = width >= 860;
        final columns = width < 520 ? 1 : (width < 860 ? 2 : (width < 1180 ? 3 : 4));
        const gap = 14.0;
        final cardWidth = (width - (columns - 1) * gap) / columns;

        Widget pair(Widget a, Widget b) => wide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(child: a),
                  const SizedBox(width: 16),
                  Expanded(child: b),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[a, const SizedBox(height: 16), b],
              );

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Wrap(
              spacing: gap,
              runSpacing: gap,
              children: <Widget>[
                for (final card in data.cards)
                  SizedBox(
                    width: cardWidth,
                    child: _CardTile(card: card, filters: filters),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            _AttentionPanel(items: data.attention, filters: filters),
            const SizedBox(height: 16),
            pair(
              _Panel(
                title: monthly ? 'Bookings per month' : 'Bookings per day',
                child: _BarChart(
                  points: data.byDay,
                  value: (p) => p.bookings,
                  topLabel: (p) => '${p.bookings}',
                  tooltip: (p) =>
                      '${_tipLabel(p.day)}\n${p.bookings} bookings · ${rupeesText(p.netPaise)}',
                  color: AbraColors.blue,
                ),
              ),
              _Panel(
                title: monthly
                    ? 'Sales per month (after refunds & commission)'
                    : 'Sales per day (after refunds & commission)',
                child: _BarChart(
                  points: data.byDay,
                  value: (p) => p.netPaise,
                  inner: (p) => p.commissionPaise,
                  topLabel: (p) => rupeesText(p.netPaise),
                  tooltip: (p) =>
                      '${_tipLabel(p.day)}\n${p.bookings} bookings · ${rupeesText(p.netPaise)} after refunds (paid ${rupeesText(p.grossPaise)}, refunded ${rupeesText(p.refundedPaise)}) · ${rupeesText(p.commissionPaise)} commission',
                  color: _green,
                  innerColor: const Color(0xFF0D9488),
                  legend: const <(String, Color)>[
                    ('Sales after refunds', _green),
                    ('Commission', Color(0xFF0D9488)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            _Panel(
              title: 'Booking status',
              child: data.status.isEmpty
                  ? const _EmptyNote('No bookings in this period.')
                  : Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: <Widget>[
                        for (final s in data.status)
                          _StatusPill(
                            // The server's words ("Part cancelled"); an older server sent only the code
                            label: '${s['label'] ?? s['status']}',
                            count: '${s['count']}',
                          ),
                      ],
                    ),
            ),
            const SizedBox(height: 16),
            pair(
              _Panel(
                title: 'Top routes by bookings',
                child: _RankedList(
                  rows: data.topRoutes,
                  nameKey: 'route',
                  onTap: (_) => context.go(
                    filters.forCard('routes').link('${AdminRoutes.reports}?type=routes'),
                  ),
                ),
              ),
              _Panel(
                title: 'Top operators by sales',
                child: _RankedList(
                  rows: data.topOperators,
                  nameKey: 'operator',
                  onTap: (_) => context.go(
                    filters.forCard('operators').link('${AdminRoutes.reports}?type=operators'),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            _Panel(
              title: 'Latest activity',
              trailing: TextButton(
                onPressed: () => context.go(AdminRoutes.audit),
                child: const Text('View full audit log'),
              ),
              child: _ActivityList(rows: data.activity),
            ),
          ],
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Number cards
// ---------------------------------------------------------------------------

class _CardTile extends StatefulWidget {
  const _CardTile({required this.card, required this.filters});

  final NumberCard card;
  final DashboardScope filters;

  @override
  State<_CardTile> createState() => _CardTileState();
}

class _CardTileState extends State<_CardTile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final tone = _Tone.of(context);
    final card = widget.card;
    final look = _look(card);
    final change = card.changePercent;
    final up = (change ?? 0) >= 0;
    final changeColor = up ? _green : _red;
    final changeText = change == null
        ? null
        : '${up ? '▲' : '▼'} ${change.abs()}${card.unit == 'percent' ? ' pts' : '%'}';
    final note = <String>[
      if (change != null) 'vs previous',
      if (card.note.isNotEmpty) card.note,
    ].join(' · ');
    final targetUrl =
        widget.filters.forCard(card.key).link(card.goTo);

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        decoration: BoxDecoration(
          color: tone.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: _hover ? look.color : tone.border),
          boxShadow: _hover
              ? <BoxShadow>[
                  BoxShadow(
                    color: _tint(look.color, 0.18),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ]
              : const <BoxShadow>[],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: Key('card-${card.key}'),
            borderRadius: BorderRadius.circular(16),
            onTap: () => showDashboardDetail(
              context,
              title: card.label,
              goTo: targetUrl,
              icon: look.icon,
              accent: look.color,
              headline: card.valueText,
              caption: <String>[
                if (changeText != null) '$changeText vs previous',
                if (card.note.isNotEmpty) card.note,
              ].join(' · '),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: _tint(look.color, 0.14),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(look.icon, size: 22, color: look.color),
                      ),
                      const Spacer(),
                      if (changeText != null)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: _tint(changeColor, 0.12),
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Icon(
                                up
                                    ? Icons.trending_up_rounded
                                    : Icons.trending_down_rounded,
                                size: 14,
                                color: changeColor,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                changeText,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: changeColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    card.label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: tone.muted,
                    ),
                  ),
                  const SizedBox(height: 4),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      card.valueText,
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                        color: tone.title,
                        height: 1.1,
                      ),
                    ),
                  ),
                  if (note.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 6),
                    Text(
                      note,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: tone.muted),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    children: <Widget>[
                      Text(
                        'View details',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: look.color,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.arrow_forward_rounded,
                        size: 14,
                        color: look.color,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Needs your attention
// ---------------------------------------------------------------------------

void _openAttention(BuildContext context, AttentionItem item, DashboardScope filters) {
  final waiting = item.count > 0;
  showDashboardDetail(
    context,
    title: item.title,
    goTo: filters.forCard(item.key).link(item.goTo),
    icon: waiting ? Icons.warning_amber_rounded : Icons.check_circle_outline,
    accent: waiting ? _red : _green,
    headline: '${item.count}',
    caption: waiting ? 'Needs your attention' : 'Nothing waiting',
  );
}

class _AttentionPanel extends StatelessWidget {
  const _AttentionPanel({required this.items, required this.filters});

  final List<AttentionItem> items;
  final DashboardScope filters;

  @override
  Widget build(BuildContext context) {
    final tone = _Tone.of(context);
    final waiting = items.where((i) => i.count > 0).toList();
    final clear = items.where((i) => i.count == 0).toList();

    return _Panel(
      title: 'Needs your attention',
      trailing: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: _tint(waiting.isEmpty ? _green : _red, 0.12),
          borderRadius: BorderRadius.circular(99),
        ),
        child: Text(
          waiting.isEmpty ? 'All clear' : '${waiting.length} waiting',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            color: waiting.isEmpty ? _green : _red,
          ),
        ),
      ),
      child: items.isEmpty
          ? const _EmptyNote('Nothing to show.')
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                if (waiting.isNotEmpty)
                  LayoutBuilder(
                    builder: (context, box) {
                      final columns = box.maxWidth >= 700 ? 2 : 1;
                      const gap = 10.0;
                      final w = (box.maxWidth - (columns - 1) * gap) / columns;
                      return Wrap(
                        spacing: gap,
                        runSpacing: gap,
                        children: <Widget>[
                          for (final item in waiting)
                            SizedBox(
                              width: w,
                              child: _AttentionTile(item: item, filters: filters),
                            ),
                        ],
                      );
                    },
                  ),
                if (waiting.isNotEmpty && clear.isNotEmpty)
                  const SizedBox(height: 14),
                if (clear.isNotEmpty) ...<Widget>[
                  Text(
                    waiting.isEmpty
                        ? 'Nothing is waiting right now.'
                        : 'Nothing waiting',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: tone.muted,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      for (final item in clear) _ClearChip(item: item, filters: filters),
                    ],
                  ),
                ],
              ],
            ),
    );
  }
}

class _AttentionTile extends StatelessWidget {
  const _AttentionTile({required this.item, required this.filters});

  final AttentionItem item;
  final DashboardScope filters;

  @override
  Widget build(BuildContext context) {
    final tone = _Tone.of(context);
    return Material(
      color: _tint(_red, tone.isDark ? 0.14 : 0.07),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        key: Key('attention-${item.key}'),
        borderRadius: BorderRadius.circular(12),
        onTap: () => _openAttention(context, item, filters),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: <Widget>[
              Container(
                constraints: const BoxConstraints(minWidth: 32),
                height: 32,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: _red,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  '${item.count}',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  item.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: tone.title,
                  ),
                ),
              ),
              Icon(Icons.chevron_right, color: tone.muted),
            ],
          ),
        ),
      ),
    );
  }
}

class _ClearChip extends StatelessWidget {
  const _ClearChip({required this.item, required this.filters});

  final AttentionItem item;
  final DashboardScope filters;

  @override
  Widget build(BuildContext context) {
    final tone = _Tone.of(context);
    return Material(
      color: tone.surfaceAlt,
      shape: StadiumBorder(side: BorderSide(color: tone.border)),
      child: InkWell(
        key: Key('attention-${item.key}'),
        customBorder: const StadiumBorder(),
        onTap: () => _openAttention(context, item, filters),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(Icons.check_circle, size: 15, color: _green),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  item.title,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: tone.body),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Charts
// ---------------------------------------------------------------------------

/// One bar per day. [inner] draws a second, darker part at the foot of each
/// bar (commission inside revenue). Every bar has its exact value as tooltip.
class _BarChart extends StatelessWidget {
  const _BarChart({
    required this.points,
    required this.value,
    required this.topLabel,
    required this.tooltip,
    required this.color,
    this.inner,
    this.innerColor,
    this.legend,
  });

  final List<DayPoint> points;
  final num Function(DayPoint) value;
  final num Function(DayPoint)? inner;
  final String Function(DayPoint) topLabel;
  final String Function(DayPoint) tooltip;
  final Color color;
  final Color? innerColor;
  final List<(String, Color)>? legend;

  static const double _height = 170;

  @override
  Widget build(BuildContext context) {
    if (points.isEmpty || points.every((p) => value(p) == 0)) {
      return const _EmptyNote('No bookings in this period.');
    }
    final tone = _Tone.of(context);
    final top = points.map(value).reduce((a, b) => a > b ? a : b);
    final showValues = points.length <= 8;
    final labelEvery = points.length <= 7 ? 1 : (points.length / 7).ceil();
    final barMax = _height - (showValues ? 22 : 4);
    final duration = MediaQuery.of(context).disableAnimations
        ? Duration.zero
        : const Duration(milliseconds: 450);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (legend != null) ...<Widget>[
          Wrap(
            spacing: 16,
            children: <Widget>[
              for (final entry in legend!)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: entry.$2,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      entry.$1,
                      style: TextStyle(fontSize: 12, color: tone.muted),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 10),
        ],
        SizedBox(
          height: _height,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              for (final p in points)
                Expanded(
                  child: Tooltip(
                    message: tooltip(p),
                    child: TweenAnimationBuilder<double>(
                      tween: Tween<double>(
                        begin: 0,
                        end: top == 0 ? 0 : (value(p) / top).toDouble(),
                      ),
                      duration: duration,
                      curve: Curves.easeOutCubic,
                      builder: (context, t, _) {
                        final barHeight = value(p) == 0 ? 3.0 : 3 + (barMax - 3) * t;
                        final innerFraction = inner == null || value(p) == 0
                            ? 0.0
                            : (inner!(p) / value(p)).clamp(0.0, 1.0).toDouble();
                        return Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: <Widget>[
                            if (showValues)
                              SizedBox(
                                height: 18,
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    topLabel(p),
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: tone.muted,
                                    ),
                                  ),
                                ),
                              ),
                            Container(
                              height: barHeight,
                              margin: EdgeInsets.symmetric(
                                horizontal: points.length > 20 ? 1 : 4,
                              ),
                              clipBehavior: Clip.antiAlias,
                              decoration: BoxDecoration(
                                gradient: value(p) == 0
                                    ? null
                                    : LinearGradient(
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                        colors: <Color>[
                                          color,
                                          _tint(color, 0.55),
                                        ],
                                      ),
                                color: value(p) == 0 ? tone.border : null,
                                borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(6),
                                ),
                              ),
                              alignment: Alignment.bottomCenter,
                              child: innerFraction > 0
                                  ? FractionallySizedBox(
                                      heightFactor: innerFraction,
                                      widthFactor: 1,
                                      child: ColoredBox(
                                        color: innerColor ?? color,
                                      ),
                                    )
                                  : null,
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 16,
          child: Row(
            children: <Widget>[
              for (final (i, p) in points.indexed)
                Expanded(
                  child: i % labelEvery == 0
                      ? OverflowBox(
                          minWidth: 0,
                          maxWidth: 56,
                          child: Text(
                            _dayLabel(p.day),
                            maxLines: 1,
                            softWrap: false,
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 10, color: tone.muted),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label, required this.count});

  final String label;
  final String count;

  @override
  Widget build(BuildContext context) {
    final tone = _Tone.of(context);
    final color = _statusColor(label);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: _tint(color, tone.isDark ? 0.18 : 0.10),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Text(label, style: TextStyle(fontSize: 13, color: tone.body)),
          const SizedBox(width: 8),
          Text(
            count,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: tone.title,
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Lists
// ---------------------------------------------------------------------------

class _RankedList extends StatelessWidget {
  const _RankedList({
    required this.rows,
    required this.nameKey,
    required this.onTap,
  });

  final List<JsonMap> rows;
  final String nameKey;
  final void Function(JsonMap) onTap;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) {
      return const _EmptyNote('Nothing yet.');
    }
    final tone = _Tone.of(context);
    return Column(
      children: <Widget>[
        for (final (i, row) in rows.indexed) ...<Widget>[
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => onTap(row),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
              child: Row(
                children: <Widget>[
                  Container(
                    width: 28,
                    height: 28,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: _tint(i == 0 ? _amber : AbraColors.blue, 0.15),
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      '${i + 1}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: i == 0 ? _amber : AbraColors.blue,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          '${row[nameKey]}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: tone.title,
                          ),
                        ),
                        Text(
                          '${row['bookings']} bookings',
                          style: TextStyle(fontSize: 12, color: tone.muted),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    rupeesText(row['netPaise'] as num? ?? row['grossPaise'] as num? ?? 0),
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: tone.title,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (i < rows.length - 1) Divider(height: 1, color: tone.border),
        ],
      ],
    );
  }
}

class _ActivityList extends StatelessWidget {
  const _ActivityList({required this.rows});

  final List<JsonMap> rows;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) {
      return const _EmptyNote('Nothing yet.');
    }
    final tone = _Tone.of(context);
    return Column(
      children: <Widget>[
        for (final (i, row) in rows.indexed) ...<Widget>[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: _tint(AbraColors.blue, 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.history,
                    size: 16,
                    color: AbraColors.blue,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '${row['label']}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: tone.title,
                        ),
                      ),
                      Text(
                        '${row['actor']}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: tone.muted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  _when('${row['at']}'),
                  style: TextStyle(fontSize: 12, color: tone.muted),
                ),
              ],
            ),
          ),
          if (i < rows.length - 1) Divider(height: 1, color: tone.border),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Shared pieces
// ---------------------------------------------------------------------------

class _EmptyNote extends StatelessWidget {
  const _EmptyNote(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final tone = _Tone.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: <Widget>[
          Icon(Icons.inbox_outlined, size: 18, color: tone.muted),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text, style: TextStyle(color: tone.muted)),
          ),
        ],
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final tone = _Tone.of(context);
    return Column(
      children: <Widget>[
        Icon(icon, size: 32, color: tone.muted),
        const SizedBox(height: 10),
        Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(color: tone.body),
        ),
      ],
    );
  }
}

/// Grey placeholders shown while the numbers load.
class _Skeleton extends StatelessWidget {
  const _Skeleton();

  @override
  Widget build(BuildContext context) {
    final tone = _Tone.of(context);
    Widget block(double height) => Container(
      height: height,
      decoration: BoxDecoration(
        color: tone.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tone.border),
      ),
    );
    return LayoutBuilder(
      builder: (context, box) {
        final columns = box.maxWidth < 520 ? 1 : (box.maxWidth < 860 ? 2 : 4);
        final w = (box.maxWidth - (columns - 1) * 14) / columns;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Wrap(
              spacing: 14,
              runSpacing: 14,
              children: <Widget>[
                for (var i = 0; i < 4; i++) SizedBox(width: w, child: block(150)),
              ],
            ),
            const SizedBox(height: 16),
            block(180),
            const SizedBox(height: 16),
            block(220),
          ],
        );
      },
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child, this.title, this.trailing});

  final Widget child;
  final String? title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final tone = _Tone.of(context);
    return Container(
      decoration: BoxDecoration(
        color: tone.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tone.border),
      ),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (title != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      title!,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: tone.title,
                      ),
                    ),
                  ),
                  ?trailing,
                ],
              ),
            ),
          child,
        ],
      ),
    );
  }
}