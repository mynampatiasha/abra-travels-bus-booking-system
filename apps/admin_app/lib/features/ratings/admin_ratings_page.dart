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
import '../../l10n/admin_strings.dart';
import '../../routing/admin_routes.dart';
import '../dashboard/dashboard_scope.dart';

class RatingsFilter {
  const RatingsFilter({
    this.from,
    this.to,
    this.stars,
    this.followUpStatus,
    this.scope,
  });

  final DateTime? from;
  final DateTime? to;
  final int? stars;
  final String? followUpStatus;

  /// The dashboard's filters, when "Customer rating" opened the page. Its days are [from] and [to].
  final DashboardScope? scope;

  RatingsFilter copyWith({
    DateTime? from,
    DateTime? to,
    int? stars,
    String? followUpStatus,
    bool clearDates = false,
    bool clearStars = false,
    bool clearFollowUpStatus = false,
  }) =>
      RatingsFilter(
        from: clearDates ? null : (from ?? this.from),
        to: clearDates ? null : (to ?? this.to),
        stars: clearStars ? null : (stars ?? this.stars),
        followUpStatus: clearFollowUpStatus
            ? null
            : (followUpStatus ?? this.followUpStatus),
        scope: scope,
      );

  @override
  bool operator ==(Object other) =>
      other is RatingsFilter &&
      other.from == from &&
      other.to == to &&
      other.stars == stars &&
      other.followUpStatus == followUpStatus &&
      other.scope == scope;

  @override
  int get hashCode => Object.hash(from, to, stars, followUpStatus, scope);
}

String _apiDate(DateTime dt) {
  final m = dt.month.toString().padLeft(2, '0');
  final d = dt.day.toString().padLeft(2, '0');
  return '${dt.year}-$m-$d';
}

Map<String, Object?> _adminRatingsQuery(RatingsFilter filter, {int page = 1}) =>
    <String, Object?>{
      'page': page,
      'pageSize': 50,
      ...?filter.scope?.listFilters,
      if (filter.from != null) 'from': _apiDate(filter.from!),
      if (filter.to != null) 'to': _apiDate(filter.to!),
      if (filter.stars != null) 'stars': filter.stars,
      if (filter.followUpStatus != null)
        'followUpStatus': filter.followUpStatus,
    };

final adminRatingsProvider = FutureProvider.autoDispose
    .family<AbraRatingsPageData, RatingsFilter>((ref, filter) async {
  final client = ref.watch(appDependenciesProvider).apiClient;
  final response = await client.get(
    'admin/ratings',
    query: _adminRatingsQuery(filter),
  );
  return AbraRatingsPageData.fromJson(
    Map<String, Object?>.from(response.data as Map),
  );
});

/// Admin customer ratings list, average summary, 5..1 breakdown, and follow-up actions.
class AdminRatingsPage extends ConsumerStatefulWidget {
  const AdminRatingsPage({this.scope, this.initialOpenId, super.key});

  final DashboardScope? scope;

  /// The PNR (or id) of one feedback to show at once.
  final String? initialOpenId;

  @override
  ConsumerState<AdminRatingsPage> createState() => _AdminRatingsPageState();
}

class _AdminRatingsPageState extends ConsumerState<AdminRatingsPage> {
  late RatingsFilter _filter = RatingsFilter(
    from: DateTime.tryParse(widget.scope?.from ?? ''),
    to: DateTime.tryParse(widget.scope?.to ?? ''),
    scope: widget.scope,
  );
  int _loadedPage = 1;
  bool _loadingMore = false;
  final List<AbraRatingItem> _extraItems = <AbraRatingItem>[];

  void _updateFilter(RatingsFilter next) {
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
        'admin/ratings',
        query: _adminRatingsQuery(_filter, page: nextPage),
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
  void didUpdateWidget(covariant AdminRatingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialOpenId != oldWidget.initialOpenId) _openAfterBuild(refresh: true);
  }

