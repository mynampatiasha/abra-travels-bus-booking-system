import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_localization/shared_localization.dart';
import 'package:shared_ui/shared_ui.dart';
import '../../app/providers.dart';
import '../../core/l10n/driver_strings.dart';
import '../../core/page_refresh.dart';
import '../driver_rules/driver_api_helpers.dart';

List<Map<String, dynamic>> _maps(Object? value) =>
    ((value as List?) ?? const <Object?>[]).whereType<Map>().map((m) => m.cast<String, dynamic>()).toList();

/// What is due: `GET /driver/reports/due` (daily and weekly reports with their state).
final driverDueReportsProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  final res = await ref.watch(driverApiClientProvider).get('/driver/reports/due');
  final data = res.data;
  return data is Map ? _maps(data['dueList']) : <Map<String, dynamic>>[];
});

/// All active report types for this driver's company: `GET /driver/reports/types`.
final driverReportTypesProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  final res = await ref.watch(driverApiClientProvider).get('/driver/reports/types');
  return _maps(res.data);
});

/// The "when it happens" reports (incident, bus problem, expense...): `GET /driver/reports/types`.
final driverEventReportTypesProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  final all = await ref.watch(driverReportTypesProvider.future);
  return all.where((t) => t['freq'] == 'EVENT').toList();
});

/// Periodic report types (Daily, Weekly, Monthly) active for this driver's company.
final driverPeriodicReportTypesProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  final all = await ref.watch(driverReportTypesProvider.future);
  return all.where((t) => const {'DAILY', 'WEEKLY', 'MONTHLY'}.contains(t['freq'])).toList();
});

/// The reports this driver has already started or sent: `GET /driver/reports`.
final driverReportsListProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  final res = await ref.watch(driverApiClientProvider).get('/driver/reports');
  return _maps(res.data);
});

const _stateColors = <String, Color>{
  'DUE': Color(0xFF2563EB),
  'OVERDUE': Color(0xFFDC2626),
  'DRAFT': Color(0xFF64748B),
  'SUBMITTED': Color(0xFFD97706),
  'APPROVED': Color(0xFF16A34A),
  'RETURNED': Color(0xFFDC2626),
};

const _stateKeys = <String, String>{
  'DUE': DriverStrings.stateDue,
  'OVERDUE': DriverStrings.stateLate,
  'DRAFT': DriverStrings.stateDraft,
  'SUBMITTED': DriverStrings.stateSentWaiting,
  'APPROVED': DriverStrings.stateApproved,
  'RETURNED': DriverStrings.stateSentBack,
};

/// The answer as the driver reads it. "Yes" and "No" are saved in English; an
/// option the company wrote is shown as written.
String _answerLabel(AbraLocalizations l10n, String value) => switch (value) {
  'Yes' => l10n.text(DriverStrings.yesAnswer),
  'No' => l10n.text(DriverStrings.noAnswer),
  _ => value,
};

class _StateChip extends StatelessWidget {
  const _StateChip(this.state);
  final String state;

  @override
  Widget build(BuildContext context) {
    final color = _stateColors[state] ?? const Color(0xFF64748B);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
      child: Text(
        _stateKeys[state] == null ? state : AbraLocalizations.of(context).text(_stateKeys[state]!),
        style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700)),
    );
  }
}

const _monthShort = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _monthLong = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

DateTime _istToday() {
  final ist = DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30));
  return DateTime(ist.year, ist.month, ist.day);
}

DateTime _addMonthsClamped(DateTime date, int months) {
  final totalMonths = date.year * 12 + (date.month - 1) + months;
  final targetY = totalMonths ~/ 12;
  final targetM = (totalMonths % 12) + 1;
  final maxDay = DateTime(targetY, targetM + 1, 0).day;
  return DateTime(targetY, targetM, date.day > maxDay ? maxDay : date.day);
}

DateTime _mondayOf(DateTime date) => date.subtract(Duration(days: date.weekday - 1));

