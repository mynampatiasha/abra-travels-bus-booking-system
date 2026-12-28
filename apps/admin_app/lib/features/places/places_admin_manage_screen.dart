import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:shared_localization/shared_localization.dart';
import 'package:shared_models/shared_models.dart';
import 'package:shared_permissions/shared_permissions.dart';
import 'package:shared_theme/shared_theme.dart';
import 'package:shared_ui/shared_ui.dart';

import '../../app/providers.dart';
import '../../core/failure_text.dart';
import '../../l10n/admin_strings.dart';
import '../catalogue/catalogue_repository.dart';
import '../catalogue/pages/cities_page.dart';
import '../catalogue/widgets/catalogue_common.dart';
import '../catalogue/widgets/record_actions.dart';
import '../catalogue/widgets/resource_form.dart';
import '../catalogue/widgets/resource_page.dart';
import '../catalogue/widgets/server_import_dialog.dart';

// The admin "Cities and places" page (demo page `places`): three tabs, Places,
// Cities and Operator requests. Places and Cities use the catalogue lists;
// Operator requests are the place requests operators send from the client
// portal (`admin/place-requests`).

// ===== 1. MODELS =====

/// The tabs of the page, as the demo names them. `?tab=requests` opens the
/// third one (where a "Place request" notification leads).
enum PlacesTab { places, cities, requests }

/// What passengers do at a place, as the place form and the filter offer it.
const placeUses = <String, String>{
  'BOARDING': AdminStrings.placesUsedBoarding,
  'DROPPING': AdminStrings.placesUsedDropping,
  'BOTH': AdminStrings.placesUsedBoth,
};

/// The short words of the "Used for" badge.
const placeUseBadges = <String, String>{
  'BOARDING': AdminStrings.placesBadgeBoarding,
  'DROPPING': AdminStrings.placesBadgeDropping,
  'BOTH': AdminStrings.placesBadgeBoth,
};

/// How a place came into the list ("Added by").
const placeSources = <String, String>{
  'ADMIN': AdminStrings.placesSourceAdmin,
  'IMPORT': AdminStrings.placesSourceImport,
  'OPERATOR_REQUEST': AdminStrings.placesSourceRequest,
  'OPERATOR': AdminStrings.placesSourceOperator,
};

const placeRequestStatuses = <String, String>{
  'PENDING': AdminStrings.preqPending,
  'APPROVED': AdminStrings.preqApproved,
  'REJECTED': AdminStrings.preqRejected,
};

AbraStatusTone requestTone(String status) => switch (status) {
  'APPROVED' => AbraStatusTone.success,
  'REJECTED' => AbraStatusTone.danger,
  _ => AbraStatusTone.warning,
};

/// "5 min ago", "3 h ago", "2 days ago" as the demo shows when a request came.
String timeAgo(AbraLocalizations l10n, Object? iso, {DateTime? now}) {
  final at = DateTime.tryParse('${iso ?? ''}');
  if (at == null) return '';
  final minutes = (now ?? DateTime.now()).difference(at).inMinutes;
  if (minutes < 1) return l10n.text(AdminStrings.agoNow);
  if (minutes < 60) {
    return l10n.text(AdminStrings.agoMinutes, <String, Object?>{'n': minutes});
  }
  if (minutes < 24 * 60) {
    return l10n.text(AdminStrings.agoHours, <String, Object?>{
      'n': minutes ~/ 60,
    });
  }
  return l10n.text(AdminStrings.agoDays, <String, Object?>{
    'n': minutes ~/ (24 * 60),
  });
}

// ===== 2. STATE AND API =====

/// The numbers on the tabs: every place, every city, the requests waiting.
final placesTabCountsProvider = FutureProvider.autoDispose<Map<PlacesTab, int>>(
  (ref) async {
    // Reload together with the lists, after any change
    final repository = ref.watch(catalogueRepositoryProvider);
    final access = ref.watch(accessProvider);
    Future<int> total(String path) async =>
        (await repository.list(ResourceQuery(path, pageSize: 1))).total;
    final places = await total('locations');
    final cities = access.can(PermissionKeys.catalogueRead)
        ? await total('cities')
        : 0;
    final pending = access.can(PermissionKeys.catalogueRead)
        ? ((await repository.get(
                    'admin/place-requests/pending-count',
                  ))['pending']
                  as num? ??
              0)
        : 0;
    return <PlacesTab, int>{
      PlacesTab.places: places,
      PlacesTab.cities: cities,
      PlacesTab.requests: pending.toInt(),
    };
  },
);

// ===== 3. WIDGETS =====

/// The tab strip of the demo: underlined words with a grey count.
class PlacesTabStrip extends StatelessWidget {
  const PlacesTabStrip({
    required this.tabs,
    required this.current,
    required this.counts,
    required this.onSelect,
    super.key,
  });

  final List<PlacesTab> tabs;
  final PlacesTab current;
  final Map<PlacesTab, int>? counts;
  final ValueChanged<PlacesTab> onSelect;