  /// Shows the feedback named in the address (a tapped notification), over the list.
  void _openAfterBuild({bool refresh = false}) {
    final open = widget.initialOpenId ?? '';
    if (open.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (refresh) ref.invalidate(adminRatingsProvider(_filter));
      unawaited(_open(open));
    });
  }

  Future<void> _open(String open) async {
    final client = ref.read(appDependenciesProvider).apiClient;
    final AbraRatingItem item;
    try {
      final response = await client.get('admin/ratings/${Uri.encodeComponent(open)}');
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
      showOperatorName: true,
      onMarkComplete: _markComplete,
    );
    // Back to the plain list, so tapping the same notification opens it again
    if (mounted && widget.initialOpenId == open) context.go(AdminRoutes.ratings);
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
        'admin/ratings/$id/complete',
        body: <String, Object?>{
          if (note != null && note.isNotEmpty) 'note': note,
        },
      );
    } on Object catch (err) {
      throw Exception(failureText(l10n, err));
    }
    if (!mounted) return;
    ref.invalidate(adminRatingsProvider(_filter));
    AbraToast.success(
      context,
      l10n.text(AdminStrings.ratingsFollowUpSaved),
    );
  }

  AbraRatingsLabels _labels(BuildContext context) {
    final l10n = AbraLocalizations.of(context);
    return AbraRatingsLabels(
      averageTitle: l10n.text(AdminStrings.ratingsAverageTitle),
      noRatingsYet: l10n.text(AdminStrings.ratingsNoRatings),
      ratingsCount: (count) => l10n.text(
        AdminStrings.ratingsCountLabel,
        <String, Object?>{'count': count},
      ),
      fromDate: l10n.text(AdminStrings.ratingsFromDate),
      toDate: l10n.text(AdminStrings.ratingsToDate),
      clearFilters: l10n.text(AdminStrings.ratingsClearFilters),
      emptyTitle: l10n.text(AdminStrings.ratingsEmptyTitle),
      emptyMessage: l10n.text(AdminStrings.ratingsEmptyMessage),
      viewAction: l10n.text(AdminStrings.ratingsView),
      markCompleteAction: l10n.text(AdminStrings.ratingsMarkComplete),
      followUpCompleted: l10n.text(AdminStrings.ratingsFollowUpCompleted),
      followUpPending: l10n.text(AdminStrings.ratingsFollowUpPending),
      followUpNotNeeded: l10n.text(AdminStrings.ratingsFollowUpNotNeeded),
      loadMoreAction: l10n.text(AdminStrings.ratingsLoadMore),
      followUpDialogTitle: l10n.text(AdminStrings.ratingsFollowUpDialogTitle),
      followUpNoteLabel: l10n.text(AdminStrings.ratingsFollowUpNoteLabel),
      confirmComplete: l10n.text(AdminStrings.ratingsFollowUpConfirm),
      cancel: l10n.text(AbraStrings.commonCancel),
      close: l10n.text(AbraStrings.commonClose),
      customerLabel: l10n.text(AdminStrings.ratingsCustomerLabel),
      pnrLabel: l10n.text(AdminStrings.ratingsPnrLabel),
      commentLabel: l10n.text(AdminStrings.ratingsCommentLabel),
      noteLabel: l10n.text(AdminStrings.ratingsNoteLabel),
      allStarsFilter: l10n.text(AdminStrings.listAll),
      tagLabels: {
        'CLEANLINESS': l10n.text(AdminStrings.ratingsTagCleanliness),
        'PUNCTUALITY': l10n.text(AdminStrings.ratingsTagPunctuality),
        'STAFF_BEHAVIOUR': l10n.text(AdminStrings.ratingsTagStaffBehaviour),
        'OVERALL_EXPERIENCE':
            l10n.text(AdminStrings.ratingsTagOverallExperience),
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AbraLocalizations.of(context);
    final access = ref.watch(accessProvider);
    final state = ref.watch(adminRatingsProvider(_filter));

    final heading = Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.text(AdminStrings.ratingsTitle),
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      l10n.text(AdminStrings.ratingsSubtitle),
                      style: Theme.of(context)
                          .textTheme
                          .bodyMedium
                          ?.copyWith(color: AbraColors.textSecondary),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: l10n.text(AdminStrings.listRefresh),
                onPressed: () => ref.invalidate(adminRatingsProvider(_filter)),
                icon: const Icon(Icons.refresh),
              ),
            ],
          );
    final scope = _filter.scope;
    final title = scope == null
        ? heading
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [heading, AbraFilterChips(chips: scope.chips(showDays: false))],
          );
    // The title scrolls with the board
    return state.when(
            loading: () => _below(title, const Center(child: CircularProgressIndicator())),
            error: (err, _) => _below(title, Center(
              child: Padding(
                padding: const EdgeInsets.all(AbraSpacing.lg),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(err.toString(), textAlign: TextAlign.center),
                    const SizedBox(height: AbraSpacing.sm),
                    ElevatedButton(
                      onPressed: () =>
                          ref.invalidate(adminRatingsProvider(_filter)),
                      child: Text(l10n.text(AbraStrings.commonRetry)),
                    ),
                  ],
                ),
              ),
            )),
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
                header: title,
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
                showOperatorName: true,
                onPickDateRange: _pickDateRange,
                onClearFilters: () => _updateFilter(const RatingsFilter()),
                onSelectStar: (star) => _updateFilter(
                  star == null
                      ? _filter.copyWith(clearStars: true)
                      : _filter.copyWith(stars: star),
                ),
                onSelectFollowUpStatus: (status) => _updateFilter(
                  status == null
                      ? _filter.copyWith(clearFollowUpStatus: true)
                      : _filter.copyWith(followUpStatus: status),
                ),
                onMarkComplete: _markComplete,
              );
            },
          );
  }

  /// The title with a loading or failure message under it, scrolling together.
  Widget _below(Widget title, Widget message) => ListView(
    padding: const EdgeInsets.all(AbraSpacing.md),
    children: [title, const SizedBox(height: AbraSpacing.xl), message],
  );
}
