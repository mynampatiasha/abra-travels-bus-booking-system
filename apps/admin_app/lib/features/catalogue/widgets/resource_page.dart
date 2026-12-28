import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_localization/shared_localization.dart';
import 'package:shared_models/shared_models.dart';
import 'package:shared_theme/shared_theme.dart';
import 'package:shared_ui/shared_ui.dart';

import '../../../core/async_value_view.dart';
import '../../../core/browser_files.dart';
import '../../../core/failure_text.dart';
import '../../../l10n/admin_strings.dart';
import '../../../routing/admin_routes.dart';
import '../../../shell/admin_refresh_provider.dart';
import '../catalogue_repository.dart';
import 'import_dialog.dart';
import 'server_import_dialog.dart';

/// A column of a management table.
class ColumnSpec {
  const ColumnSpec(
    this.labelKey,
    this.cell, {
    this.isNumeric = false,
    this.text,
    this.exportOnly = false,
  });

  /// Not shown in the table, only written to the export (with [text]).
  final bool exportOnly;

  /// What the column holds as plain text, for the export. A column without it is left out of
  /// the export.
  final String Function(JsonMap record)? text;

  final String labelKey;
  final Widget Function(BuildContext context, JsonMap record) cell;
  final bool isNumeric;
}

/// A filter above a management table. [param] is the query parameter the
/// backend defines; filtering is always done by the backend.
sealed class FilterSpec {
  const FilterSpec(this.param, this.labelKey);

  final String param;
  final String labelKey;
}

/// Free text, sent after a pause in typing.
class SearchFilter extends FilterSpec {
  const SearchFilter(super.param, super.labelKey);
}

/// A date range: [param] is the query parameter for the first day, [toParam] for the last.
class DateRangeFilter extends FilterSpec {
  const DateRangeFilter(super.param, super.labelKey, {required this.toParam});

  final String toParam;
}

/// A summary card above the table: how many records match [filters]. Tapping it shows them.
class StatSpec {
  const StatSpec(this.labelKey, this.filters, this.icon, this.color);

  final String labelKey;
  final Map<String, String> filters;
  final IconData icon;
  final Color color;
}

/// One of fixed values; [options] maps each value to its label key.
class ChoiceFilter extends FilterSpec {
  const ChoiceFilter(super.param, super.labelKey, this.options);

  final Map<String, String> options;
}

/// A record from another catalogue list.
class RefFilter extends FilterSpec {
  const RefFilter(super.param, super.labelKey, this.optionsPath, this.labelOf);

  final String optionsPath;
  final String Function(JsonMap record) labelOf;
}

/// Something that can be done to one row. [run] returns true when the list
/// should be loaded again.
class RowAction {
  const RowAction(this.labelKey, this.icon, this.run);

  final String labelKey;
  final IconData icon;
  final Future<bool> Function(BuildContext context, JsonMap record) run;
}

/// The standard management list: filters, a table, pagination, an "Add"
/// button and row actions. What is offered depends on what the page passes
/// in, which the page decides from the user's permissions; the data is
/// whatever the backend returns for this user.
class ResourcePage extends ConsumerStatefulWidget {
  const ResourcePage({
    required this.path,
    required this.columns,
    this.filters = const <FilterSpec>[],
    this.onCreate,
    this.rowActions,
    this.onRowTap,
    this.stats = const <StatSpec>[],
    this.exportName,
    this.importSpec,
    this.createLabelKey = AdminStrings.listCreate,
    this.exportPath,
    this.serverImport,
    this.footer,
    this.emptyTitle,
    this.emptyMessage,
    this.initialSearch,
    this.initialFilters = const <String, String>{},
    this.initialFilterChips = const <AbraFilterChipData>[],
    this.scrollWholePage = false,
    this.header,
    super.key,
  });

  final String? initialSearch;

  /// Filters the list opens with, for the list and its export.
  final Map<String, String> initialFilters;

  /// Names those of [initialFilters] that have no field on the page; shown until they are cleared.
  final List<AbraFilterChipData> initialFilterChips;

  /// The summary cards, filters, rows and pagination scroll together, instead
  /// of only the rows scrolling in the room left under the filters.
  final bool scrollWholePage;