String _ymd(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String _formatShortDate(DateTime d) => '${d.day} ${_monthShort[d.month - 1]} ${d.year}';

String _formatMonthYear(DateTime d) => '${_monthLong[d.month - 1]} ${d.year}';

// ===== Reports tab =====
class DriverReportsScreen extends ConsumerWidget {
  const DriverReportsScreen({super.key});

  Future<void> _open(BuildContext context, WidgetRef ref, Map<String, dynamic> type, String period, Map<String, dynamic>? existing) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => DriverReportFormScreen(typeId: '${type['id']}', typeName: '${type['name']}', period: period, existing: existing),
    ));
    ref.invalidate(driverDueReportsProvider);
    ref.invalidate(driverReportsListProvider);
  }

  Future<void> _pickAndOpen(BuildContext context, WidgetRef ref) async {
    final l10n = AbraLocalizations.of(context);
    try {
      final types = await ref.read(driverPeriodicReportTypesProvider.future);
      if (!context.mounted) return;
      if (types.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.text(DriverStrings.noReportTypes))));
        return;
      }
      final picked = await showDialog<({Map<String, dynamic> type, String period})>(
        context: context,
        builder: (_) => _SendReportDialog(types: types),
      );
      if (picked == null || !context.mounted) return;
      final existingList = await ref.read(driverReportsListProvider.future);
      if (!context.mounted) return;
      Map<String, dynamic>? existing;
      for (final r in existingList) {
        if ('${r['typeId']}' == '${picked.type['id']}' && '${r['period']}' == picked.period) {
          existing = r;
          break;
        }
      }
      await _open(context, ref, picked.type, picked.period, existing);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(plainError(l10n, e))));
      }
    }
  }

  Widget _error(AbraLocalizations l10n, Object e, VoidCallback retry) => Padding(
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          Expanded(child: Text(plainError(l10n, e), style: const TextStyle(color: Color(0xFFB91C1C)))),
          TextButton(onPressed: retry, child: Text(l10n.text(AbraStrings.commonRetry))),
        ]),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final due = ref.watch(driverDueReportsProvider);
    final events = ref.watch(driverEventReportTypesProvider);
    final mine = ref.watch(driverReportsListProvider);
    final l10n = AbraLocalizations.of(context);
    // Due reports, report types and sent reports: three requests at once.
    Future<void> refresh() => ref.refreshPage(context, [
      driverDueReportsProvider,
      driverReportsListProvider,
      driverReportTypesProvider,
      driverEventReportTypesProvider,
      driverPeriodicReportTypesProvider,
    ]);
    return Scaffold(
      appBar: AbraTopBar(
        title: l10n.text(DriverStrings.tabReports),
        onRefresh: refresh,
      ),
      body: AbraPullToRefresh(
        onRefresh: refresh,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            FilledButton.icon(
              key: const Key('send-a-report-btn'),
              icon: const Icon(Icons.edit_calendar_outlined),
              label: Text(l10n.text(DriverStrings.sendAReport)),
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              onPressed: () => _pickAndOpen(context, ref),
            ),
            const SizedBox(height: 16),
            Text(l10n.text(DriverStrings.toSend), style: TextStyle(fontWeight: FontWeight.w800)),
          due.when(
            skipLoadingOnReload: true,
            skipError: true,
            loading: () => const Padding(padding: EdgeInsets.all(16), child: LinearProgressIndicator()),
            error: (e, _) => _error(l10n, e, () => ref.invalidate(driverDueReportsProvider)),
            data: (list) {
              final open = list.where((d) => d['state'] != 'SUBMITTED' && d['state'] != 'APPROVED').toList();
              if (open.isEmpty) {
                return Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text(l10n.text(DriverStrings.nothingDue)));
              }
              return Column(children: [
                for (final d in open)
                  Card(
                    key: Key('due-${d['key']}'),
                    child: ListTile(
                      title: Text('${(d['type'] as Map)['name']} · ${d['label']}'),
                      trailing: _StateChip('${d['state']}'),
                      onTap: () => _open(context, ref, (d['type'] as Map).cast<String, dynamic>(), '${d['period']}', (d['report'] as Map?)?.cast<String, dynamic>()),
                    ),
                  ),
              ]);
            },
          ),
          const SizedBox(height: 16),
          Text(l10n.text(DriverStrings.reportNow), style: TextStyle(fontWeight: FontWeight.w800)),
          events.when(
            skipLoadingOnReload: true,
            skipError: true,
            loading: () => const Padding(padding: EdgeInsets.all(16), child: LinearProgressIndicator()),
            error: (e, _) => _error(l10n, e, () => ref.invalidate(driverEventReportTypesProvider)),
            data: (types) => Wrap(
              spacing: 8,
              children: [
                for (final t in types)
                  ActionChip(
                    key: Key('event-${t['id']}'),
                    avatar: const Icon(Icons.add, size: 18),
                    label: Text('${t['name']}'),
                    onPressed: () => _open(context, ref, t, _ymd(_istToday()), null),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text(l10n.text(DriverStrings.sentByYou), style: TextStyle(fontWeight: FontWeight.w800)),
          mine.when(
            skipLoadingOnReload: true,
            skipError: true,
            loading: () => const Padding(padding: EdgeInsets.all(16), child: LinearProgressIndicator()),
            error: (e, _) => _error(l10n, e, () => ref.invalidate(driverReportsListProvider)),
            data: (list) => list.isEmpty
                ? Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text(l10n.text(DriverStrings.noReportSent)))
                : Column(children: [
                    for (final r in list)
                      Card(
                        key: Key('report-${r['id']}'),
                        child: ListTile(
                          title: Text('${r['typeName']} · ${r['period']}'),
                          subtitle: r['status'] == 'RETURNED' && '${r['reviewComment'] ?? ''}'.isNotEmpty ? Text(l10n.text(DriverStrings.companySays, <String, Object?>{'comment': r['reviewComment']})) : null,
                          trailing: _StateChip('${r['status']}'),
                          onTap: () => _open(context, ref, {'id': r['typeId'], 'name': r['typeName']}, '${r['period']}', r),
                        ),
                      ),
                  ]),
          ),
        ],
      ),
    ),
  );
}
}

