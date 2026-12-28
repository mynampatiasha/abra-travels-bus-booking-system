import 'package:flutter/material.dart';
import 'package:shared_theme/shared_theme.dart';

/// Labels passed into [AbraRatingsBoard] so each app uses its own l10n catalogue.
class AbraRatingsLabels {
  const AbraRatingsLabels({
    required this.averageTitle,
    required this.noRatingsYet,
    required this.ratingsCount,
    required this.fromDate,
    required this.toDate,
    required this.clearFilters,
    required this.emptyTitle,
    required this.emptyMessage,
    required this.viewAction,
    required this.markCompleteAction,
    required this.followUpCompleted,
    required this.followUpPending,
    this.followUpNotNeeded = 'No follow-up needed',
    this.loadMoreAction = 'Load more',
    required this.followUpDialogTitle,
    required this.followUpNoteLabel,
    required this.confirmComplete,
    required this.cancel,
    required this.close,
    required this.customerLabel,
    required this.pnrLabel,
    required this.commentLabel,
    required this.noteLabel,
    required this.allStarsFilter,
    required this.tagLabels,
  });

  final String averageTitle;
  final String noRatingsYet;
  final String Function(int count) ratingsCount;
  final String fromDate;
  final String toDate;
  final String clearFilters;
  final String emptyTitle;
  final String emptyMessage;
  final String viewAction;
  final String markCompleteAction;
  final String followUpCompleted;
  final String followUpPending;
  final String followUpNotNeeded;
  final String loadMoreAction;
  final String followUpDialogTitle;
  final String followUpNoteLabel;
  final String confirmComplete;
  final String cancel;
  final String close;
  final String customerLabel;
  final String pnrLabel;
  final String commentLabel;
  final String noteLabel;
  final String allStarsFilter;
  final Map<String, String> tagLabels;
}

class AbraRatingItem {
  const AbraRatingItem({
    required this.id,
    required this.bookingId,
    required this.pnr,
    required this.operatorName,
    required this.routeName,
    this.tripDepartureAt,
    required this.customerName,
    required this.customerPhone,
    required this.stars,
    required this.tags,
    this.comment,
    required this.followUpStatus,
    this.followUpNote,
    this.followUpCompletedAt,
    required this.createdAt,
  });

  factory AbraRatingItem.fromJson(Map<String, Object?> json) => AbraRatingItem(
        id: '${json['id'] ?? ''}',
        bookingId: '${json['bookingId'] ?? ''}',
        pnr: '${json['pnr'] ?? ''}',
        operatorName: '${json['operatorName'] ?? ''}',
        routeName: '${json['routeName'] ?? ''}',
        tripDepartureAt: DateTime.tryParse('${json['tripDepartureAt'] ?? ''}'),
        customerName: '${json['customerName'] ?? ''}',
        customerPhone: '${json['customerPhone'] ?? ''}',
        stars: (json['stars'] as num?)?.toInt() ?? 0,
        tags: ((json['tags'] as List?) ?? const <Object?>[])
            .map((e) => '$e')
            .toList(growable: false),
        comment: json['comment'] as String?,
        followUpStatus: '${json['followUpStatus'] ?? 'PENDING'}',
        followUpNote: json['followUpNote'] as String?,
        followUpCompletedAt:
            DateTime.tryParse('${json['followUpCompletedAt'] ?? ''}'),
        createdAt:
            DateTime.tryParse('${json['createdAt'] ?? ''}') ?? DateTime.now(),
      );

  final String id;
  final String bookingId;
  final String pnr;
  final String operatorName;
  final String routeName;
  final DateTime? tripDepartureAt;
  final String customerName;
  final String customerPhone;
  final int stars;
  final List<String> tags;
  final String? comment;
  final String followUpStatus;
  final String? followUpNote;
  final DateTime? followUpCompletedAt;
  final DateTime createdAt;

  bool get isCompleted => followUpStatus == 'COMPLETED';
  bool get isPending => followUpStatus == 'PENDING';
  bool get isNoFollowUpNeeded => followUpStatus == 'NO_FOLLOW_UP_NEEDED';
}

class AbraRatingsSummary {
  const AbraRatingsSummary({
    required this.average,
    required this.total,
    required this.breakdown,
  });

