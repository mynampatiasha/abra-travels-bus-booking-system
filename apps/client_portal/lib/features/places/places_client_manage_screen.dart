import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import '../../shell/portal_refresh_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_localization/shared_localization.dart';
import 'package:shared_models/shared_models.dart';
import 'package:shared_network/shared_network.dart';
import 'package:shared_permissions/shared_permissions.dart';
import 'package:shared_theme/shared_theme.dart';
import 'package:shared_ui/shared_ui.dart';

import '../../app/providers.dart';
import '../../core/async_value_view.dart';
import '../../core/browser_files.dart';
import '../../core/failure_text.dart';
import '../../core/widgets/portal_filter_bar.dart';
import '../../core/widgets/portal_table_style.dart';

// The client portal Places page (demo page `places`): Abra keeps one list of
// boarding and dropping points; an operator asks Abra to add one it needs
// (`client/place-requests`), follows its requests, and sees the places it can
// use (`catalogue/locations`, the shared ones and its own).

// ===== 1. MODELS =====

/// One page of a list, as the server sent it.
class PlacesPage {
  const PlacesPage(this.items, this.page, this.total, this.pageSize);

  final List<JsonMap> items;
  final int page;
  final int total;
  final int pageSize;

  bool get hasPrevious => page > 1;
  bool get hasNext => page * pageSize < total;
}

/// Which list, which page, which filters. Value-equal, so it keys a provider.
@immutable
class PlacesQuery {
  const PlacesQuery(this.path, {this.page = 1, this.filters = const {}});

  final String path;
  final int page;
  final Map<String, String> filters;

  String get _key =>
      '$path|$page|${(filters.entries.toList()..sort((a, b) => a.key.compareTo(b.key))).map((e) => '${e.key}=${e.value}').join('&')}';

  @override
  bool operator ==(Object other) => other is PlacesQuery && other._key == _key;

  @override
  int get hashCode => _key.hashCode;
}

const requestStatusLabels = <String, String>{
  'PENDING': 'Pending',
  'APPROVED': 'Approved',
  'REJECTED': 'Rejected',
};

AbraStatusTone requestTone(Object? status) => switch (status) {
  'APPROVED' => AbraStatusTone.success,
  'REJECTED' => AbraStatusTone.danger,
  _ => AbraStatusTone.warning,
};

const placeUseLabels = <String, String>{
  'BOARDING': 'Boarding',
  'DROPPING': 'Dropping',
  'BOTH': 'Both',
};

/// "just now", "5 min ago", "3 h ago", "2 days ago".
String timeAgo(Object? iso, {DateTime? now}) {
  final at = DateTime.tryParse('${iso ?? ''}');
  if (at == null) return '';
  final minutes = (now ?? DateTime.now()).difference(at).inMinutes;
  if (minutes < 1) return 'just now';
  if (minutes < 60) return '$minutes min ago';
  if (minutes < 24 * 60) return '${minutes ~/ 60} h ago';
  return '${minutes ~/ (24 * 60)} days ago';
}

// ===== 2. STATE AND API =====

const _requestsPath = 'client/place-requests';
const _placesPath = 'catalogue/locations';
const _pageSize = 20;

final placesListProvider = FutureProvider.autoDispose
    .family<PlacesPage, PlacesQuery>((ref, query) async {
      final response = await ref
          .watch(appDependenciesProvider)
          .apiClient
          .get(
            query.path,
            query: <String, Object?>{
              'page': query.page,
              'pageSize': _pageSize,
              for (final entry in query.filters.entries)
                if (entry.value.isNotEmpty) entry.key: entry.value,
            },
          );
      final info = response.page;
      return PlacesPage(
        response.decodeList((json) => json),
        info?.page ?? query.page,
        info?.total ?? 0,
        info?.pageSize ?? _pageSize,
      );
    });

/// The active cities, for the City field and filter, and to name a place's city.
final placeCitiesProvider = FutureProvider.autoDispose<List<JsonMap>>(
  (ref) async =>
      (await ref
              .watch(appDependenciesProvider)
              .apiClient
              .get('$_requestsPath/cities'))
          .decodeList((json) => json),
);

// ===== 3. WIDGETS =====