  static const _labels = <PlacesTab, String>{
    PlacesTab.places: AdminStrings.placesTabPlaces,
    PlacesTab.cities: AdminStrings.placesTabCities,
    PlacesTab.requests: AdminStrings.placesTabRequests,
  };

  @override
  Widget build(BuildContext context) {
    final l10n = AbraLocalizations.of(context);
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AbraColors.border)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: <Widget>[
            for (final tab in tabs)
              Semantics(
                selected: tab == current,
                button: true,
                child: InkWell(
                  onTap: () => onSelect(tab),
                  child: Container(
                    height: 46,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AbraSpacing.lg,
                    ),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          color: tab == current
                              ? AbraColors.blue
                              : Colors.transparent,
                          width: 3,
                        ),
                      ),
                    ),
                    child: Row(
                      children: <Widget>[
                        Text(
                          l10n.text(_labels[tab]!),
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: tab == current
                                ? AbraColors.deepBlue
                                : AbraColors.textSecondary,
                            fontWeight: tab == current
                                ? FontWeight.w800
                                : FontWeight.w600,
                          ),
                        ),
                        if (counts?[tab] != null) ...<Widget>[
                          const SizedBox(width: AbraSpacing.sm),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 3,
                            ),
                            decoration: const BoxDecoration(
                              color: AbraColors.navyContainer,
                              borderRadius: BorderRadius.all(
                                Radius.circular(99),
                              ),
                            ),
                            child: Text(
                              '${counts![tab]}',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: AbraColors.navy,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A name with a smaller grey line under it (place and its address).
/// A long address is cut short, so that the next columns stay in view; the
/// whole of it is in the tooltip and under View.
Widget twoLineCell(Object? title, Object? subtitle) => ConstrainedBox(
  constraints: const BoxConstraints(maxWidth: 280),
  child: Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: <Widget>[
      Text(
        '${title ?? ''}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      if ('${subtitle ?? ''}'.isNotEmpty)
        Tooltip(
          message: '$subtitle',
          child: Text(
            '$subtitle',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12,
              color: AbraColors.textSecondary,
            ),
          ),
        ),
    ],
  ),
);

/// The Places tab: Search, City, Used for and Status; Place, City, Used for,
/// Added by, Trips using it, Status.
class PlacesListTab extends ConsumerWidget {
  const PlacesListTab({this.header, super.key});

  /// The tab strip above the list; it scrolls with the page.
  final Widget? header;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AbraLocalizations.of(context);
    final access = ref.watch(accessProvider);
    final repository = ref.read(catalogueRepositoryProvider);
    final canManage = access.can(PermissionKeys.routesUpdate);
    String label(Map<String, String> labels, Object? value) =>
        optionLabel(l10n, labels, value);

    return ResourcePage(
      scrollWholePage: true,
      header: header,
      path: 'locations',
      createLabelKey: AdminStrings.placesAdd,
      exportPath: access.can(PermissionKeys.catalogueExport)
          ? 'locations'
          : null,
      serverImport: access.can(PermissionKeys.catalogueManage)
          ? const ServerImport('locations', AdminStrings.impsWhatPlaces)
          : null,
      filters: const <FilterSpec>[
        SearchFilter('query', AdminStrings.listSearch),
        RefFilter('cityId', AdminStrings.fieldCity, 'cities', nameOf),
        ChoiceFilter('usedFor', AdminStrings.placesColUsedFor, placeUseBadges),
        ChoiceFilter(
          'active',
          AdminStrings.fieldStatus,
          CatalogueLabels.activeFilter,
        ),
      ],
      columns: <ColumnSpec>[
        ColumnSpec(
          AdminStrings.placesColPlace,
          (_, r) => twoLineCell(r['name'], r['address']),
          text: (r) => plainText(r['name']),
        ),
        ColumnSpec(
          AdminStrings.fieldCity,
          (_, r) => LookupName('cities', r['cityId'] as String?),
        ),
        ColumnSpec(
          AdminStrings.fieldLandmark,
          (_, r) => Text(plainText(r['landmark'])),
          text: (r) => plainText(r['landmark']),
        ),
        ColumnSpec(
          AdminStrings.placesColUsedFor,
          (_, r) => AbraStatusBadge(
            label: label(placeUseBadges, r['usedFor']),
            tone: AbraStatusTone.info,
          ),
          text: (r) => label(placeUses, r['usedFor']),
        ),
        ColumnSpec(
          AdminStrings.placesColAddedBy,
          (_, r) => Text(label(placeSources, r['source'])),
          text: (r) => label(placeSources, r['source']),
        ),
        ColumnSpec(
          AdminStrings.placesColTrips,
          (_, r) => Text('${r['tripsUsing'] ?? 0}'),
          isNumeric: true,
          text: (r) => '${r['tripsUsing'] ?? 0}',
        ),
        ColumnSpec(
          AdminStrings.fieldStatus,
          (_, r) => StatusBadge.active(isActive: r['isActive'] == true),
          text: (r) => l10n.text(
            r['isActive'] == true
                ? AdminStrings.statusActive
                : AdminStrings.statusInactive,
          ),
        ),
      ],
      onCreate: access.can(PermissionKeys.routesCreate)
          ? (context) => _showPlaceFormDialog(
              context,
              title: l10n.text(AdminStrings.placesAdd),
              initial: const <String, Object?>{'usedFor': 'BOTH'},
              onSubmit: (values) => repository.post('locations', values),
            )
          : null,
      rowActions: (record) => <RowAction>[
        viewAction(
          repository: repository,
          path: 'locations',
          titleOf: nameOf,
          linesOf: (l10n, r) => <DetailLine>[
            DetailLine(AdminStrings.placesColPlace, nameOf(r)),
            DetailLine(AdminStrings.fieldAddress, plainText(r['address'])),
            DetailLine(AdminStrings.fieldLandmark, plainText(r['landmark'])),
            DetailLine(
              AdminStrings.placesColUsedFor,
              optionLabel(l10n, placeUses, r['usedFor']),
            ),
            DetailLine(
              AdminStrings.placesColAddedBy,
              optionLabel(l10n, placeSources, r['source']),
            ),
            DetailLine(
              AdminStrings.fieldContactPhone,
              plainText(r['contactPhone']),
            ),
            DetailLine(
              AdminStrings.placesFieldInstructions,
              plainText(r['instructions']),
            ),
            DetailLine(
              AdminStrings.fieldStatus,
              l10n.text(
                r['isActive'] == true
                    ? AdminStrings.statusActive
                    : AdminStrings.statusInactive,
              ),
            ),
          ],
        ),
        if (canManage) ...<RowAction>[
          RowAction(
            AdminStrings.actionEdit,
            Icons.edit_outlined,
            (context, record) => _showPlaceFormDialog(
              context,
              title: l10n.text(AdminStrings.placesEdit),
              initial: record,
              isEdit: true,
              onSubmit: (values) =>
                  repository.put('locations/${record['id']}', values),
            ),
          ),
          activeToggleAction(ref, 'locations', record),
        ],
        if (access.can(PermissionKeys.catalogueDelete))
          deleteAction(
            repository: repository,
            path: 'locations',
            nameOf: nameOf,
          ),
      ],
    );
  }
}

/// The Operator requests tab: Search and Status; Requested place, City,
/// Operator, Requested, Status; Approve and Reject while pending.
class PlaceRequestsTab extends ConsumerWidget {
  const PlaceRequestsTab({this.header, this.initialStatus, super.key});