  factory AbraRatingsSummary.fromJson(Map<String, Object?> json) {
    final rawBreakdown = json['breakdown'];
    final map = <int, int>{5: 0, 4: 0, 3: 0, 2: 0, 1: 0};
    if (rawBreakdown is Map) {
      for (var s = 5; s >= 1; s--) {
        map[s] = (rawBreakdown['$s'] as num?)?.toInt() ?? 0;
      }
    }
    return AbraRatingsSummary(
      average: (json['average'] as num?)?.toDouble(),
      total: (json['total'] as num?)?.toInt() ?? 0,
      breakdown: map,
    );
  }

  final double? average;
  final int total;
  final Map<int, int> breakdown;
}

class AbraRatingsPageData {
  const AbraRatingsPageData({
    required this.summary,
    required this.items,
    required this.total,
  });

  factory AbraRatingsPageData.fromJson(Map<String, Object?> json) {
    final rawSummary = json['summary'];
    final rawItems = (json['items'] as List?) ?? const <Object?>[];
    return AbraRatingsPageData(
      summary: rawSummary is Map
          ? AbraRatingsSummary.fromJson(Map<String, Object?>.from(rawSummary))
          : const AbraRatingsSummary(
              average: null,
              total: 0,
              breakdown: {5: 0, 4: 0, 3: 0, 2: 0, 1: 0},
            ),
      items: rawItems
          .whereType<Map<Object?, Object?>>()
          .map((e) => AbraRatingItem.fromJson(Map<String, Object?>.from(e)))
          .toList(growable: false),
      total: (json['total'] as num?)?.toInt() ?? 0,
    );
  }

  final AbraRatingsSummary summary;
  final List<AbraRatingItem> items;
  final int total;
}

/// Shows one review, with "Mark complete" for people who may; ends when it is closed.
Future<void> showAbraRating(
  BuildContext context, {
  required AbraRatingItem item,
  required AbraRatingsLabels labels,
  required bool canManage,
  required Future<void> Function(String ratingId, String? note) onMarkComplete,
  bool showOperatorName = false,
}) => AbraRatingsBoard._showReviewDialog(
  context,
  item,
  labels: labels,
  canManage: canManage,
  onMarkComplete: onMarkComplete,
  showOperatorName: showOperatorName,
);

/// Shared ratings view for admin app and operator portal:
/// average out of 5 with stars, 5..1 star breakdown, date filter, and review rows
/// with `View` and `Mark complete`.
class AbraRatingsBoard extends StatelessWidget {
  const AbraRatingsBoard({
    super.key,
    required this.data,
    required this.labels,
    required this.canManage,
    required this.fromDate,
    required this.toDate,
    required this.selectedStar,
    this.selectedFollowUpStatus,
    required this.onPickDateRange,
    required this.onClearFilters,
    required this.onSelectStar,
    this.onSelectFollowUpStatus,
    required this.onMarkComplete,
    this.hasMore = false,
    this.loadingMore = false,
    this.onLoadMore,
    this.showOperatorName = false,
    this.header,
  });

  /// A page title above the board; it scrolls away with it.
  final Widget? header;

  final AbraRatingsPageData data;
  final AbraRatingsLabels labels;
  final bool canManage;
  final DateTime? fromDate;
  final DateTime? toDate;
  final int? selectedStar;
  final String? selectedFollowUpStatus;
  final Future<void> Function() onPickDateRange;
  final VoidCallback onClearFilters;
  final ValueChanged<int?> onSelectStar;
  final ValueChanged<String?>? onSelectFollowUpStatus;
  final Future<void> Function(String ratingId, String? note) onMarkComplete;
  final bool hasMore;
  final bool loadingMore;
  final VoidCallback? onLoadMore;
  final bool showOperatorName;