/// A white card with a title and something on the right of it.
class PlacesCard extends StatelessWidget {
  const PlacesCard({
    required this.title,
    required this.child,
    this.actions = const <Widget>[],
    super.key,
  });

  final String title;
  final List<Widget> actions;
  final Widget child;

  @override
  Widget build(BuildContext context) => AbraCard(
    child: Padding(
      padding: const EdgeInsets.all(AbraSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AbraSpacing.md,
            runSpacing: AbraSpacing.sm,
            children: <Widget>[
              Text(title, style: Theme.of(context).textTheme.titleMedium),
              Wrap(
                spacing: AbraSpacing.sm,
                runSpacing: AbraSpacing.sm,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: actions,
              ),
            ],
          ),
          const SizedBox(height: AbraSpacing.md),
          child,
        ],
      ),
    ),
  );
}

/// Table or list: two views of the same rows (the shared Table | List switch).
class ViewToggle extends StatelessWidget {
  const ViewToggle({required this.asTable, required this.onChanged, super.key});

  /// The view on screen (the same value goes to [PlacesTable.asTable]).
  final bool asTable;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => AbraViewSwitch(
    view: asTable ? AbraView.table : AbraView.list,
    onChanged: (view) => onChanged(view == AbraView.table),
  );
}

/// One column of a [PlacesTable].
class PlacesColumn {
  const PlacesColumn(this.label, this.cell);

  final String label;
  final Widget Function(JsonMap row) cell;
}

/// The rows of a list as a table or as cards, as the Table | List switch shows
/// (at every width: a narrow table scrolls sideways). Tapping a row opens it.
class PlacesTable extends StatelessWidget {
  const PlacesTable({
    required this.columns,
    required this.rows,
    required this.asTable,
    this.onOpen,
    super.key,
  });

  final List<PlacesColumn> columns;
  final List<JsonMap> rows;
  final bool asTable;
  final void Function(JsonMap row)? onOpen;