  /// The status the list opens with.
  final String? initialStatus;

  /// The tab strip above the list; it scrolls with the page.
  final Widget? header;

  static const path = 'admin/place-requests';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AbraLocalizations.of(context);
    final access = ref.watch(accessProvider);
    final repository = ref.read(catalogueRepositoryProvider);
    final canDecide = access.can(PermissionKeys.catalogueManage);

    /// Runs a decision and says what happened in the demo's words.
    Future<bool> decide(
      BuildContext context,
      Future<void> Function() action,
      String doneKey,
    ) async {
      final messenger = AbraToast.of(context);
      final container = ProviderScope.containerOf(context);
      try {
        await action();
      } on Object catch (error) {
        messenger.error(failureText(l10n, error));
        return false;
      }
      container
        ..invalidate(resourceListProvider)
        ..invalidate(placesTabCountsProvider)
        ..invalidate(navBadgeCountsProvider);
      messenger.success(l10n.text(doneKey));
      return false;
    }

    return ResourcePage(
      scrollWholePage: true,
      header: header,
      path: path,
      exportPath: access.can(PermissionKeys.catalogueExport) ? path : null,
      initialFilters: <String, String>{'status': ?initialStatus},
      emptyTitle: 'No requests',
      emptyMessage: 'Operators ask here when a stop is missing.',
      filters: const <FilterSpec>[
        SearchFilter('query', AdminStrings.listSearch),
        ChoiceFilter('status', AdminStrings.fieldStatus, placeRequestStatuses),
      ],
      columns: <ColumnSpec>[
        ColumnSpec(
          AdminStrings.preqColPlace,
          (_, r) => twoLineCell(r['name'], r['address']),
          text: (r) => plainText(r['name']),
        ),
        ColumnSpec(
          AdminStrings.fieldCity,
          (_, r) => Text(plainText(r['cityName'])),
          text: (r) => plainText(r['cityName']),
        ),
        ColumnSpec(
          AdminStrings.fieldOperator,
          (_, r) => Text(plainText(r['operatorName'])),
          text: (r) => plainText(r['operatorName']),
        ),
        ColumnSpec(
          AdminStrings.preqColRequested,
          (context, r) =>
              Text(timeAgo(AbraLocalizations.of(context), r['requestedAt'])),
          text: (r) => plainText(r['requestedAt']),
        ),
        ColumnSpec(
          AdminStrings.fieldStatus,
          (context, r) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              AbraStatusBadge(
                label: optionLabel(
                  AbraLocalizations.of(context),
                  placeRequestStatuses,
                  r['status'],
                ),
                tone: requestTone('${r['status']}'),
              ),
              if (r['reason'] != null)
                Text(
                  '${r['reason']}',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AbraColors.textSecondary,
                  ),
                ),
            ],
          ),
          text: (r) => optionLabel(l10n, placeRequestStatuses, r['status']),
        ),
      ],
      rowActions: (record) => <RowAction>[
        viewAction(
          repository: repository,
          path: path,
          titleOf: nameOf,
          linesOf: (l10n, r) => <DetailLine>[
            DetailLine(
              AdminStrings.fieldOperator,
              plainText(r['operatorName']),
            ),
            DetailLine(AdminStrings.fieldCity, plainText(r['cityName'])),
            DetailLine(AdminStrings.preqColPlace, nameOf(r)),
            DetailLine(AdminStrings.fieldAddress, plainText(r['address'])),
            DetailLine(AdminStrings.fieldLandmark, plainText(r['landmark'])),
            DetailLine(
              AdminStrings.fieldStatus,
              optionLabel(l10n, placeRequestStatuses, r['status']),
            ),
            if (r['reason'] != null)
              DetailLine(AdminStrings.fieldReason, plainText(r['reason'])),
          ],
        ),
        if (canDecide && record['status'] == 'PENDING') ...<RowAction>[
          RowAction(
            AdminStrings.preqApprove,
            Icons.check,
            (context, r) async {
              if (r['latitude'] == null) {
                final confirmed = await showAbraConfirmDialog(
                  context,
                  title: 'Approve without a map position?',
                  message:
                      'The live map cannot show "${nameOf(r)}" until it has '
                      'one. After approving, open Places, press Edit and set '
                      'the pin.',
                  confirmLabel: l10n.text(AdminStrings.preqApprove),
                );
                if (!confirmed || !context.mounted) return false;
              }
              return decide(
                context,
                () => repository.post('$path/${r['id']}/approve'),
                AdminStrings.preqApprovedDone,
              );
            },
          ),
          RowAction(AdminStrings.preqReject, Icons.close, (context, r) async {
            final container = ProviderScope.containerOf(context);
            final rejected = await showResourceForm(
              context,
              title: l10n.text(AdminStrings.preqRejectTitle),
              submitLabel: l10n.text(AdminStrings.preqReject),
              width: 440,
              fields: const <FieldSpec>[
                TextSpec(
                  'reason',
                  AdminStrings.preqReason,
                  isRequired: true,
                  maxLines: 3,
                ),
              ],
              onSubmit: (values) =>
                  repository.post('$path/${r['id']}/reject', values),
            );
            if (rejected) {
              container
                ..invalidate(placesTabCountsProvider)
                ..invalidate(navBadgeCountsProvider);
            }
            return rejected;
          }),
        ],
      ],
    );
  }
}