  /// What sits above the list (a tab strip) and scrolls away with it. Shown
  /// only when [scrollWholePage] is on.
  final Widget? header;

  /// Specific empty title and message matching the demo
  final String? emptyTitle;
  final String? emptyMessage;

  /// Something shown under the table, inside the same card (the Amenities of
  /// the bus types page).
  final Widget? footer;

  /// The list as the server exports it (`GET <exportPath>/export`, as CSV or
  /// Excel, with the filters now chosen). Wins over [exportName], which makes
  /// a CSV on this device from the rows on screen.
  final String? exportPath;

  /// How to import from a file the server checks and saves; wins over
  /// [importSpec].
  final ServerImport? serverImport;

  /// The message key of the create button ("Add" unless a page uses the demo's
  /// own word, such as "New banner").
  final String createLabelKey;

  /// Summary cards above the toolbar.
  final List<StatSpec> stats;

  /// File name (without date) of the export; null hides the Export button.
  final String? exportName;

  /// How to import rows from a CSV file; null hides the Import button.
  final ImportSpec? importSpec;

  /// Path below `/catalogue` (or the full `onboarding/...` path).
  final String path;
  final List<ColumnSpec> columns;
  final List<FilterSpec> filters;

  /// Opens the create form; null when the user may not create. Returns true
  /// when something was created.
  final Future<bool> Function(BuildContext context)? onCreate;

  /// The actions for a row; may depend on the record (a draft can be
  /// published, a cancelled trip cannot).
  final List<RowAction> Function(JsonMap record)? rowActions;

  /// Called when a row or block is tapped.
  final void Function(BuildContext context, JsonMap record)? onRowTap;

  @override
  ConsumerState<ResourcePage> createState() => _ResourcePageState();
}

class _ResourcePageState extends ConsumerState<ResourcePage> {
  int _page = 1;
  final Map<String, String> _filters = <String, String>{};
  Timer? _searchPause;
  late final TextEditingController _searchFieldController;
  int _filterEpoch = 0;
  // The viewer's Table/List choice; null until they pick one (then the width decides)
  AbraView? _view;

  @override
  void initState() {
    super.initState();
    final search = widget.initialSearch?.trim() ?? '';
    _searchFieldController = TextEditingController(text: search);
    if (search.isNotEmpty) {
      _filters['query'] = search;
      _filters['search'] = search;
    }
    _filters.addAll(widget.initialFilters);
  }

  @override
  void dispose() {
    _searchPause?.cancel();
    _searchFieldController.dispose();
    super.dispose();
  }

  ResourceQuery get _query =>
      ResourceQuery(widget.path, page: _page, filters: Map.of(_filters));

  void _setFilter(String param, String? value) => setState(() {
    _page = 1;
    if (value == null || value.isEmpty) {
      _filters.remove(param);
    } else {
      _filters[param] = value;
    }
  });

  /// Loads the list again, with every other page and summary card: after a
  /// change any of their counts may be out of date.
  void _reload() => ref.invalidate(resourceListProvider);

  Future<void> _run(Future<bool> Function() action) async {
    final l10n = AbraLocalizations.of(context);
    final messenger = AbraToast.of(context);
    try {
      if (await action()) {
        _reload();
        messenger.success(l10n.text(AdminStrings.formSaved));
      }
    } on Object catch (error) {
      // An action without a form of its own (enable, disable): the reason
      // from the backend is shown here.
      messenger.error(failureText(l10n, error));
    }
  }

