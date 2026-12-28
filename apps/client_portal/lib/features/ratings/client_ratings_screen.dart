import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_localization/shared_localization.dart';
import 'package:shared_permissions/shared_permissions.dart';
import 'package:shared_theme/shared_theme.dart';
import 'package:shared_ui/shared_ui.dart';

import '../../app/providers.dart';
import '../../core/failure_text.dart';
import '../../l10n/portal_strings.dart';
import '../../routing/portal_routes.dart';
import '../../shell/portal_sidebar_badges.dart' show portalSidebarBadgesProvider;
import '../dashboard/portal_dashboard_scope.dart';

class PortalRatingsFilter {
  const PortalRatingsFilter({
    this.from,
    this.to,
    this.stars,
    this.maxStars,
    this.followUpStatus,
    this.scope,
  });

  final DateTime? from;
  final DateTime? to;
  final int? stars;
  final int? maxStars;
  final String? followUpStatus;

  /// The dashboard's filters; its days are [from] and [to].
  final PortalDashboardScope? scope;

  PortalRatingsFilter copyWith({
    DateTime? from,
    DateTime? to,
    int? stars,
    int? maxStars,
    String? followUpStatus,
    bool clearStars = false,
    bool clearMaxStars = false,
    bool clearFollowUpStatus = false,
  }) =>
      PortalRatingsFilter(
        from: from ?? this.from,
        to: to ?? this.to,
        stars: clearStars ? null : (stars ?? this.stars),
        maxStars: clearMaxStars ? null : (maxStars ?? this.maxStars),
        followUpStatus: clearFollowUpStatus
            ? null
            : (followUpStatus ?? this.followUpStatus),
        scope: scope,
      );

  @override
  bool operator ==(Object other) =>
      other is PortalRatingsFilter &&
      other.from == from &&
      other.to == to &&
      other.stars == stars &&
      other.maxStars == maxStars &&
      other.followUpStatus == followUpStatus &&
      other.scope == scope;

  @override
  int get hashCode =>
      Object.hash(from, to, stars, maxStars, followUpStatus, scope);
}

String _apiDate(DateTime dt) {
  final m = dt.month.toString().padLeft(2, '0');
  final d = dt.day.toString().padLeft(2, '0');
  return '${dt.year}-$m-$d';
}

Map<String, Object?> _ratingsQuery(PortalRatingsFilter filter, {int page = 1}) =>
    <String, Object?>{
      'page': page,
      'pageSize': 50,
      ...?filter.scope?.listFilters,
      if (filter.from != null) 'from': _apiDate(filter.from!),
      if (filter.to != null) 'to': _apiDate(filter.to!),
      if (filter.stars != null) 'stars': filter.stars,
      if (filter.maxStars != null) 'maxStars': filter.maxStars,
      if (filter.followUpStatus != null)
        'followUpStatus': filter.followUpStatus,
    };

final clientRatingsProvider = FutureProvider.autoDispose
    .family<AbraRatingsPageData, PortalRatingsFilter>((ref, filter) async {
  final client = ref.watch(appDependenciesProvider).apiClient;
  final response = await client.get(
    'client/ratings',
    query: _ratingsQuery(filter),
  );
  return AbraRatingsPageData.fromJson(
    Map<String, Object?>.from(response.data as Map),
  );
});

/// Operator portal ratings page (tenant-isolated by the backend).
class ClientRatingsScreen extends ConsumerStatefulWidget {
  const ClientRatingsScreen({
    this.scope,
    this.initialOpenId,
    this.initialMaxStars,
    this.initialFollowUpStatus,
    super.key,
  });

  /// The dashboard's filters, when one of its cards opened the page.
  final PortalDashboardScope? scope;

  /// The PNR (or id) of one feedback to show at once.
  final String? initialOpenId;
  final int? initialMaxStars;
  final String? initialFollowUpStatus;

  @override
  ConsumerState<ClientRatingsScreen> createState() =>
      _ClientRatingsScreenState();
}

class _ClientRatingsScreenState extends ConsumerState<ClientRatingsScreen> {
  late PortalRatingsFilter _filter = PortalRatingsFilter(
    from: DateTime.tryParse(widget.scope?.from ?? ''),
    to: DateTime.tryParse(widget.scope?.to ?? ''),
    maxStars: widget.initialMaxStars,
    followUpStatus: widget.initialFollowUpStatus,
    scope: widget.scope,
  );
  int _loadedPage = 1;
  bool _loadingMore = false;
  final List<AbraRatingItem> _extraItems = <AbraRatingItem>[];