  @override
  Widget build(BuildContext context) {
    if (!asTable) {
      return Column(
        children: <Widget>[
          for (final row in rows)
            InkWell(
              onTap: onOpen == null ? null : () => onOpen!(row),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: AbraSpacing.md),
                decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: AbraColors.divider)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    columns.first.cell(row),
                    const SizedBox(height: AbraSpacing.xs),
                    Wrap(
                      spacing: AbraSpacing.lg,
                      runSpacing: AbraSpacing.xs,
                      children: <Widget>[
                        for (final column in columns.skip(1))
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Text(
                                '${column.label}: ',
                                style: const TextStyle(
                                  color: AbraColors.textSecondary,
                                  fontSize: 12,
                                ),
                              ),
                              column.cell(row),
                            ],
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      );
    }
    return Container(
      width: double.infinity,
      decoration: PortalTableStyle.frame(context),
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: constraints.maxWidth),
            child: PortalTable(
              table: DataTable(
                showCheckboxColumn: false,
                headingTextStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: AbraColors.white,
                  fontWeight: FontWeight.w700,
                ),
                dataRowMinHeight: 56,
                dataRowMaxHeight: 64,
                columns: <DataColumn>[
                  for (final column in columns)
                    DataColumn(label: Text(column.label)),
                ],
                rows: <DataRow>[
                  for (final row in rows)
                    DataRow(
                      onSelectChanged: onOpen == null ? null : (_) => onOpen!(row),
                      cells: <DataCell>[
                        for (final column in columns) DataCell(column.cell(row)),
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

/// A name with a smaller grey line under it.
Widget twoLines(Object? title, Object? subtitle) => Column(
  mainAxisSize: MainAxisSize.min,
  crossAxisAlignment: CrossAxisAlignment.start,
  children: <Widget>[
    Text('${title ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700)),
    if ('${subtitle ?? ''}'.isNotEmpty)
      Text(
        '$subtitle',
        style: const TextStyle(fontSize: 12, color: AbraColors.textSecondary),
      ),
  ],
);

/// Previous and next page, with "1-20 of 45".
class PlacesPager extends StatelessWidget {
  const PlacesPager({required this.page, required this.onPage, super.key});

  final PlacesPage page;
  final ValueChanged<int> onPage;

  @override
  Widget build(BuildContext context) {
    if (page.total <= page.pageSize) return const SizedBox.shrink();
    final first = (page.page - 1) * page.pageSize + 1;
    final last = first + page.items.length - 1;
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: <Widget>[
        Text('$first-$last of ${page.total}'),
        IconButton(
          tooltip: 'Previous page',
          icon: const Icon(Icons.chevron_left),
          onPressed: page.hasPrevious ? () => onPage(page.page - 1) : null,
        ),
        IconButton(
          tooltip: 'Next page',
          icon: const Icon(Icons.chevron_right),
          onPressed: page.hasNext ? () => onPage(page.page + 1) : null,
        ),
      ],
    );
  }
}

/// Loading, failure, empty or the rows of one list.
class PlacesListBody extends ConsumerWidget {
  const PlacesListBody({
    required this.query,
    required this.emptyTitle,
    required this.emptyMessage,
    required this.builder,
    required this.onPage,
    super.key,
  });

  final PlacesQuery query;
  final String emptyTitle;
  final String emptyMessage;
  final Widget Function(List<JsonMap> rows) builder;
  final ValueChanged<int> onPage;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      AsyncValueView<PlacesPage>(
        value: ref.watch(placesListProvider(query)),
        onRetry: () => ref.invalidate(placesListProvider(query)),
        data: (context, page) => page.items.isEmpty
            ? AbraStateView(
                kind: AbraStateKind.empty,
                title: query.filters.isEmpty ? emptyTitle : 'Nothing matches',
                message: query.filters.isEmpty
                    ? emptyMessage
                    : 'Try another search or city.',
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  builder(page.items),
                  PlacesPager(page: page, onPage: onPage),
                ],
              ),
      );
}

/// The read-only window of a request or a place.
Future<void> showPlaceDetail(
  BuildContext context,
  String title,
  List<(String, String)> lines,
) => showDialog<void>(
  context: context,
  builder: (context) => AlertDialog(
    title: Text(title),
    content: SizedBox(
      width: 420,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          for (final (label, value) in lines)
            if (value.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: AbraSpacing.sm),
                child: Text.rich(
                  TextSpan(
                    children: <InlineSpan>[
                      TextSpan(
                        text: '$label\n',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AbraColors.textSecondary,
                        ),
                      ),
                      TextSpan(text: value),
                    ],
                  ),
                ),
              ),
        ],
      ),
    ),
    actions: <Widget>[
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Close'),
      ),
    ],
  ),
);

/// "Request a place": City, Place name, Address, Landmark. Returns true when
/// the request was sent.
class RequestPlaceDialog extends ConsumerStatefulWidget {
  const RequestPlaceDialog({super.key});