  Widget _filter(FilterSpec filter) {
    final l10n = AbraLocalizations.of(context);
    final label = l10n.text(filter.labelKey);
    final all = l10n.text(AdminStrings.listAll);
    Widget dropdown(Map<String, String> items) => AbraFilterDropdown<String>(
      label: label,
      value: items.containsKey(_filters[filter.param])
          ? _filters[filter.param]
          : '',
      width: 200,
      items: <String?, String>{'': all, ...items},
      onChanged: (value) => _setFilter(filter.param, value),
    );
    return switch (filter) {
      DateRangeFilter(:final toParam) => Wrap(
        spacing: AbraListPageStyle.gap,
        runSpacing: AbraListPageStyle.gap + 4,
        children: <Widget>[
          _dateField(l10n.text(AdminStrings.listDateFrom), filter.param),
          _dateField(l10n.text(AdminStrings.listDateTo), toParam),
        ],
      ),
      SearchFilter() => AbraFilterSearch(
        controller: _searchFieldController,
        hint: label,
        onChanged: (text) {
          _searchPause?.cancel();
          _searchPause = Timer(
            const Duration(milliseconds: 350),
            () => mounted ? _setFilter(filter.param, text.trim()) : null,
          );
        },
      ),
      ChoiceFilter(:final options) => dropdown(<String, String>{
        for (final entry in options.entries) entry.key: l10n.text(entry.value),
      }),
      RefFilter(:final optionsPath, :final labelOf) =>
        ref
            .watch(optionsProvider(optionsPath))
            .maybeWhen(
              data: (records) => dropdown(<String, String>{
                for (final record in records)
                  record['id']! as String: labelOf(record),
              }),
              orElse: () => dropdown(const <String, String>{}),
            ),
    };
  }

  /// A day of a date range, picked on a calendar; kept as `yyyy-mm-dd`, the
  /// form the backend reads.
  Widget _dateField(String label, String param) => AbraFilterDate(
    label: label,
    value: DateTime.tryParse(_filters[param] ?? ''),
    onChanged: (picked) =>
        _setFilter(param, picked?.toIso8601String().substring(0, 10)),
  );

  /// The active filters, named under the bar.
  List<AbraFilterChipData> _chips() {
    final l10n = AbraLocalizations.of(context);
    final chips = <AbraFilterChipData>[
      if (widget.initialFilters.keys.any(_filters.containsKey)) ...widget.initialFilterChips,
    ];
    final named = <String>{};
    for (final filter in widget.filters) {
      final params = filter is DateRangeFilter
          ? <String>[filter.param, filter.toParam]
          : <String>[filter.param];
      for (final param in params) {
        named.add(param);
        final value = _filters[param];
        if (value == null || value.isEmpty) continue;
        final label = switch (filter) {
          DateRangeFilter(:final toParam) => l10n.text(
            param == toParam
                ? AdminStrings.listDateTo
                : AdminStrings.listDateFrom,
          ),
          _ => l10n.text(filter.labelKey),
        };
        final shown = switch (filter) {
          DateRangeFilter() => switch (DateTime.tryParse(value)) {
            final DateTime day => AbraListPageStyle.date(day),
            null => value,
          },
          ChoiceFilter(:final options) =>
            options[value] == null ? value : l10n.text(options[value]!),
          RefFilter(:final optionsPath, :final labelOf) =>
            ref
                    .watch(optionsProvider(optionsPath))
                    .value
                    ?.where((record) => record['id'] == value)
                    .map(labelOf)
                    .firstOrNull ??
                value,
          SearchFilter() => value,
        };
        chips.add(
          AbraFilterChipData(
            label,
            shown,
            onRemove: () {
              if (filter is SearchFilter) {
                _searchFieldController.clear();
                // A search opened from elsewhere is sent under both names.
                _filters.remove(filter.param == 'query' ? 'search' : 'query');
              }
              _setFilter(param, null);
              setState(() => _filterEpoch += 1);
            },
          ),
        );
      }
    }
    // A summary card's filter that has no field of its own.
    for (final stat in widget.stats) {
      final own = stat.filters.keys.where((key) => !named.contains(key));
      if (own.isEmpty) continue;
      if (stat.filters.entries.every((e) => _filters[e.key] == e.value)) {
        chips.add(AbraFilterChipData('Showing', l10n.text(stat.labelKey)));
      }
    }
    return chips;
  }