  void _updateFilter(PortalRatingsFilter next) {
    setState(() {
      _filter = next;
      _loadedPage = 1;
      _extraItems.clear();
      _loadingMore = false;
    });
  }

  Future<void> _loadMore() async {
    if (_loadingMore) return;
    setState(() => _loadingMore = true);
    try {
      final client = ref.read(appDependenciesProvider).apiClient;
      final nextPage = _loadedPage + 1;
      final response = await client.get(
        'client/ratings',
        query: _ratingsQuery(_filter, page: nextPage),
      );
      final pageData = AbraRatingsPageData.fromJson(
        Map<String, Object?>.from(response.data as Map),
      );
      if (!mounted) return;
      setState(() {
        _loadedPage = nextPage;
        _extraItems.addAll(pageData.items);
        _loadingMore = false;
      });
    } on Object catch (err) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
      AbraToast.error(
        context,
        failureText(AbraLocalizations.of(context), err),
      );
    }
  }

  @override
  void initState() {
    super.initState();
    _openAfterBuild();
  }

  @override
  void didUpdateWidget(covariant ClientRatingsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialOpenId != oldWidget.initialOpenId) _openAfterBuild(refresh: true);
  }

  /// Shows the feedback named in the address (a tapped notification), over the list.
  void _openAfterBuild({bool refresh = false}) {
    final open = widget.initialOpenId ?? '';
    if (open.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (refresh) ref.invalidate(clientRatingsProvider(_filter));
      unawaited(_open(open));
    });
  }

  Future<void> _open(String open) async {
    final client = ref.read(appDependenciesProvider).apiClient;
    final AbraRatingItem item;
    try {
      final response = await client.get('client/ratings/${Uri.encodeComponent(open)}');
      item = AbraRatingItem.fromJson(Map<String, Object?>.from(response.data as Map));
    } on Object {
      if (!mounted) return;
      AbraToast.error(context, AbraLocalizations.of(context).text(AbraStrings.stateNotFoundTitle));
      return;
    }
    if (!mounted) return;
    await showAbraRating(
      context,
      item: item,
      labels: _labels(context),
      canManage: ref.read(accessProvider).can(PermissionKeys.ratingsManage),
      onMarkComplete: _markComplete,
    );
    // Back to the plain list, so tapping the same notification opens it again
    if (mounted && widget.initialOpenId == open) context.go(PortalRoutes.ratings);
  }

  Future<void> _pickDateRange() async {
    final now = DateTime.now();
    final picked = await showAbraDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 2),
      lastDate: DateTime(now.year + 1),
      initialDateRange: _filter.from != null && _filter.to != null
          ? DateTimeRange(start: _filter.from!, end: _filter.to!)
          : null,
    );
    if (picked != null && mounted) {
      setState(() {
        _filter = _filter.copyWith(from: picked.start, to: picked.end);
      });
    }
  }

  Future<void> _markComplete(String id, String? note) async {
    final client = ref.read(appDependenciesProvider).apiClient;
    final l10n = AbraLocalizations.of(context);
    try {
      await client.patch(
        'client/ratings/$id/complete',
        body: <String, Object?>{
          if (note != null && note.isNotEmpty) 'note': note,
        },
      );
    } on Object catch (err) {
      throw Exception(failureText(l10n, err));
    }
    if (!mounted) return;
    ref.invalidate(clientRatingsProvider(_filter));
    ref.invalidate(portalSidebarBadgesProvider);
    AbraToast.success(
      context,
      l10n.text(
        PortalStrings.ratingsFollowUpSaved,
      ),
    );
  }

  AbraRatingsLabels _labels(BuildContext context) {
    final l10n = AbraLocalizations.of(context);
    return AbraRatingsLabels(
      averageTitle: l10n.text(PortalStrings.ratingsAverageTitle),
      noRatingsYet: l10n.text(PortalStrings.ratingsNoRatings),
      ratingsCount: (count) => l10n.text(
        PortalStrings.ratingsCountLabel,
        <String, Object?>{'count': count},
      ),
      fromDate: l10n.text(PortalStrings.ratingsFromDate),
      toDate: l10n.text(PortalStrings.ratingsToDate),
      clearFilters: l10n.text(PortalStrings.ratingsClearFilters),
      emptyTitle: l10n.text(PortalStrings.ratingsEmptyTitle),
      emptyMessage: l10n.text(PortalStrings.ratingsEmptyMessage),
      viewAction: l10n.text(PortalStrings.ratingsView),
      markCompleteAction: l10n.text(PortalStrings.ratingsMarkComplete),
      followUpCompleted: l10n.text(PortalStrings.ratingsFollowUpCompleted),
      followUpPending: l10n.text(PortalStrings.ratingsFollowUpPending),
      followUpNotNeeded: l10n.text(PortalStrings.ratingsFollowUpNotNeeded),
      loadMoreAction: l10n.text(PortalStrings.ratingsLoadMore),
      followUpDialogTitle: l10n.text(PortalStrings.ratingsFollowUpDialogTitle),
      followUpNoteLabel: l10n.text(PortalStrings.ratingsFollowUpNoteLabel),
      confirmComplete: l10n.text(PortalStrings.ratingsFollowUpConfirm),
      cancel: l10n.text(AbraStrings.commonCancel),
      close: l10n.text(AbraStrings.commonClose),
      customerLabel: l10n.text(PortalStrings.ratingsCustomerLabel),
      pnrLabel: l10n.text(PortalStrings.ratingsPnrLabel),
      commentLabel: l10n.text(PortalStrings.ratingsCommentLabel),
      noteLabel: l10n.text(PortalStrings.ratingsNoteLabel),
      allStarsFilter: l10n.text(PortalStrings.campaignsTabAll),
      tagLabels: {
        'CLEANLINESS': l10n.text(PortalStrings.ratingsTagCleanliness),
        'PUNCTUALITY': l10n.text(PortalStrings.ratingsTagPunctuality),
        'STAFF_BEHAVIOUR': l10n.text(PortalStrings.ratingsTagStaffBehaviour),
        'OVERALL_EXPERIENCE':
            l10n.text(PortalStrings.ratingsTagOverallExperience),
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AbraLocalizations.of(context);
    final access = ref.watch(accessProvider);
    final state = ref.watch(clientRatingsProvider(_filter));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AbraSpacing.md,
            AbraSpacing.md,
            AbraSpacing.md,
            0,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.text(PortalStrings.ratingsTitle),
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      l10n.text(PortalStrings.ratingsSubtitle),
                      style: Theme.of(context)
                          .textTheme
                          .bodyMedium
                          ?.copyWith(color: AbraColors.textSecondary),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: l10n.text(AbraStrings.commonRetry),
                onPressed: () =>
                    ref.invalidate(clientRatingsProvider(_filter)),
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
        ),
        if (_filter.scope case final scope?)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AbraSpacing.md),
            child: AbraFilterChips(
              chips: <AbraFilterChipData>[
                for (final chip in scope.chips(showDays: false)) AbraFilterChipData(chip.label, chip.value),
              ],
            ),
          ),
        Expanded(
          child: state.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (err, _) => Center(
              child: Padding(
                padding: const EdgeInsets.all(AbraSpacing.lg),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(err.toString(), textAlign: TextAlign.center),
                    const SizedBox(height: AbraSpacing.sm),
                    ElevatedButton(
                      onPressed: () =>
                          ref.invalidate(clientRatingsProvider(_filter)),
                      child: Text(l10n.text(AbraStrings.commonRetry)),
                    ),
                  ],
                ),
              ),
            ),
            data: (data) {
              final allItems = _extraItems.isEmpty
                  ? data.items
                  : <AbraRatingItem>[...data.items, ..._extraItems];
              final merged = AbraRatingsPageData(
                summary: data.summary,
                items: allItems,
                total: data.total,
              );
              return AbraRatingsBoard(
                data: merged,
                labels: _labels(context),
                canManage: access.can(PermissionKeys.ratingsManage),
                fromDate: _filter.from,
                toDate: _filter.to,
                selectedStar: _filter.stars,
                selectedFollowUpStatus: _filter.followUpStatus,
                hasMore: allItems.length < data.total,
                loadingMore: _loadingMore,
                onLoadMore: _loadMore,
                onPickDateRange: _pickDateRange,
                onClearFilters: () =>
                    _updateFilter(const PortalRatingsFilter()),
                onSelectStar: (star) => _updateFilter(
                  star == null
                      ? _filter.copyWith(clearStars: true)
                      : _filter.copyWith(stars: star, clearMaxStars: true),
                ),
                onSelectFollowUpStatus: (status) => _updateFilter(
                  status == null
                      ? _filter.copyWith(clearFollowUpStatus: true)
                      : _filter.copyWith(followUpStatus: status),
                ),
                onMarkComplete: _markComplete,
              );
            },
          ),
        ),
      ],
    );
  }
}