// ===== One report =====
class DriverReportFormScreen extends ConsumerStatefulWidget {
  const DriverReportFormScreen({
    required this.typeId,
    required this.typeName,
    required this.period,
    this.existing,
    super.key,
  });

  final String typeId;
  final String typeName;
  final String period;
  final Map<String, dynamic>? existing;

  @override
  ConsumerState<DriverReportFormScreen> createState() => _ReportFormState();
}

class _ReportFormState extends ConsumerState<DriverReportFormScreen> {
  Map<String, dynamic>? _preview;
  String? _loadError;
  String? _error;
  bool _busy = false;
  final Map<String, TextEditingController> _text = <String, TextEditingController>{};
  final Map<String, String> _choice = <String, String>{};
  final Map<String, List<String>> _files = <String, List<String>>{};

  bool get _locked => const ['SUBMITTED', 'APPROVED'].contains(widget.existing?['status']);

  @override
  void initState() {
    super.initState();
    final answers = (widget.existing?['answers'] as Map?) ?? const {};
    final files = (widget.existing?['files'] as Map?) ?? const {};
    answers.forEach((k, v) {
      _text['$k'] = TextEditingController(text: '$v');
      _choice['$k'] = '$v';
    });
    files.forEach((k, v) => _files['$k'] = ((v as List?) ?? const []).map((e) => '$e').toList());
    _load();
  }