  /// The server's own export of the list (`GET <exportPath>/export`) with
  /// the filters now chosen: the CSV it makes, saved as an Excel file with
  /// the same rows and columns.
  Future<void> _serverExport() async {
    final l10n = AbraLocalizations.of(context);
    final messenger = AbraToast.of(context);
    messenger.info(l10n.text(AdminStrings.listExporting));
    try {
      final path = widget.exportPath!;
      final bytes = await ref
          .read(catalogueRepositoryProvider)
          .download('$path/export', <String, String>{
            for (final entry in _filters.entries)
              if (entry.value.isNotEmpty) entry.key: entry.value,
            'format': 'csv',
          });
      downloadBytesFile(
        AbraExcel.fileName(path.split('/').last),
        AbraExcel.fromCsv(utf8.decode(bytes, allowMalformed: true)),
        mimeType: AbraExcel.mimeType,
      );
      messenger.success(l10n.text(AdminStrings.listExportReady));
    } on Object catch (error) {
      messenger.error(failureText(l10n, error));
    }
  }

  Future<void> _export() async {
    final l10n = AbraLocalizations.of(context);
    final messenger = AbraToast.of(context);
    final columns = widget.columns
        .where((column) => column.text != null)
        .toList();
    messenger.info(l10n.text(AdminStrings.listExporting));
    try {
      final repository = ref.read(catalogueRepositoryProvider);
      final rows = <List<Object?>>[];
      for (var page = 1; page <= 100; page++) {
        final result = await repository.list(
          ResourceQuery(
            widget.path,
            page: page,
            pageSize: 100,
            filters: Map.of(_filters),
          ),
        );
        for (final record in result.items) {
          rows.add(<Object?>[
            for (final column in columns) column.text!(record),
          ]);
        }
        if (!result.hasNext) break;
      }
      if (rows.isEmpty) {
        messenger.info(l10n.text(AdminStrings.listExportEmpty));
        return;
      }
      downloadBytesFile(
        AbraExcel.fileName(widget.exportName!),
        AbraExcel.build(
          header: <String>[
            for (final column in columns) l10n.text(column.labelKey),
          ],
          rows: rows,
        ),
        mimeType: AbraExcel.mimeType,
      );
      messenger.success(
        l10n.text(AdminStrings.listExportDone, <String, Object?>{
          'count': rows.length,
        }),
      );
    } on Object catch (error) {
      messenger.error(failureText(l10n, error));
    }
  }