// ===== 4. THE SCREEN =====

/// Cities and places: Places, Cities and Operator requests, as in the demo.
class PlacesAdminManageScreen extends ConsumerStatefulWidget {
  const PlacesAdminManageScreen({this.waitingRequests = false, super.key});

  /// Opens on the requests waiting for an answer (the dashboard's "Place requests").
  final bool waitingRequests;

  @override
  ConsumerState<PlacesAdminManageScreen> createState() =>
      _PlacesAdminManageScreenState();
}

class _PlacesAdminManageScreenState
    extends ConsumerState<PlacesAdminManageScreen> {
  late PlacesTab? _tab = widget.waitingRequests ? PlacesTab.requests : null;

  @override
  Widget build(BuildContext context) {
    final access = ref.watch(accessProvider);
    final canSeeCatalogue = access.can(PermissionKeys.catalogueRead);
    final tabs = <PlacesTab>[
      PlacesTab.places,
      if (canSeeCatalogue) ...<PlacesTab>[PlacesTab.cities, PlacesTab.requests],
    ];
    final asked = GoRouterState.of(context).uri.queryParameters['tab'];
    final fromAddress = PlacesTab.values
        .where((tab) => tab.name == asked)
        .firstOrNull;
    final current =
        <PlacesTab?>[
          _tab,
          fromAddress,
        ].whereType<PlacesTab>().where(tabs.contains).firstOrNull ??
        tabs.first;
    final counts = ref.watch(placesTabCountsProvider).value;
    final isCompact = AbraBreakpoint.of(context) == AbraBreakpoint.phone;

    final strip = Padding(
      padding: EdgeInsets.fromLTRB(
        isCompact ? AbraSpacing.md : AbraSpacing.xl,
        AbraSpacing.md,
        isCompact ? AbraSpacing.md : AbraSpacing.xl,
        0,
      ),
      child: PlacesTabStrip(
        tabs: tabs,
        current: current,
        counts: counts,
        onSelect: (tab) => setState(() => _tab = tab),
      ),
    );

    return switch (current) {
      PlacesTab.places => PlacesListTab(header: strip),
      PlacesTab.cities => CitiesPage(header: strip),
      PlacesTab.requests => PlaceRequestsTab(
        header: strip,
        initialStatus: widget.waitingRequests ? 'PENDING' : null,
      ),
    };
  }
}