  @override
  void dispose() {
    for (final c in _text.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _controller(String id) => _text.putIfAbsent(id, () => TextEditingController());

  Future<void> _load() async {
    try {
      final res = await ref
          .read(driverApiClientProvider)
          .get('/driver/reports/preview', query: {'type': widget.typeId, 'period': widget.period});
      setState(() => _preview = (res.data as Map).cast<String, dynamic>());
    } catch (e) {
      if (mounted) setState(() => _loadError = plainError(AbraLocalizations.of(context), e));
    }
  }

  Map<String, Object?> _answers(List<Map<String, dynamic>> questions) {
    final out = <String, Object?>{};
    for (final q in questions) {
      final id = '${q['id']}';
      final type = '${q['type']}';
      if (type == 'auto' || type == 'photo' || type == 'file') continue;
      final value = (type == 'yesno' || type == 'choice') ? _choice[id] : _controller(id).text.trim();
      if (value != null && value.isNotEmpty) out[id] = type == 'number' ? (num.tryParse(value) ?? value) : value;
    }
    return out;
  }

  Future<void> _save(List<Map<String, dynamic>> questions, {required bool send}) async {
    final l10n = AbraLocalizations.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(driverApiClientProvider).post('/driver/reports', body: <String, Object?>{
        'typeId': widget.typeId,
        'period': widget.period,
        'answers': _answers(questions),
        'files': _files,
        'submit': send,
      });
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(send ? l10n.text(DriverStrings.reportSent) : l10n.text(DriverStrings.draftSaved))));
    } catch (e) {
      if (mounted) setState(() => _error = plainError(l10n, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _attach(String id) async {
    try {
      final picked = await ref.read(proofPickerProvider)();
      if (picked.isEmpty) return;
      final ids = <String>[for (final f in picked) await uploadProof(ref, f)];
      setState(() => _files[id] = [...?_files[id], ...ids]);
    } catch (e) {
      if (mounted) setState(() => _error = plainError(AbraLocalizations.of(context), e));
    }
  }

  Widget _field(Map<String, dynamic> q) {
    final l10n = AbraLocalizations.of(context);
    final id = '${q['id']}';
    final type = '${q['type']}';
    final label = '${q['label']}${q['required'] == true ? ' *' : ''}';
    final enabled = !_locked;
    switch (type) {
      case 'auto':
        return ListTile(
          key: Key('auto-$id'),
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text('${q['label']}'),
          subtitle: Text('${q['computedValue'] ?? ''}'),
          leading: const Icon(Icons.lock_outline, size: 18),
        );
      case 'yesno':
      case 'choice':
        final options = type == 'yesno' ? const ['Yes', 'No'] : ((q['opts'] as List?) ?? const []).map((e) => '$e').toList();
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
          Wrap(spacing: 8, children: [
            for (final o in options)
              ChoiceChip(
                key: Key('q-$id-$o'),
                label: Text(_answerLabel(l10n, o)),
                selected: _choice[id] == o,
                onSelected: enabled ? (_) => setState(() => _choice[id] = o) : null,
              ),
          ]),
        ]);
      case 'photo':
      case 'file':
        return Row(children: [
          Expanded(child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600))),
          if ((_files[id] ?? const []).isNotEmpty) Padding(padding: const EdgeInsets.only(right: 8), child: Text(l10n.text(DriverStrings.filesAttached, <String, Object?>{'count': _files[id]!.length}))),
          OutlinedButton.icon(
            key: Key('q-$id'),
            icon: const Icon(Icons.attach_file, size: 18),
            label: Text(l10n.text(DriverStrings.attachAction)),
            onPressed: enabled ? () => _attach(id) : null,
          ),
        ]);
      default:
        return TextField(
          key: Key('q-$id'),
          controller: _controller(id),
          enabled: enabled,
          keyboardType: type == 'number' ? TextInputType.number : TextInputType.multiline,
          maxLines: type == 'number' ? 1 : null,
          decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AbraLocalizations.of(context);
    final questions = _maps(_preview?['questions']);
    final status = '${widget.existing?['status'] ?? ''}';
    return Scaffold(
      appBar: AbraTopBar(
        title: '${widget.typeName} · ${widget.period}',
      ),
      body: _loadError != null
          ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_loadError!, textAlign: TextAlign.center)))
          : _preview == null
              ? const Center(child: CircularProgressIndicator())
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    if (status == 'RETURNED')
                      Container(
                        key: const Key('returned-note'),
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(color: const Color(0xFFFEF2F2), borderRadius: BorderRadius.circular(10)),
                        child: Text(l10n.text(DriverStrings.sentBackBy, <String, Object?>{'comment': widget.existing?['reviewComment'] ?? ''})),
                      ),
                    if (_locked) Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(status == 'APPROVED' ? l10n.text(DriverStrings.approvedByCompany) : l10n.text(DriverStrings.sentWaitingCompany))),
                    if (_error != null)
                      Container(
                        key: const Key('report-error'),
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(color: const Color(0xFFFEF2F2), borderRadius: BorderRadius.circular(10)),
                        child: Text(_error!, style: const TextStyle(color: Color(0xFFB91C1C), fontWeight: FontWeight.w600)),
                      ),
                    for (final q in questions) Padding(padding: const EdgeInsets.only(bottom: 14), child: _field(q)),
                    if (!_locked) ...[
                      const SizedBox(height: 4),
                      Row(children: [
                        Expanded(
                          child: OutlinedButton(
                            key: const Key('save-draft'),
                            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                            onPressed: _busy ? null : () => _save(questions, send: false),
                            child: Text(l10n.text(DriverStrings.saveDraft)),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: FilledButton(
                            key: const Key('send-report'),
                            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                            onPressed: _busy ? null : () => _save(questions, send: true),
                            child: Text(l10n.text(DriverStrings.sendReport)),
                          ),
                        ),
                      ]),
                    ],
                  ],
                ),
    );
  }
}