  void _clearFilters() => setState(() {
    _page = 1;
    _filters.clear();
    // The filter fields keep their own text and selection; a new key gives
    // them a fresh start.
    _filterEpoch += 1;
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AbraLocalizations.of(context);
    final list = ref.watch(resourceListProvider(_query));
    final page = list.value;
    final showFailure = list.hasError && !list.isLoading;
    final isCompact = AbraBreakpoint.of(context) == AbraBreakpoint.phone;
    final shownView = AbraViewSwitch.resolveFor(context, _view);
    final shown = widget.columns.where((column) => !column.exportOnly).toList();
    final create = widget.onCreate == null
        ? null
        : () => _run(() => widget.onCreate!(context));

    final Widget content;
    if (showFailure) {
      content = AbraFailureView(
        failure: failureOf(list.error!),
        onRetry: _reload,
        onSignIn: () => context.go(AdminRoutes.signIn),
      );
    } else if (page == null) {
      content = _TableSkeleton(columns: shown.length);
    } else if (page.items.isEmpty) {
      final isFiltered = _filters.isNotEmpty;
      final defaultEmptyTitle =
          widget.emptyTitle ?? l10n.text(AdminStrings.listEmptyTitle);
      final defaultEmptyMessage =
          widget.emptyMessage ?? l10n.text(AdminStrings.listEmptyMessage);
      content = AbraStateView(
        kind: AbraStateKind.empty,
        title: isFiltered
            ? l10n.text(AdminStrings.listEmptyFilteredTitle)
            : defaultEmptyTitle,
        message: isFiltered
            ? l10n.text(AdminStrings.listEmptyFiltered)
            : defaultEmptyMessage,
        actionLabel: isFiltered
            ? l10n.text(AdminStrings.listClearFilters)
            : l10n.text(AdminStrings.listEmptyAction),
        onAction: isFiltered ? _clearFilters : create,
      );
    } else {
      content = _ResourceTable(
        columns: shown,
        records: page.items,
        actionsOf: widget.rowActions,
        isListView: shownView == AbraView.list,
        onAction: (action, record) => _run(() => action.run(context, record)),
        onRowTap: widget.onRowTap,
        scrollsWithPage: widget.scrollWholePage,
      );
    }

    final hasRows = !showFailure && page != null && page.items.isNotEmpty;
    final switcher = AnimatedSwitcher(
      duration: AbraMotion.isReduced(context)
          ? Duration.zero
          : AbraDurations.normal,
      // Every state fills the area: rows start at the top, a
      // message centres itself.
      layoutBuilder: (current, previous) => Stack(
        // A page that scrolls has no fixed height to fill: only the width.
        fit: widget.scrollWholePage ? StackFit.passthrough : StackFit.expand,
        children: <Widget>[...previous, ?current],
      ),
      child: KeyedSubtree(
        key: ValueKey<String>(
          showFailure
              ? 'failure'
              : page == null
              ? 'loading'
              : page.items.isEmpty
              ? 'empty'
              : 'rows',
        ),
        // In a scrolling page, a message or the loading shape needs a height.
        child: widget.scrollWholePage && !hasRows
            ? SizedBox(height: _stateHeight, child: content)
            : content,
      ),
    );

    final padding = EdgeInsets.all(isCompact ? AbraSpacing.md : AbraSpacing.xl);

    // 1. The filter bar: filters, ✕ Clear, then Import, Export, ＋ New and
    // Table/List at the end of the same bar.
    final bar = AbraFilterBar(
      filters: <Widget>[
        for (final filter in widget.filters)
          KeyedSubtree(
            key: ValueKey<String>('${filter.param}-$_filterEpoch'),
            child: _filter(filter),
          ),
      ],
      onClear: _filters.isNotEmpty ? _clearFilters : null,
      actions: <Widget>[
        if (widget.serverImport != null)
          AbraBarButton(
            label: l10n.text(AdminStrings.listImport),
            icon: Icons.file_upload_outlined,
            onPressed: () async {
              final saved = await showServerImportDialog(
                context,
                widget.serverImport!,
              );
              if (saved && mounted) _reload();
            },
          )
        else if (widget.importSpec != null)
          AbraBarButton(
            label: l10n.text(AdminStrings.listImport),
            icon: Icons.file_upload_outlined,
            onPressed: () async {
              await showImportDialog(context, widget.importSpec!);
              if (mounted) _reload();
            },
          ),
        if (widget.exportPath != null)
          AbraBarButton.export(
            key: const Key('resourceExportExcel'),
            onPressed: _serverExport,
          )
        else if (widget.exportName != null)
          AbraBarButton.export(
            key: const Key('resourceExportExcel'),
            onPressed: _export,
          ),
        if (create != null)
          AbraBarButton.create(
            label: l10n.text(widget.createLabelKey),
            onPressed: create,
          ),
        AbraViewSwitch(
          key: const Key('resourceViewSwitch'),
          view: shownView,
          onChanged: (v) => setState(() => _view = v),
        ),
      ],
      chips: AbraFilterChips(chips: _chips()),
    );

    // 2. The summary cards.
    final cards = widget.stats.isEmpty
        ? null
        : Padding(
            padding: const EdgeInsets.only(top: 16),
            child: AbraSummaryCards(
              cards: <Widget>[
                for (var i = 0; i < widget.stats.length; i++)
                  _StatCard(
                    spec: widget.stats[i],
                    tone: AbraCardTone.at(i),
                    path: widget.path,
                    selected: widget.stats[i].filters.entries.every(
                      (entry) => _filters[entry.key] == entry.value,
                    ),
                    onTap: () => setState(() {
                      _page = 1;
                      _filters
                        ..clear()
                        ..addAll(widget.stats[i].filters);
                      _filterEpoch += 1;
                    }),
                  ),
              ],
            ),
          );

    // 3. The full-width table, square, with its pages under it.
    final table = AbraTableFrame(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: widget.scrollWholePage
            ? MainAxisSize.min
            : MainAxisSize.max,
        children: <Widget>[
          // Shows that a list already on screen is being loaded again.
          SizedBox(
            height: 2,
            child: list.isLoading && page != null
                ? Semantics(
                    label: l10n.text(AdminStrings.listUpdating),
                    child: const LinearProgressIndicator(minHeight: 2),
                  )
                : const SizedBox.shrink(),
          ),
          if (widget.scrollWholePage) switcher else Expanded(child: switcher),
          if (page != null && page.total > 0) ...<Widget>[
            const Divider(height: 1, color: AbraTableStyle.rowLine),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AbraSpacing.lg,
                vertical: AbraSpacing.xs,
              ),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                runSpacing: AbraSpacing.xs,
                children: <Widget>[
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      page.total == 1
                          ? l10n.text(AdminStrings.commResultOne)
                          : l10n.text(
                              AdminStrings.commResults,
                              <String, Object?>{
                                'n': l10n.formatters.number(page.total),
                              },
                            ),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AbraColors.textSecondary,
                      ),
                    ),
                  ),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      TextButton(
                        onPressed: page.hasPrevious
                            ? () => setState(() => _page -= 1)
                            : null,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            const Icon(Icons.chevron_left, size: 16),
                            const SizedBox(width: 4),
                            Text(l10n.text(AdminStrings.commPrevious)),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AbraSpacing.sm,
                        ),
                        child: Text(
                          l10n.text(AdminStrings.commPage, <String, Object?>{
                            'page': l10n.formatters.number(_page),
                            'pages': l10n.formatters.number(
                              page.total == 0
                                  ? 1
                                  : ((page.total - 1) ~/
                                            (page.pageSize > 0
                                                ? page.pageSize
                                                : 20)) +
                                        1,
                            ),
                          }),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      TextButton(
                        onPressed: page.hasNext
                            ? () => setState(() => _page += 1)
                            : null,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Text(l10n.text(AdminStrings.commNext)),
                            const SizedBox(width: 4),
                            const Icon(Icons.chevron_right, size: 16),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
          if (widget.footer != null) ...<Widget>[
            const Divider(height: 1),
            widget.footer!,
          ],
        ],
      ),
    );

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: widget.scrollWholePage
          ? MainAxisSize.min
          : MainAxisSize.max,
      children: <Widget>[
        bar,
        ?cards,
        const SizedBox(height: 16),
        if (widget.scrollWholePage) table else Expanded(child: table),
      ],
    );