/// Provides the Google Places / Geocoding service (overridable in tests).
final placeSearchServiceProvider = Provider<PlaceSearchService>(
  (_) => createPlaceSearchService(),
);

/// Checks whether the Google Maps JS script loaded (overridable in tests).
final placeMapsReadyProvider = Provider<bool Function()>(
  (_) => () => googleMapsScriptReady,
);

Future<bool> _showPlaceFormDialog(
  BuildContext context, {
  required String title,
  required Future<void> Function(JsonMap values) onSubmit,
  JsonMap initial = const <String, Object?>{},
  bool isEdit = false,
}) async {
  final saved = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (context) => _PlaceFormDialog(
      title: title,
      initial: initial,
      isEdit: isEdit,
      onSubmit: onSubmit,
    ),
  );
  return saved ?? false;
}

class _PlaceFormDialog extends ConsumerStatefulWidget {
  const _PlaceFormDialog({
    required this.title,
    required this.initial,
    required this.isEdit,
    required this.onSubmit,
  });

  final String title;
  final JsonMap initial;
  final bool isEdit;
  final Future<void> Function(JsonMap values) onSubmit;

  @override
  ConsumerState<_PlaceFormDialog> createState() => _PlaceFormDialogState();
}

class _PlaceFormDialogState extends ConsumerState<_PlaceFormDialog> {
  static const LatLng _indiaCenter = LatLng(20.5937, 78.9629);

  final _formKey = GlobalKey<FormState>();
  final _searchCtrl = TextEditingController();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _addressCtrl;
  late final TextEditingController _landmarkCtrl;
  late final TextEditingController _latCtrl;
  late final TextEditingController _lngCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _instructionsCtrl;

  String? _cityId;
  late String _usedFor;
  List<JsonMap> _cities = const <JsonMap>[];
  bool _loadingCities = false;

  LatLng? _pin;
  GoogleMapController? _mapController;
  Timer? _searchDebounce;
  List<PlaceSuggestion> _suggestions = const <PlaceSuggestion>[];
  bool _searching = false;
  bool _placesUnavailable = false;
  bool _geocodingUnavailable = false;
  bool _reversing = false;
  bool _saving = false;
  String? _failure;

  @override
  void initState() {
    super.initState();
    final init = widget.initial;
    _nameCtrl = TextEditingController(text: _str(init['name']));
    _addressCtrl = TextEditingController(text: _str(init['address']));
    _landmarkCtrl = TextEditingController(text: _str(init['landmark']));
    _phoneCtrl = TextEditingController(text: _str(init['contactPhone']));
    _instructionsCtrl = TextEditingController(text: _str(init['instructions']));

    final initLat = _num(init['latitude']);
    final initLng = _num(init['longitude']);
    _latCtrl = TextEditingController(
      text: initLat != null ? initLat.toStringAsFixed(6) : _str(init['latitude']),
    );
    _lngCtrl = TextEditingController(
      text: initLng != null ? initLng.toStringAsFixed(6) : _str(init['longitude']),
    );
    if (initLat != null &&
        initLng != null &&
        initLat >= -90 &&
        initLat <= 90 &&
        initLng >= -180 &&
        initLng <= 180) {
      _pin = LatLng(initLat, initLng);
    }

    _cityId = init['cityId'] as String?;
    _usedFor = (init['usedFor'] as String?) ?? 'BOTH';

    if (!widget.isEdit) {
      unawaited(_loadCities());
    }
  }

  static String _str(Object? value) => value == null ? '' : '$value';

  static double? _num(Object? value) {
    if (value is num) return value.toDouble();
    if (value is String && value.trim().isNotEmpty) {
      return double.tryParse(value.trim());
    }
    return null;
  }

  Future<void> _loadCities() async {
    setState(() => _loadingCities = true);
    try {
      final page = await ref
          .read(catalogueRepositoryProvider)
          .list(const ResourceQuery('cities?active=true', pageSize: 100));
      if (!mounted) return;
      setState(() {
        _cities = page.items;
        _loadingCities = false;
      });
    } on Object {
      if (!mounted) return;
      setState(() => _loadingCities = false);
    }
  }

  String? get _selectedCityName {
    if (_cityId == null) return null;
    for (final city in _cities) {
      if (city['id'] == _cityId) {
        return nameOf(city);
      }
    }
    return null;
  }

  bool get _outsideIndia {
    final lat = double.tryParse(_latCtrl.text.trim());
    final lng = double.tryParse(_lngCtrl.text.trim());
    if (lat == null || lng == null) return false;
    if (lat < -90 || lat > 90 || lng < -180 || lng > 180) return false;
    return lat < 6 || lat > 37 || lng < 68 || lng > 98;
  }