  @override
  ConsumerState<RequestPlaceDialog> createState() => _RequestPlaceDialogState();
}

class _RequestPlaceDialogState extends ConsumerState<RequestPlaceDialog> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _address = TextEditingController();
  final _landmark = TextEditingController();
  final _position = TextEditingController();
  String? _cityId;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    _landmark.dispose();
    _position.dispose();
    super.dispose();
  }

  /// "13.0674, 80.1956" as Google Maps copies it; null when it is not that.
  static (double, double)? _positionOf(String text) {
    final parts = text.split(',').map((p) => double.tryParse(p.trim())).toList();
    if (parts.length != 2) return null;
    final latitude = parts[0];
    final longitude = parts[1];
    if (latitude == null || longitude == null) return null;
    if (latitude.abs() > 90 || longitude.abs() > 180) return null;
    return (latitude, longitude);
  }

  Future<void> _send() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    final position = _positionOf(_position.text);
    if (position == null) {
      final confirmed = await showAbraConfirmDialog(
        context,
        title: 'Send without the map position?',
        message:
            'Without it the live map cannot show this stop to the captain '
            'and the passengers.',
        confirmLabel: 'Send without it',
      );
      if (!confirmed || !mounted) return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(appDependenciesProvider)
          .apiClient
          .post(
            _requestsPath,
            body: <String, Object?>{
              'cityId': _cityId,
              'name': _name.text.trim(),
              'address': _address.text.trim(),
              if (_landmark.text.trim().isNotEmpty)
                'landmark': _landmark.text.trim(),
              if (position != null) ...<String, Object?>{
                'latitude': position.$1,
                'longitude': position.$2,
              },
            },
          );
      if (mounted) Navigator.of(context).pop(true);
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = failureText(AbraLocalizations.of(context), error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cities = ref.watch(placeCitiesProvider);
    final isPhone = AbraBreakpoint.of(context) == AbraBreakpoint.phone;
    final cityItems = cities.value ?? const <JsonMap>[];
    _cityId ??= cityItems.firstOrNull?['id'] as String?;
    String? required(String? value, String label) =>
        (value ?? '').trim().length < 2 ? '$label is required' : null;

    final name = TextFormField(
      controller: _name,
      decoration: const InputDecoration(
        labelText: 'Place name *',
        hintText: 'Miyapur Metro Pickup',
      ),
      validator: (value) => required(value, 'Place name'),
    );
    final city = DropdownButtonFormField<String>(
      initialValue: _cityId,
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'City'),
      items: <DropdownMenuItem<String>>[
        for (final city in cityItems)
          DropdownMenuItem<String>(
            value: city['id'] as String?,
            child: Text('${city['name']}'),
          ),
      ],
      validator: (value) => value == null ? 'Choose a city' : null,
      onChanged: (value) => setState(() => _cityId = value),
    );

    return AlertDialog(
      title: const Text('Request a place'),
      content: SizedBox(
        width: 560,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                if (isPhone) ...<Widget>[
                  city,
                  const SizedBox(height: AbraSpacing.md),
                  name,
                ] else
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(child: city),
                      const SizedBox(width: AbraSpacing.md),
                      Expanded(child: name),
                    ],
                  ),
                const SizedBox(height: AbraSpacing.md),
                TextFormField(
                  controller: _address,
                  decoration: const InputDecoration(labelText: 'Address *'),
                  validator: (value) => required(value, 'Address'),
                ),
                const SizedBox(height: AbraSpacing.md),
                TextFormField(
                  controller: _landmark,
                  decoration: const InputDecoration(labelText: 'Landmark'),
                ),
                const SizedBox(height: AbraSpacing.md),
                TextFormField(
                  key: const Key('place-request-position'),
                  controller: _position,
                  decoration: const InputDecoration(
                    labelText: 'Map position',
                    hintText: '13.067439, 80.195641',
                    helperText:
                        'In Google Maps, press and hold the exact spot, then copy the two numbers here.',
                    helperMaxLines: 2,
                  ),
                  validator: (value) =>
                      (value ?? '').trim().isEmpty || _positionOf(value!) != null
                      ? null
                      : 'Enter two numbers with a comma, for example 13.067439, 80.195641',
                ),
                const SizedBox(height: AbraSpacing.md),
                Container(
                  padding: const EdgeInsets.all(AbraSpacing.md),
                  decoration: const BoxDecoration(
                    color: AbraColors.lightBlue,
                    borderRadius: AbraRadius.medium,
                  ),
                  child: const Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Icon(
                        Icons.info_outline,
                        size: 18,
                        color: AbraColors.blueDark,
                      ),
                      SizedBox(width: AbraSpacing.sm),
                      Expanded(
                        child: Text(
                          'Abra checks it is not too close to an existing '
                          'point, then adds it for every partner.',
                          style: TextStyle(color: AbraColors.blueDark),
                        ),
                      ),
                    ],
                  ),
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: AbraSpacing.md),
                    child: Text(
                      _error!,
                      style: const TextStyle(color: AbraColors.danger),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        AbraButton(
          label: 'Send request',
          isLoading: _busy,
          onPressed: _busy || cities.value == null ? null : _send,
        ),
      ],
    );
  }
}

// ===== 4. THE SCREEN =====

/// Places: "Request a place", "Your requests" and "Places you can use".
class PlacesClientManageScreen extends ConsumerStatefulWidget {
  const PlacesClientManageScreen({super.key});

  @override
  ConsumerState<PlacesClientManageScreen> createState() =>
      _PlacesClientManageScreenState();
}