    return AdminPageRefreshHook(
      onRefresh: _reload,
      child: widget.scrollWholePage
          ? SingleChildScrollView(
              key: const Key('resourcePageScroll'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  ?widget.header,
                  Padding(padding: padding, child: body),
                ],
              ),
            )
          : Padding(padding: padding, child: body),
    );
  }
}

const double _headingHeight = 44;
const double _rowHeight = 56;

/// The room for a message or the loading shape when the whole page scrolls.
const double _stateHeight = 360;

/// The records of one page.
///
/// Wide enough: a table whose data columns scroll sideways when they do not
/// fit, with the actions pinned at the trailing edge so they are always on
/// screen. Narrow (a phone): one block per record, actions underneath.
class _ResourceTable extends StatefulWidget {
  const _ResourceTable({
    required this.columns,
    required this.records,
    required this.actionsOf,
    required this.onAction,
    this.onRowTap,
    this.isListView = false,
    this.scrollsWithPage = false,
  });

  final List<ColumnSpec> columns;
  final List<JsonMap> records;
  final List<RowAction> Function(JsonMap record)? actionsOf;
  final void Function(RowAction action, JsonMap record) onAction;
  final void Function(BuildContext context, JsonMap record)? onRowTap;
  final bool isListView;

  /// The page around the records scrolls, so the blocks take their full height.
  final bool scrollsWithPage;

  @override
  State<_ResourceTable> createState() => _ResourceTableState();
}

class _ResourceTableState extends State<_ResourceTable> {
  static const double _actionSize = 40;

  final ScrollController _horizontal = ScrollController();

  /// True when the data columns are wider than the room they have, so some
  /// of them are under the pinned actions until scrolled.
  bool _overflows = false;

  @override
  void dispose() {
    _horizontal.dispose();
    super.dispose();
  }