  static String _formatDateTime(DateTime dt) {
    final local = dt.toLocal();
    const months = [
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
    final h = local.hour.toString().padLeft(2, '0');
    final m = local.minute.toString().padLeft(2, '0');
    return '${local.day} ${months[local.month - 1]} ${local.year}, $h:$m';
  }

  static String _shortDate(DateTime dt) {
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '${dt.year}-$m-$d';
  }

  static Future<void> _showReviewDialog(
    BuildContext context,
    AbraRatingItem item, {
    required AbraRatingsLabels labels,
    required bool canManage,
    required Future<void> Function(String ratingId, String? note) onMarkComplete,
    required bool showOperatorName,
  }) async {
    final complete = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(item.routeName),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  _StarStrip(stars: item.stars),
                  const SizedBox(width: AbraSpacing.sm),
                  Text('${item.stars} / 5'),
                ],
              ),
              const SizedBox(height: AbraSpacing.sm),
              Text(
                _formatDateTime(item.tripDepartureAt ?? item.createdAt),
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: AbraColors.textSecondary),
              ),
              const SizedBox(height: AbraSpacing.sm),
              if (showOperatorName && item.operatorName.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(item.operatorName),
                ),
              Text(
                '${labels.customerLabel}: ${item.customerName}'
                '${item.customerPhone.isNotEmpty ? ' (${item.customerPhone})' : ''}',
              ),
              Text('${labels.pnrLabel}: ${item.pnr}'),
              if (item.tags.isNotEmpty) ...[
                const SizedBox(height: AbraSpacing.sm),
                Wrap(
                  spacing: AbraSpacing.xs,
                  runSpacing: AbraSpacing.xs,
                  children: [
                    for (final tag in item.tags)
                      Chip(
                        label: Text(labels.tagLabels[tag] ?? tag),
                        visualDensity: VisualDensity.compact,
                      ),
                  ],
                ),
              ],
              if (item.comment != null && item.comment!.trim().isNotEmpty) ...[
                const SizedBox(height: AbraSpacing.sm),
                Text(
                  labels.commentLabel,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(item.comment!),
              ],
              if (item.followUpNote != null &&
                  item.followUpNote!.trim().isNotEmpty) ...[
                const SizedBox(height: AbraSpacing.sm),
                Text(
                  labels.noteLabel,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(item.followUpNote!),
              ],
            ],
          ),
        ),
        actions: [
          if (canManage && item.isPending)
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(labels.markCompleteAction),
            ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(labels.close),
          ),
        ],
      ),
    );
    if (complete == true && context.mounted) {
      await _showCompleteDialog(context, item, labels, onMarkComplete);
    }
  }

  static Future<void> _showCompleteDialog(
    BuildContext context,
    AbraRatingItem item,
    AbraRatingsLabels labels,
    Future<void> Function(String ratingId, String? note) onMarkComplete,
  ) async {
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _CompleteFollowUpDialog(
        labels: labels,
        onSubmit: (note) => onMarkComplete(item.id, note),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final summary = data.summary;
    final hasFilter =
        fromDate != null ||
        toDate != null ||
        selectedStar != null ||
        selectedFollowUpStatus != null;
    final dateText = (fromDate != null && toDate != null)
        ? '${_shortDate(fromDate!)} → ${_shortDate(toDate!)}'
        : '${labels.fromDate} – ${labels.toDate}';

    return ListView(
      padding: const EdgeInsets.all(AbraSpacing.md),
      children: [
        ?header,
        Card(
          child: Padding(
            padding: const EdgeInsets.all(AbraSpacing.md),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final narrow = constraints.maxWidth < 560;
                final averageBlock = _AverageBlock(
                  summary: summary,
                  labels: labels,
                );
                final breakdownBlock = _BreakdownBlock(
                  summary: summary,
                  selectedStar: selectedStar,
                  onSelectStar: onSelectStar,
                );
                if (narrow) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      averageBlock,
                      const SizedBox(height: AbraSpacing.md),
                      breakdownBlock,
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(flex: 2, child: averageBlock),
                    const SizedBox(width: AbraSpacing.lg),
                    Expanded(flex: 3, child: breakdownBlock),
                  ],
                );
              },
            ),
          ),
        ),
        const SizedBox(height: AbraSpacing.md),
        Wrap(
          spacing: AbraSpacing.sm,
          runSpacing: AbraSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: OutlinedButton.icon(
                key: const Key('ratings-date-filter'),
                onPressed: onPickDateRange,
                icon: const Icon(Icons.date_range_outlined, size: 18),
                label: Text(dateText),
              ),
            ),
            if (selectedStar != null)
              ChoiceChip(
                selected: true,
                label: Text('$selectedStar ★'),
                onSelected: (_) => onSelectStar(null),
              ),
            if (onSelectFollowUpStatus != null) ...[
              for (final opt in <({String? value, String label})>[
                (value: null, label: labels.allStarsFilter),
                (value: 'PENDING', label: labels.followUpPending),
                (value: 'COMPLETED', label: labels.followUpCompleted),
                (value: 'NO_FOLLOW_UP_NEEDED', label: labels.followUpNotNeeded),
              ])
                ChoiceChip(
                  key: Key('ratings-followup-${opt.value ?? 'ALL'}'),
                  selected: selectedFollowUpStatus == opt.value,
                  label: Text(opt.label),
                  onSelected: (_) => onSelectFollowUpStatus!(opt.value),
                ),
            ],
            if (hasFilter)
              TextButton(
                key: const Key('ratings-clear-filters'),
                onPressed: onClearFilters,
                child: Text(labels.clearFilters),
              ),
          ],
        ),
        const SizedBox(height: AbraSpacing.md),
        if (data.items.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(AbraSpacing.xl),
              child: Column(
                children: [
                  const Icon(
                    Icons.star_outline_rounded,
                    size: 48,
                    color: AbraColors.textSecondary,
                  ),
                  const SizedBox(height: AbraSpacing.sm),
                  Text(
                    labels.emptyTitle,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: AbraSpacing.xs),
                  Text(
                    labels.emptyMessage,
                    textAlign: TextAlign.center,
                    style: Theme.of(context)
                        .textTheme
                        .bodyMedium
                        ?.copyWith(color: AbraColors.textSecondary),
                  ),
                ],
              ),
            ),
          )
        else
          for (final item in data.items)
            Padding(
              padding: const EdgeInsets.only(bottom: AbraSpacing.sm),
              child: Card(
                key: Key('rating-row-${item.id}'),
                child: Padding(
                  padding: const EdgeInsets.all(AbraSpacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              item.routeName,
                              style: Theme.of(context)
                                  .textTheme
                                  .titleSmall
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                          ),
                          _StarStrip(stars: item.stars),
                        ],
                      ),
                      const SizedBox(height: AbraSpacing.xs),
                      Wrap(
                        spacing: AbraSpacing.md,
                        runSpacing: AbraSpacing.xs,
                        children: [
                          Text(
                            _formatDateTime(
                              item.tripDepartureAt ?? item.createdAt,
                            ),
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: AbraColors.textSecondary),
                          ),
                          if (showOperatorName && item.operatorName.isNotEmpty)
                            Text(
                              item.operatorName,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: AbraColors.textSecondary),
                            ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: item.isCompleted
                                  ? AbraColors.teal.withValues(alpha: 0.12)
                                  : item.isNoFollowUpNeeded
                                  ? AbraColors.textSecondary.withValues(
                                      alpha: 0.10,
                                    )
                                  : AbraColors.orangeContainer,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              item.isCompleted
                                  ? labels.followUpCompleted
                                  : item.isNoFollowUpNeeded
                                  ? labels.followUpNotNeeded
                                  : labels.followUpPending,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: item.isCompleted
                                    ? AbraColors.tealDark
                                    : item.isNoFollowUpNeeded
                                    ? AbraColors.textSecondary
                                    : AbraColors.orangeDark,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (item.tags.isNotEmpty) ...[
                        const SizedBox(height: AbraSpacing.sm),
                        Wrap(
                          spacing: AbraSpacing.xs,
                          runSpacing: AbraSpacing.xs,
                          children: [
                            for (final tag in item.tags)
                              Chip(
                                label: Text(labels.tagLabels[tag] ?? tag),
                                visualDensity: VisualDensity.compact,
                              ),
                          ],
                        ),
                      ],
                      if (item.comment != null &&
                          item.comment!.trim().isNotEmpty) ...[
                        const SizedBox(height: AbraSpacing.xs),
                        Text(
                          item.comment!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                      const SizedBox(height: AbraSpacing.sm),
                      Wrap(
                        spacing: AbraSpacing.sm,
                        runSpacing: AbraSpacing.xs,
                        children: [
                          ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 48),
                            child: OutlinedButton(
                              key: Key('rating-view-${item.id}'),
                              onPressed: () => _showReviewDialog(
                                context,
                                item,
                                labels: labels,
                                canManage: canManage,
                                onMarkComplete: onMarkComplete,
                                showOperatorName: showOperatorName,
                              ),
                              child: Text(labels.viewAction),
                            ),
                          ),
                          if (canManage && item.isPending)
                            ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 48),
                              child: FilledButton(
                                key: Key('rating-complete-${item.id}'),
                                onPressed: () =>
                                    _showCompleteDialog(context, item, labels, onMarkComplete),
                                child: Text(labels.markCompleteAction),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (hasMore && onLoadMore != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AbraSpacing.sm),
              child: Center(
                child: OutlinedButton(
                  key: const Key('ratings-load-more'),
                  onPressed: loadingMore ? null : onLoadMore,
                  child: loadingMore
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(labels.loadMoreAction),
                ),
              ),
            ),
      ],
    );
  }
}