  void _onSearchChanged(String query) {
    _searchDebounce?.cancel();
    final trimmed = query.trim();
    if (trimmed.length < 2) {
      setState(() {
        _suggestions = const <PlaceSuggestion>[];
        _searching = false;
      });
      return;
    }
    _searchDebounce = Timer(const Duration(milliseconds: 250), () {
      unawaited(_runAutocomplete(trimmed));
    });
  }

  Future<void> _runAutocomplete(String query) async {
    final service = ref.read(placeSearchServiceProvider);
    if (!service.isPlacesAvailable) {
      if (mounted) {
        setState(() {
          _placesUnavailable = true;
          _suggestions = const <PlaceSuggestion>[];
        });
      }
      return;
    }
    setState(() => _searching = true);
    try {
      final results = await service.autocomplete(
        query,
        cityBias: _selectedCityName,
      );
      if (!mounted) return;
      setState(() {
        _suggestions = results;
        _searching = false;
      });
    } on PlaceSearchUnavailableException {
      if (!mounted) return;
      setState(() {
        _placesUnavailable = true;
        _suggestions = const <PlaceSuggestion>[];
        _searching = false;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _suggestions = const <PlaceSuggestion>[];
        _searching = false;
      });
    }
  }

  Future<void> _selectSuggestion(PlaceSuggestion suggestion) async {
    final service = ref.read(placeSearchServiceProvider);
    setState(() {
      _searching = true;
      _suggestions = const <PlaceSuggestion>[];
    });
    try {
      final details = await service.getPlaceDetails(suggestion.placeId);
      if (!mounted) return;
      if (details != null) {
        if (_nameCtrl.text.trim().isEmpty && details.name.trim().isNotEmpty) {
          _nameCtrl.text = details.name.trim();
        }
        if (details.formattedAddress.trim().isNotEmpty) {
          _addressCtrl.text = details.formattedAddress.trim();
        }
        _searchCtrl.text = suggestion.description;
        _setPin(LatLng(details.latitude, details.longitude), moveCamera: true);
      }
    } on PlaceSearchUnavailableException {
      if (mounted) setState(() => _placesUnavailable = true);
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  void _setPin(LatLng pos, {bool moveCamera = false}) {
    setState(() {
      _pin = pos;
      _latCtrl.text = pos.latitude.toStringAsFixed(6);
      _lngCtrl.text = pos.longitude.toStringAsFixed(6);
    });
    if (moveCamera) {
      unawaited(_animateCamera(pos, zoom: 15));
    }
  }

  void _onLatLngTyped() {
    final lat = double.tryParse(_latCtrl.text.trim());
    final lng = double.tryParse(_lngCtrl.text.trim());
    if (lat != null &&
        lng != null &&
        lat >= -90 &&
        lat <= 90 &&
        lng >= -180 &&
        lng <= 180) {
      final pos = LatLng(lat, lng);
      setState(() => _pin = pos);
      unawaited(_animateCamera(pos, zoom: 15));
    } else {
      setState(() {});
    }
  }

  Future<void> _animateCamera(LatLng pos, {double zoom = 15}) async {
    try {
      await _mapController?.animateCamera(CameraUpdate.newLatLngZoom(pos, zoom));
    } catch (_) {}
  }

  Future<void> _useThisAddress() async {
    final pin = _pin;
    if (pin == null) return;
    final service = ref.read(placeSearchServiceProvider);
    if (!service.isGeocodingAvailable) {
      setState(() => _geocodingUnavailable = true);
      return;
    }
    setState(() => _reversing = true);
    try {
      final addr = await service.reverseGeocode(pin.latitude, pin.longitude);
      if (!mounted) return;
      if (addr != null && addr.trim().isNotEmpty) {
        _addressCtrl.text = addr.trim();
      }
    } on PlaceSearchUnavailableException {
      if (mounted) setState(() => _geocodingUnavailable = true);
    } finally {
      if (mounted) setState(() => _reversing = false);
    }
  }

  JsonMap _collect() {
    final isEdit = widget.isEdit;
    final body = <String, Object?>{};

    void putText(String key, TextEditingController ctrl, {bool clearable = false}) {
      final text = ctrl.text.trim();
      if (text.isNotEmpty) {
        body[key] = text;
      } else if (clearable && isEdit && widget.initial[key] != null) {
        body[key] = null;
      }
    }

    putText('name', _nameCtrl);
    if (!isEdit && _cityId != null && _cityId!.isNotEmpty) {
      body['cityId'] = _cityId;
    }
    putText('address', _addressCtrl);
    putText('landmark', _landmarkCtrl, clearable: true);
    body['usedFor'] = _usedFor;

    final lat = double.tryParse(_latCtrl.text.trim());
    if (lat != null) body['latitude'] = lat;
    final lng = double.tryParse(_lngCtrl.text.trim());
    if (lng != null) body['longitude'] = lng;

    putText('contactPhone', _phoneCtrl, clearable: true);
    putText('instructions', _instructionsCtrl, clearable: true);

    return body;
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final l10n = AbraLocalizations.of(context);
    if (!widget.isEdit &&
        (_latCtrl.text.trim().isEmpty || _lngCtrl.text.trim().isEmpty)) {
      final confirmed = await showAbraConfirmDialog(
        context,
        title: 'Save without the map position?',
        message:
            'Without it the live map cannot show this stop to the captain '
            'and the passengers.',
        confirmLabel: 'Save without it',
      );
      if (!confirmed || !mounted) return;
    }
    setState(() {
      _saving = true;
      _failure = null;
    });
    try {
      await widget.onSubmit(_collect());
      if (mounted) Navigator.of(context).pop(true);
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _failure = error is ResourceFormMessage
            ? error.message
            : failureText(l10n, error);
      });
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchCtrl.dispose();
    _nameCtrl.dispose();
    _addressCtrl.dispose();
    _landmarkCtrl.dispose();
    _latCtrl.dispose();
    _lngCtrl.dispose();
    _phoneCtrl.dispose();
    _instructionsCtrl.dispose();
    _mapController = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AbraLocalizations.of(context);
    final isPhone = AbraBreakpoint.of(context) == AbraBreakpoint.phone;
    final mapReady = ref.watch(placeMapsReadyProvider)();
    final searchService = ref.watch(placeSearchServiceProvider);
    final placesOk = mapReady && !_placesUnavailable && searchService.isPlacesAvailable;
    final geocodeOk = mapReady && !_geocodingUnavailable && searchService.isGeocodingAvailable;

    String? requiredText(String? v, String label) =>
        (v ?? '').trim().isEmpty ? '$label is required' : null;

    String? validateCoord(String? v, double min, double max, String label) {
      final t = (v ?? '').trim();
      if (t.isEmpty) return null;
      final n = double.tryParse(t);
      if (n == null || n < min || n > max) {
        return '$label must be between $min and $max';
      }
      return null;
    }

    final nameField = TextFormField(
      controller: _nameCtrl,
      enabled: !_saving,
      decoration: InputDecoration(labelText: '${l10n.text(AdminStrings.placesFieldName)} *'),
      validator: (v) => requiredText(v, l10n.text(AdminStrings.placesFieldName)),
    );

    final cityField = DropdownButtonFormField<String>(
      initialValue: _cityId,
      isExpanded: true,
      decoration: InputDecoration(labelText: '${l10n.text(AdminStrings.fieldCity)} *'),
      items: <DropdownMenuItem<String>>[
        for (final city in _cities)
          DropdownMenuItem<String>(
            value: city['id'] as String?,
            child: Text(nameOf(city)),
          ),
      ],
      validator: (v) =>
          (v == null || v.isEmpty) ? '${l10n.text(AdminStrings.fieldCity)} is required' : null,
      onChanged: _saving || _loadingCities
          ? null
          : (v) => setState(() => _cityId = v),
    );

    final latField = TextFormField(
      controller: _latCtrl,
      enabled: !_saving,
      keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
      decoration: InputDecoration(labelText: l10n.text(AdminStrings.fieldLatitude)),
      onChanged: (_) => _onLatLngTyped(),
      validator: (v) => validateCoord(v, -90, 90, l10n.text(AdminStrings.fieldLatitude)),
    );

    final lngField = TextFormField(
      controller: _lngCtrl,
      enabled: !_saving,
      keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
      decoration: InputDecoration(labelText: l10n.text(AdminStrings.fieldLongitude)),
      onChanged: (_) => _onLatLngTyped(),
      validator: (v) => validateCoord(v, -180, 180, l10n.text(AdminStrings.fieldLongitude)),
    );

    final landmarkField = TextFormField(
      controller: _landmarkCtrl,
      enabled: !_saving,
      decoration: InputDecoration(labelText: l10n.text(AdminStrings.fieldLandmark)),
    );

    final usedForField = DropdownButtonFormField<String>(
      initialValue: _usedFor,
      isExpanded: true,
      decoration: InputDecoration(labelText: l10n.text(AdminStrings.placesColUsedFor)),
      items: <DropdownMenuItem<String>>[
        for (final entry in placeUses.entries)
          DropdownMenuItem<String>(
            value: entry.key,
            child: Text(l10n.text(entry.value)),
          ),
      ],
      onChanged: _saving ? null : (v) => setState(() => _usedFor = v ?? 'BOTH'),
    );

    final phoneField = TextFormField(
      controller: _phoneCtrl,
      enabled: !_saving,
      keyboardType: TextInputType.phone,
      decoration: InputDecoration(labelText: l10n.text(AdminStrings.fieldContactPhone)),
    );

    Widget pair(Widget left, Widget right) => isPhone
        ? Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              left,
              const SizedBox(height: AbraSpacing.md),
              right,
            ],
          )
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(child: left),
              const SizedBox(width: AbraSpacing.md),
              Expanded(child: right),
            ],
          );

    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 760,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                if (!mapReady)
                  Container(
                    padding: const EdgeInsets.all(AbraSpacing.sm),
                    margin: const EdgeInsets.only(bottom: AbraSpacing.md),
                    decoration: const BoxDecoration(
                      color: AbraColors.lightBlue,
                      borderRadius: AbraRadius.small,
                    ),
                    child: const Text(
                      'Map search is not available',
                      style: TextStyle(fontSize: 12, color: AbraColors.blueDark),
                    ),
                  )
                else ...<Widget>[
                  TextField(
                    controller: _searchCtrl,
                    enabled: !_saving && placesOk,
                    onChanged: _onSearchChanged,
                    decoration: InputDecoration(
                      labelText: 'Search Google Maps',
                      hintText: placesOk
                          ? 'Search a bus stop, landmark, or address'
                          : 'Search is not available',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: _searching
                          ? const Padding(
                              padding: EdgeInsets.all(12),
                              child: SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              ),
                            )
                          : null,
                    ),
                  ),
                  if (!placesOk)
                    const Padding(
                      padding: EdgeInsets.only(top: 4),
                      child: Text(
                        'Place search is not available',
                        style: TextStyle(fontSize: 12, color: AbraColors.textSecondary),
                      ),
                    ),
                  if (_suggestions.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Material(
                        color: Colors.white,
                        shape: RoundedRectangleBorder(
                          side: const BorderSide(color: AbraColors.border),
                          borderRadius: AbraRadius.small,
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 180),
                          child: ListView.separated(
                            shrinkWrap: true,
                            itemCount: _suggestions.length,
                            separatorBuilder: (_, _) => const Divider(height: 1),
                            itemBuilder: (context, index) {
                              final s = _suggestions[index];
                              return ListTile(
                                dense: true,
                                leading: const Icon(Icons.place_outlined, size: 18),
                                title: Text(s.mainText ?? s.description),
                                subtitle: s.secondaryText != null
                                    ? Text(
                                        s.secondaryText!,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      )
                                    : null,
                                onTap: () => unawaited(_selectSuggestion(s)),
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(height: AbraSpacing.sm),
                  SizedBox(
                    height: 240,
                    child: ClipRRect(
                      borderRadius: AbraRadius.medium,
                      child: GoogleMap(
                        initialCameraPosition: CameraPosition(
                          target: _pin ?? _indiaCenter,
                          zoom: _pin != null ? 15 : 5,
                        ),
                        onMapCreated: (c) => _mapController = c,
                        onTap: (pos) => _setPin(pos),
                        markers: <Marker>{
                          if (_pin != null)
                            Marker(
                              markerId: const MarkerId('place_pin'),
                              position: _pin!,
                              draggable: true,
                              onDragEnd: (pos) => _setPin(pos),
                            ),
                        },
                        gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
                          Factory<OneSequenceGestureRecognizer>(
                            EagerGestureRecognizer.new,
                          ),
                        },
                      ),
                    ),
                  ),
                  if (_pin != null) ...<Widget>[
                    const SizedBox(height: AbraSpacing.xs),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: geocodeOk
                          ? OutlinedButton.icon(
                              onPressed: _reversing ? null : _useThisAddress,
                              icon: const Icon(Icons.my_location, size: 16),
                              label: Text(
                                _reversing ? 'Looking up address...' : 'Use this address',
                              ),
                            )
                          : const Text(
                              'Use this address is not available',
                              style: TextStyle(fontSize: 12, color: AbraColors.textSecondary),
                            ),
                    ),
                  ],
                  const SizedBox(height: AbraSpacing.md),
                ],
                if (widget.isEdit)
                  nameField
                else
                  pair(nameField, cityField),
                const SizedBox(height: AbraSpacing.md),
                TextFormField(
                  controller: _addressCtrl,
                  enabled: !_saving,
                  decoration: InputDecoration(
                    labelText: '${l10n.text(AdminStrings.fieldAddress)} *',
                  ),
                  validator: (v) =>
                      requiredText(v, l10n.text(AdminStrings.fieldAddress)),
                ),
                const SizedBox(height: AbraSpacing.md),
                pair(landmarkField, usedForField),
                const SizedBox(height: AbraSpacing.md),
                pair(latField, lngField),
                if (_outsideIndia)
                  const Padding(
                    padding: EdgeInsets.only(top: AbraSpacing.xs),
                    child: Text(
                      'Coordinates look outside India — double-check before saving.',
                      style: TextStyle(fontSize: 12, color: AbraColors.orangeDark),
                    ),
                  ),
                const SizedBox(height: AbraSpacing.md),
                phoneField,
                const SizedBox(height: AbraSpacing.md),
                TextFormField(
                  controller: _instructionsCtrl,
                  enabled: !_saving,
                  maxLines: 2,
                  decoration: InputDecoration(
                    labelText: l10n.text(AdminStrings.placesFieldInstructions),
                  ),
                ),
                if (_failure != null) ...<Widget>[
                  const SizedBox(height: AbraSpacing.md),
                  Text(
                    _failure!,
                    style: TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: Text(l10n.text(AbraStrings.commonCancel)),
        ),
        FilledButton(
          onPressed: _saving ? null : _submit,
          child: Text(l10n.text(AbraStrings.commonSave)),
        ),
      ],
    );
  }
}