  Widget _actions(JsonMap record) {
    final l10n = AbraLocalizations.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (final action in widget.actionsOf!(record))
          IconButton(
            icon: Icon(
              action.icon,
              size: 18,
              color:
                  action.icon == Icons.delete_outline ||
                      action.icon == Icons.delete
                  ? AbraColors.danger
                  : AbraColors.navy,
            ),
            tooltip: l10n.text(action.labelKey),
            constraints: const BoxConstraints.tightFor(
              width: _actionSize,
              height: _actionSize,
            ),
            onPressed: () => widget.onAction(action, record),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    // The chosen view at every width: a narrow table scrolls sideways
    builder: (context, constraints) =>
        widget.isListView ? _blocks() : _table(constraints.maxWidth),
  );

  TextStyle get _headingStyle => TextStyle(
    color: Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFF94A3B8)
        : const Color(0xFF475569),
    fontWeight: FontWeight.w700,
    fontSize: 12,
  );

  Widget _table(double width) {
    final l10n = AbraLocalizations.of(context);
    final hasActions = widget.actionsOf != null;
    final mostActions = hasActions
        ? widget.records
              .map((record) => widget.actionsOf!(record).length)
              .fold<int>(1, (most, count) => count > most ? count : most)
        : 0;
    // On touch platforms each button is padded to the minimum tap target.
    final actionSlot =
        Theme.of(context).materialTapTargetSize == MaterialTapTargetSize.padded
        ? kMinInteractiveDimension
        : _actionSize;
    final actionsWidth = hasActions
        ? mostActions * actionSlot + AbraSpacing.lg * 2
        : 0.0;

    final data = NotificationListener<ScrollMetricsNotification>(
      onNotification: (notification) {
        final overflows = notification.metrics.maxScrollExtent > 0;
        if (overflows != _overflows) setState(() => _overflows = overflows);
        return false;
      },
      child: Scrollbar(
        controller: _horizontal,
        thumbVisibility: true,
        child: SingleChildScrollView(
          controller: _horizontal,
          scrollDirection: Axis.horizontal,
          // Room for the scrollbar under the last row.
          padding: EdgeInsets.only(bottom: _overflows ? AbraSpacing.lg : 0),
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: width - actionsWidth),
            child: AbraGridTable(
              table: DataTable(
                showCheckboxColumn: false,
                headingRowHeight: _headingHeight,
                dataRowMinHeight: _rowHeight,
                dataRowMaxHeight: _rowHeight,
                horizontalMargin: AbraSpacing.lg,
                columnSpacing: AbraSpacing.xl,
                dividerThickness: 1,
                headingRowColor: WidgetStatePropertyAll<Color>(
                  Theme.of(context).brightness == Brightness.dark
                      ? const Color(0xFF1E293B)
                      : const Color(0xFFF1F5F9),
                ),
                headingTextStyle: _headingStyle,
                dataTextStyle: Theme.of(context).textTheme.bodyMedium,
                columns: <DataColumn>[
                  for (final column in widget.columns)
                    DataColumn(
                      label: Text(l10n.text(column.labelKey)),
                      numeric: column.isNumeric,
                      columnWidth: const IntrinsicColumnWidth(flex: 1),
                    ),
                ],
                rows: <DataRow>[
                  for (final record in widget.records)
                    DataRow(
                      onSelectChanged: widget.onRowTap == null
                          ? null
                          : (_) => widget.onRowTap!(context, record),
                      cells: <DataCell>[
                        for (final column in widget.columns)
                          DataCell(
                            column.cell(context, record),
                            onTap: widget.onRowTap == null
                                ? null
                                : () => widget.onRowTap!(context, record),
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

    if (!hasActions) return SingleChildScrollView(child: data);

    const line = BorderSide(color: AbraTableStyle.bodyColumnLine);
    const rowLine = BorderSide(color: AbraTableStyle.rowLine);
    final pinned = DecoratedBox(
      decoration: BoxDecoration(
        color: AbraColors.white,
        border: const BorderDirectional(start: line),
        // Says that columns continue underneath.
        boxShadow: _overflows
            ? const <BoxShadow>[
                BoxShadow(
                  color: Color(0x1F071E3D),
                  blurRadius: 12,
                  offset: Offset(-4, 0),
                ),
              ]
            : null,
      ),
      child: SizedBox(
        width: actionsWidth,
        child: Column(
          children: <Widget>[
            // The header gradient ends in this colour, at the table's end.
            Container(
              height: _headingHeight,
              color: AbraTableStyle.headerEnd,
              alignment: AlignmentDirectional.centerStart,
              padding: const EdgeInsets.symmetric(horizontal: AbraSpacing.lg),
              child: Text(
                l10n.text(AdminStrings.listActions),
                style: AbraTableStyle.headerTextStyle,
              ),
            ),
            for (final (index, record) in widget.records.indexed)
              Container(
                height: _rowHeight,
                decoration: BoxDecoration(
                  color: index.isOdd ? AbraTableStyle.stripe : null,
                  border: const Border(top: rowLine),
                ),
                alignment: AlignmentDirectional.centerStart,
                padding: const EdgeInsets.symmetric(horizontal: AbraSpacing.sm),
                child: _actions(record),
              ),
          ],
        ),
      ),
    );

    return SingleChildScrollView(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(child: data),
          pinned,
        ],
      ),
    );
  }

  Widget _blocks() {
    final l10n = AbraLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    return ListView.separated(
      shrinkWrap: widget.scrollsWithPage,
      physics: widget.scrollsWithPage
          ? const NeverScrollableScrollPhysics()
          : null,
      itemCount: widget.records.length,
      separatorBuilder: (context, _) => const Divider(),
      itemBuilder: (context, index) {
        final record = widget.records[index];
        final item = Padding(
          padding: const EdgeInsets.all(AbraSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              DefaultTextStyle.merge(
                style: textTheme.titleMedium,
                child: widget.columns.first.cell(context, record),
              ),
              const SizedBox(height: AbraSpacing.sm),
              for (final column in widget.columns.skip(1))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: AbraSpacing.xs),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      SizedBox(
                        width: 128,
                        child: Text(
                          l10n.text(column.labelKey),
                          style: textTheme.bodySmall,
                        ),
                      ),
                      Expanded(
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: column.cell(context, record),
                        ),
                      ),
                    ],
                  ),
                ),
              if (widget.actionsOf != null)
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: _actions(record),
                ),
            ],
          ),
        );
        return widget.onRowTap == null
            ? item
            : InkWell(
                onTap: () => widget.onRowTap!(context, record),
                child: item,
              );
      },
    );
  }
}