class _PlacesClientManageScreenState
    extends ConsumerState<PlacesClientManageScreen> {
  int _requestsPage = 1;
  int _placesPage = 1;
  // The viewer's Table/List choices; null until they pick (then the width decides)
  AbraView? _requestsView;
  AbraView? _placesView;
  bool get _requestsAsTable =>
      AbraViewSwitch.resolveFor(context, _requestsView) == AbraView.table;
  bool get _placesAsTable =>
      AbraViewSwitch.resolveFor(context, _placesView) == AbraView.table;
  String _requestsSearch = '';
  String? _requestsStatus;
  String? _requestsCityId;
  final _requestsSearchCtrl = TextEditingController();
  Timer? _requestsSearchPause;
  String _search = '';
  String? _cityId;
  final _searchCtrl = TextEditingController();
  Timer? _searchPause;

  @override
  void dispose() {
    _requestsSearchPause?.cancel();
    _requestsSearchCtrl.dispose();
    _searchPause?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Map<String, String> get _requestsFilters => <String, String>{
    if (_requestsSearch.isNotEmpty) 'query': _requestsSearch,
    if (_requestsStatus != null) 'status': _requestsStatus!,
    if (_requestsCityId != null) 'cityId': _requestsCityId!,
  };

  PlacesQuery get _requestsQuery => PlacesQuery(
    _requestsPath,
    page: _requestsPage,
    filters: _requestsFilters,
  );

  PlacesQuery get _placesQuery => PlacesQuery(
    _placesPath,
    page: _placesPage,
    filters: <String, String>{
      'active': 'true',
      if (_search.isNotEmpty) 'query': _search,
      if (_cityId != null) 'cityId': _cityId!,
    },
  );

  Future<void> _request() async {
    final messenger = AbraToast.of(context);
    final sent = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => const RequestPlaceDialog(),
    );
    if (sent != true || !mounted) return;
    setState(() => _requestsPage = 1);
    ref.invalidate(placesListProvider);
    messenger.success('Sent to Abra');
  }

  Future<void> _export() async {
    final l10n = AbraLocalizations.of(context);
    final messenger = AbraToast.of(context);
    try {
      final query = Uri(
        queryParameters: <String, String>{
          'format': 'csv',
          ..._requestsFilters,
        },
      ).query;
      final bytes = await ref
          .read(appDependenciesProvider)
          .apiClient
          .getBytes('$_requestsPath/export?$query');
      final excelBytes = AbraExcel.fromCsv(
        utf8.decode(bytes),
        sheetName: 'Place requests',
      );
      downloadBytesFile(
        AbraExcel.fileName('place-requests'),
        excelBytes,
        AbraExcel.mimeType,
      );
      messenger.success('The file is ready.');
    } on Object catch (error) {
      messenger.error(failureText(l10n, error));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final access = ref.watch(accessProvider);
    final canRequest = access.can(PermissionKeys.routesCreate);
    final cities = ref.watch(placeCitiesProvider).value ?? const <JsonMap>[];
    final cityNames = <String, String>{
      for (final city in cities) '${city['id']}': '${city['name']}',
    };
    final hasRequestsFilters =
        _requestsSearch.isNotEmpty ||
        _requestsStatus != null ||
        _requestsCityId != null;
    final hasPlacesFilters = _search.isNotEmpty || _cityId != null;

    return PortalPageRefreshHook(
      onRefresh: () => ref.invalidate(placesListProvider),
      child: ListView(
        padding: PortalListLayout.padding(context),
        children: <Widget>[
          Text('Your requests', style: theme.textTheme.titleMedium),
          const SizedBox(height: AbraSpacing.sm),
          PortalFilterBar(
            searchWidth: 220,
            search: TextField(
              controller: _requestsSearchCtrl,
              decoration: portalSearchDecoration(
                hint: 'Search place or address',
                onClear: _requestsSearchCtrl.text.isEmpty
                    ? null
                    : () {
                        _requestsSearchPause?.cancel();
                        setState(() {
                          _requestsSearchCtrl.clear();
                          _requestsSearch = '';
                          _requestsPage = 1;
                        });
                      },
              ),
              onChanged: (text) {
                _requestsSearchPause?.cancel();
                _requestsSearchPause = Timer(
                  const Duration(milliseconds: 350),
                  () => mounted
                      ? setState(() {
                          _requestsSearch = text.trim();
                          _requestsPage = 1;
                        })
                      : null,
                );
              },
            ),
            filters: <PortalFilter>[
              PortalFilter(
                width: 135,
                child: DropdownButtonFormField<String>(
                  key: ValueKey('place-requests-status-${_requestsStatus ?? ''}'),
                  initialValue: _requestsStatus ?? '',
                  isExpanded: true,
                  decoration: portalFilterDecoration(label: 'Status'),
                  items: const <DropdownMenuItem<String>>[
                    DropdownMenuItem<String>(value: '', child: Text('All')),
                    DropdownMenuItem<String>(
                      value: 'PENDING',
                      child: Text('Pending'),
                    ),
                    DropdownMenuItem<String>(
                      value: 'APPROVED',
                      child: Text('Approved'),
                    ),
                    DropdownMenuItem<String>(
                      value: 'REJECTED',
                      child: Text('Rejected'),
                    ),
                  ],
                  onChanged: (value) => setState(() {
                    _requestsStatus = (value ?? '').isEmpty ? null : value;
                    _requestsPage = 1;
                  }),
                ),
              ),
              PortalFilter(
                width: 145,
                child: DropdownButtonFormField<String>(
                  key: ValueKey('place-requests-city-${_requestsCityId ?? ''}'),
                  initialValue: _requestsCityId ?? '',
                  isExpanded: true,
                  decoration: portalFilterDecoration(label: 'City'),
                  items: <DropdownMenuItem<String>>[
                    const DropdownMenuItem<String>(value: '', child: Text('All')),
                    for (final city in cities)
                      DropdownMenuItem<String>(
                        value: '${city['id']}',
                        child: Text('${city['name']}'),
                      ),
                  ],
                  onChanged: (value) => setState(() {
                    _requestsCityId = (value ?? '').isEmpty ? null : value;
                    _requestsPage = 1;
                  }),
                ),
              ),
            ],
            trailing: ViewToggle(
              asTable: _requestsAsTable,
              onChanged: (value) => setState(
                () => _requestsView = value ? AbraView.table : AbraView.list,
              ),
            ),
            onClear: hasRequestsFilters
                ? () {
                    _requestsSearchPause?.cancel();
                    setState(() {
                      _requestsSearchCtrl.clear();
                      _requestsSearch = '';
                      _requestsStatus = null;
                      _requestsCityId = null;
                      _requestsPage = 1;
                    });
                  }
                : null,
            actions: <Widget>[
              AbraButton(
                label: 'Export Excel',
                icon: Icons.file_download_outlined,
                variant: AbraButtonVariant.secondary,
                onPressed: _export,
              ),
              if (canRequest)
                AbraButton(
                  label: 'Request a place',
                  icon: Icons.add,
                  onPressed: _request,
                ),
            ],
            chips: <PortalFilterChipData>[
              if (_requestsSearch.isNotEmpty)
                PortalFilterChipData('Search', _requestsSearch),
              if (_requestsStatus != null)
                PortalFilterChipData(
                  'Status',
                  requestStatusLabels[_requestsStatus!] ?? _requestsStatus!,
                ),
              if (_requestsCityId != null)
                PortalFilterChipData(
                  'City',
                  cityNames[_requestsCityId!] ?? _requestsCityId!,
                ),
            ],
          ),
          const SizedBox(height: PortalListLayout.gap),
          PlacesListBody(
            query: _requestsQuery,
            emptyTitle: 'No requests',
            emptyMessage:
                'Requests you send to Abra appear here with their status.',
            onPage: (page) => setState(() => _requestsPage = page),
            builder: (rows) => PlacesTable(
              asTable: _requestsAsTable,
              rows: rows,
              onOpen: (row) => showPlaceDetail(context, '${row['name']}', [
                ('City', '${row['cityName'] ?? ''}'),
                ('Place', '${row['name'] ?? ''}'),
                ('Address', '${row['address'] ?? ''}'),
                ('Landmark', '${row['landmark'] ?? ''}'),
                ('Requested', timeAgo(row['requestedAt'])),
                ('Status', requestStatusLabels['${row['status']}'] ?? ''),
                ('Reason', '${row['reason'] ?? ''}'),
              ]),
              columns: <PlacesColumn>[
                PlacesColumn(
                  'Place',
                  (row) => twoLines(row['name'], row['address']),
                ),
                PlacesColumn('City', (row) => Text('${row['cityName'] ?? ''}')),
                PlacesColumn(
                  'Requested',
                  (row) => Text(timeAgo(row['requestedAt'])),
                ),
                PlacesColumn(
                  'Status',
                  (row) => Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      AbraStatusBadge(
                        label:
                            requestStatusLabels['${row['status']}'] ??
                            '${row['status']}',
                        tone: requestTone(row['status']),
                      ),
                      if (row['reason'] != null)
                        Text(
                          '${row['reason']}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: AbraColors.danger,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AbraSpacing.xl),
          Text('Places you can use', style: theme.textTheme.titleMedium),
          const SizedBox(height: AbraSpacing.sm),
          PortalFilterBar(
            searchWidth: 220,
            search: TextField(
              controller: _searchCtrl,
              decoration: portalSearchDecoration(
                hint: 'Search place or address',
                onClear: _searchCtrl.text.isEmpty
                    ? null
                    : () {
                        _searchPause?.cancel();
                        setState(() {
                          _searchCtrl.clear();
                          _search = '';
                          _placesPage = 1;
                        });
                      },
              ),
              onChanged: (text) {
                _searchPause?.cancel();
                _searchPause = Timer(
                  const Duration(milliseconds: 350),
                  () => mounted
                      ? setState(() {
                          _search = text.trim();
                          _placesPage = 1;
                        })
                      : null,
                );
              },
            ),
            filters: <PortalFilter>[
              PortalFilter(
                width: 200,
                child: DropdownButtonFormField<String>(
                  key: ValueKey('places-city-${_cityId ?? ''}'),
                  initialValue: _cityId ?? '',
                  isExpanded: true,
                  decoration: portalFilterDecoration(label: 'City'),
                  items: <DropdownMenuItem<String>>[
                    const DropdownMenuItem<String>(value: '', child: Text('All')),
                    for (final city in cities)
                      DropdownMenuItem<String>(
                        value: '${city['id']}',
                        child: Text('${city['name']}'),
                      ),
                  ],
                  onChanged: (value) => setState(() {
                    _cityId = (value ?? '').isEmpty ? null : value;
                    _placesPage = 1;
                  }),
                ),
              ),
            ],
            trailing: ViewToggle(
              asTable: _placesAsTable,
              onChanged: (value) => setState(
                () => _placesView = value ? AbraView.table : AbraView.list,
              ),
            ),
            onClear: hasPlacesFilters
                ? () {
                    _searchPause?.cancel();
                    setState(() {
                      _searchCtrl.clear();
                      _search = '';
                      _cityId = null;
                      _placesPage = 1;
                    });
                  }
                : null,
            chips: <PortalFilterChipData>[
              if (_search.isNotEmpty) PortalFilterChipData('Search', _search),
              if (_cityId != null)
                PortalFilterChipData('City', cityNames[_cityId!] ?? _cityId!),
            ],
          ),
          const SizedBox(height: PortalListLayout.gap),
          PlacesListBody(
            query: _placesQuery,
            emptyTitle: 'No places yet',
            emptyMessage: 'Ask Abra to add the places you need.',
            onPage: (page) => setState(() => _placesPage = page),
            builder: (rows) => PlacesTable(
              asTable: _placesAsTable,
              rows: rows,
              onOpen: (row) => showPlaceDetail(context, '${row['name']}', [
                ('City', cityNames['${row['cityId']}'] ?? ''),
                ('Address', '${row['address'] ?? ''}'),
                ('Landmark', '${row['landmark'] ?? ''}'),
                ('Used for', placeUseLabels['${row['usedFor']}'] ?? ''),
                ('Instructions', '${row['instructions'] ?? ''}'),
              ]),
              columns: <PlacesColumn>[
                PlacesColumn('Place', (row) => Text('${row['name'] ?? ''}')),
                PlacesColumn(
                  'City',
                  (row) => Text(cityNames['${row['cityId']}'] ?? '—'),
                ),
                PlacesColumn(
                  'Used for',
                  (row) => AbraStatusBadge(
                    label:
                        placeUseLabels['${row['usedFor']}'] ??
                        '${row['usedFor'] ?? ''}',
                    tone: AbraStatusTone.info,
                  ),
                ),
                PlacesColumn(
                  'Landmark',
                  (row) => Text('${row['landmark'] ?? ''}'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