class _SendReportDialog extends StatefulWidget {
  const _SendReportDialog({required this.types});
  final List<Map<String, dynamic>> types;

  @override
  State<_SendReportDialog> createState() => _SendReportDialogState();
}

class _SendReportDialogState extends State<_SendReportDialog> {
  late Map<String, dynamic> _selectedType;
  late final DateTime _today;
  late final DateTime _minDate;
  late DateTime _selectedDate;
  late DateTime _selectedMonth;

  @override
  void initState() {
    super.initState();
    _selectedType = widget.types.first;
    _today = _istToday();
    _minDate = _addMonthsClamped(_today, -3);
    _selectedDate = _today;
    _selectedMonth = DateTime(_today.year, _today.month, 1);
  }

  List<DateTime> get _allowedMonths {
    final minM = DateTime(_minDate.year, _minDate.month, 1);
    final months = <DateTime>[];
    var cur = DateTime(_today.year, _today.month, 1);
    while (!cur.isBefore(minM)) {
      months.add(cur);
      cur = DateTime(cur.year, cur.month - 1, 1);
    }
    return months;
  }

  String _freqLabel(AbraLocalizations l10n, String freq) => switch (freq) {
        'DAILY' => l10n.text(DriverStrings.freqDaily),
        'WEEKLY' => l10n.text(DriverStrings.freqWeekly),
        'MONTHLY' => l10n.text(DriverStrings.freqMonthly),
        _ => freq,
      };

  String get _currentPeriod {
    final freq = '${_selectedType['freq']}';
    if (freq == 'WEEKLY') return _ymd(_mondayOf(_selectedDate));
    if (freq == 'MONTHLY') return _ymd(_selectedMonth);
    return _ymd(_selectedDate);
  }

  String get _periodDisplay {
    final freq = '${_selectedType['freq']}';
    if (freq == 'WEEKLY') {
      final mon = _mondayOf(_selectedDate);
      final sun = mon.add(const Duration(days: 6));
      return '${_formatShortDate(mon)} – ${_formatShortDate(sun)}';
    }
    if (freq == 'MONTHLY') return _formatMonthYear(_selectedMonth);
    return _formatShortDate(_selectedDate);
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate.isAfter(_today)
          ? _today
          : (_selectedDate.isBefore(_minDate) ? _minDate : _selectedDate),
      firstDate: _minDate,
      lastDate: _today,
    );
    if (picked != null && mounted) {
      setState(() => _selectedDate = DateTime(picked.year, picked.month, picked.day));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AbraLocalizations.of(context);
    final freq = '${_selectedType['freq']}';
    return AlertDialog(
      title: Text(l10n.text(DriverStrings.sendAReport)),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.text(DriverStrings.chooseReportType), style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final t in widget.types)
                  ChoiceChip(
                    key: Key('pick-type-${t['id']}'),
                    label: Text('${t['name']} (${_freqLabel(l10n, '${t['freq']}')})'),
                    selected: '${_selectedType['id']}' == '${t['id']}',
                    onSelected: (_) => setState(() => _selectedType = t),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              freq == 'WEEKLY'
                  ? l10n.text(DriverStrings.chooseWeek)
                  : freq == 'MONTHLY'
                      ? l10n.text(DriverStrings.chooseMonth)
                      : l10n.text(DriverStrings.chooseDate),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            if (freq == 'MONTHLY')
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final m in _allowedMonths)
                    ChoiceChip(
                      key: Key('pick-month-${_ymd(m)}'),
                      label: Text(_formatMonthYear(m)),
                      selected: _selectedMonth.year == m.year && _selectedMonth.month == m.month,
                      onSelected: (_) => setState(() => _selectedMonth = m),
                    ),
                ],
              )
            else
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _periodDisplay,
                      key: const Key('selected-period-label'),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  OutlinedButton.icon(
                    key: const Key('change-date-btn'),
                    icon: const Icon(Icons.calendar_today, size: 16),
                    label: Text(l10n.text(DriverStrings.changeDate)),
                    onPressed: _pickDate,
                  ),
                ],
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.text(AbraStrings.commonCancel)),
        ),
        FilledButton(
          key: const Key('open-selected-report'),
          onPressed: () => Navigator.of(context).pop((type: _selectedType, period: _currentPeriod)),
          child: Text(l10n.text(DriverStrings.openReport)),
        ),
      ],
    );
  }
}