/// The shape of the table while its first page loads.
class _TableSkeleton extends StatelessWidget {
  const _TableSkeleton({required this.columns});

  final int columns;

  @override
  Widget build(BuildContext context) => AbraSkeletonGroup(
    child: ClipRect(
      child: OverflowBox(
        alignment: Alignment.topCenter,
        maxHeight: double.infinity,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const SizedBox(
              height: _headingHeight,
              child: ColoredBox(
                color: AbraColors.lightGray,
                child: SizedBox.expand(),
              ),
            ),
            for (var row = 0; row < 8; row++)
              Container(
                height: _rowHeight,
                decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: AbraColors.divider)),
                ),
                padding: const EdgeInsets.symmetric(horizontal: AbraSpacing.lg),
                child: Row(
                  children: <Widget>[
                    for (var column = 0; column < columns.clamp(2, 6); column++)
                      Expanded(
                        flex: column == 0 ? 3 : 2,
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: FractionallySizedBox(
                            widthFactor: (row + column).isEven ? 0.7 : 0.5,
                            child: const AbraSkeleton(),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

/// A summary card: a number and what it counts. The number comes from the same list API, asking
/// for one record of those matching the card's filters and reading the total.
class _StatCard extends ConsumerWidget {
  const _StatCard({
    required this.spec,
    required this.tone,
    required this.path,
    required this.selected,
    required this.onTap,
  });

  final StatSpec spec;
  final AbraCardTone tone;
  final String path;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AbraLocalizations.of(context);
    final total = ref
        .watch(
          resourceListProvider(
            ResourceQuery(path, pageSize: 1, filters: spec.filters),
          ),
        )
        .value
        ?.total;
    return AbraSummaryCard(
      icon: spec.icon,
      value: total == null ? '-' : l10n.formatters.number(total),
      label: l10n.text(spec.labelKey),
      tone: tone,
      selected: selected,
      onTap: onTap,
    );
  }
}