class _AverageBlock extends StatelessWidget {
  const _AverageBlock({required this.summary, required this.labels});

  final AbraRatingsSummary summary;
  final AbraRatingsLabels labels;

  @override
  Widget build(BuildContext context) {
    final avg = summary.average;
    final avgText = avg == null ? '—' : '${avg.toStringAsFixed(1)} / 5';
    return Semantics(
      container: true,
      label: '${labels.averageTitle}: $avgText',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            labels.averageTitle,
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: AbraColors.textSecondary),
          ),
          const SizedBox(height: AbraSpacing.xs),
          Text(
            avgText,
            style: Theme.of(context)
                .textTheme
                .headlineMedium
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: AbraSpacing.xs),
          _StarStrip(stars: avg?.round() ?? 0),
          const SizedBox(height: AbraSpacing.xs),
          Text(
            summary.total == 0
                ? labels.noRatingsYet
                : labels.ratingsCount(summary.total),
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: AbraColors.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _BreakdownBlock extends StatelessWidget {
  const _BreakdownBlock({
    required this.summary,
    required this.selectedStar,
    required this.onSelectStar,
  });

  final AbraRatingsSummary summary;
  final int? selectedStar;
  final ValueChanged<int?> onSelectStar;

  @override
  Widget build(BuildContext context) {
    final total = summary.total;
    return Column(
      children: [
        for (var star = 5; star >= 1; star--)
          InkWell(
            onTap: () => onSelectStar(selectedStar == star ? null : star),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  SizedBox(
                    width: 34,
                    child: Text(
                      '$star ★',
                      style: TextStyle(
                        fontWeight: selectedStar == star
                            ? FontWeight.w800
                            : FontWeight.w500,
                      ),
                    ),
                  ),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: AbraRadius.small,
                      child: LinearProgressIndicator(
                        value: total == 0
                            ? 0
                            : (summary.breakdown[star] ?? 0) / total,
                        minHeight: 8,
                        backgroundColor: AbraColors.lightGray,
                        color: AbraColors.orange,
                      ),
                    ),
                  ),
                  const SizedBox(width: AbraSpacing.sm),
                  SizedBox(
                    width: 32,
                    child: Text(
                      '${summary.breakdown[star] ?? 0}',
                      textAlign: TextAlign.end,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _CompleteFollowUpDialog extends StatefulWidget {
  const _CompleteFollowUpDialog({
    required this.labels,
    required this.onSubmit,
  });

  final AbraRatingsLabels labels;
  final Future<void> Function(String? note) onSubmit;

  @override
  State<_CompleteFollowUpDialog> createState() =>
      _CompleteFollowUpDialogState();
}

class _CompleteFollowUpDialogState extends State<_CompleteFollowUpDialog> {
  final TextEditingController _controller = TextEditingController();
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String _errorMessage(Object error) {
    final raw = '$error'.trim();
    if (raw.isEmpty) return 'Could not save follow-up. Please try again.';
    return raw.replaceFirst(RegExp(r'^Exception:\s*'), '');
  }

  Future<void> _submit() async {
    if (_submitting) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    final trimmed = _controller.text.trim();
    try {
      await widget.onSubmit(trimmed.isEmpty ? null : trimmed);
      if (mounted) Navigator.of(context).pop(true);
    } on Object catch (err) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _error = _errorMessage(err);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: Text(widget.labels.followUpDialogTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_error != null) ...[
            Container(
              padding: const EdgeInsets.all(10),
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                color: AbraColors.danger.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: AbraColors.danger.withValues(alpha: 0.35),
                ),
              ),
              child: Text(
                _error!,
                style: const TextStyle(
                  color: AbraColors.danger,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
          TextField(
            controller: _controller,
            enabled: !_submitting,
            maxLines: 3,
            maxLength: 500,
            decoration: InputDecoration(
              labelText: widget.labels.followUpNoteLabel,
              border: const OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(false),
          child: Text(widget.labels.cancel),
        ),
        FilledButton(
          key: const Key('rating-confirm-complete'),
          onPressed: _submitting ? null : _submit,
          child: _submitting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Text(widget.labels.confirmComplete),
        ),
      ],
    );
  }
}

class _StarStrip extends StatelessWidget {
  const _StarStrip({required this.stars});

  final int stars;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 1; i <= 5; i++)
          Icon(
            i <= stars ? Icons.star_rounded : Icons.star_border_rounded,
            size: 18,
            color: i <= stars ? AbraColors.orange : AbraColors.textSecondary,
          ),
      ],
    );
  }
}
