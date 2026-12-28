import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_localization/shared_localization.dart';
import 'package:shared_permissions/shared_permissions.dart';
import 'package:shared_theme/shared_theme.dart';
import 'package:shared_ui/shared_ui.dart';

import '../../app/providers.dart';
import '../../core/browser_files.dart';
import '../../core/failure_text.dart';

final adminIncidentsProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  try {
    final client = ref.watch(appDependenciesProvider).apiClient;
    final res = await client.get('admin/incidents');
    final data = res.data;
    if (data is List) {
      return data.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    }
    if (data is Map && data['incidents'] is List) {
      return (data['incidents'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    }
    return <Map<String, dynamic>>[];
  } catch (_) {
    return <Map<String, dynamic>>[];
  }
});

final adminTripSharesProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  try {
    final client = ref.watch(appDependenciesProvider).apiClient;
    final res = await client.get('admin/trip-shares');
    final data = res.data;
    if (data is List) {
      return data.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    }
    if (data is Map && data['shares'] is List) {
      return (data['shares'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    }
    return <Map<String, dynamic>>[];
  } catch (_) {
    return <Map<String, dynamic>>[];
  }
});

/// Who a report can be about: the server's value and the words on screen.
const _incidentAbout = <String, String>{
  'DRIVER': 'Driver',
  'CONDUCTOR': 'Conductor',
  'CO_PASSENGER': 'Co-passenger',
  'OPERATOR': 'Operator',
};

String _aboutText(Map<String, dynamic> item) =>
    _incidentAbout[item['about']] ?? '-';

/// The server sends no status for a link, only whether it was revoked and
/// when it ends.
String _shareStatus(Map<String, dynamic> item) {
  if (item['isRevoked'] == true) return 'REVOKED';
  final ends = DateTime.tryParse('${item['expiresAt']}');
  if (ends != null && ends.isBefore(DateTime.now())) return 'EXPIRED';
  return 'ACTIVE';
}

/// Incidents and Trip Sharing Audit page matching prototypes/admin_demo_model.html.
class AdminIncidentsPage extends ConsumerStatefulWidget {
  const AdminIncidentsPage({super.key});

  @override
  ConsumerState<AdminIncidentsPage> createState() => _AdminIncidentsPageState();
}

class _AdminIncidentsPageState extends ConsumerState<AdminIncidentsPage>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  // Incident filters
  final _searchIncidentsController = TextEditingController();
  String _selectedIncidentStatus = 'ALL';
  String _selectedIncidentSeverity = 'ALL';

  // Sharing filters
  final _searchSharingController = TextEditingController();
  String _selectedSharingStatus = 'ALL';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchIncidentsController.dispose();
    _searchSharingController.dispose();
    super.dispose();
  }

  Future<void> _exportIncidents() async {
    final messenger = AbraToast.of(context);
    try {
      final client = ref.read(appDependenciesProvider).apiClient;
      final q = _searchIncidentsController.text.trim();
      final query = <String, String>{
        'format': 'xlsx',
        if (_selectedIncidentStatus != 'ALL') 'status': _selectedIncidentStatus,
        if (_selectedIncidentSeverity != 'ALL') 'severity': _selectedIncidentSeverity,
        if (q.isNotEmpty) 'search': q,
      };
      final bytes = await client.getBytes('admin/incidents/export?${Uri(queryParameters: query).query}');
      if (!mounted) return;
      downloadBytesFile(
        AbraExcel.fileName('incidents'),
        bytes,
        mimeType: AbraExcel.mimeType,
      );
    } on Object catch (error) {
      if (mounted) messenger.error(failureText(AbraLocalizations.of(context), error));
    }
  }

  void _showNewIncidentDialog() {
    final titleCtrl = TextEditingController();
    final reporterCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final tripCtrl = TextEditingController();
    String about = 'DRIVER';
    String severity = 'MEDIUM';

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dialogCtx, setDialogState) => AlertDialog(
          title: const Text('Log incident'),
          content: SingleChildScrollView(
            child: SizedBox(
              width: 480,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('What happened (required):', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                  const SizedBox(height: 6),
                  TextField(
                    key: const Key('incident-title'),
                    controller: titleCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(hintText: 'Brief title or summary...', border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 12),
                  const Text('Reported by:', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: reporterCtrl,
                    decoration: const InputDecoration(hintText: 'Customer / Driver name', border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 12),
                  const Text('Reporter phone (optional):', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                  const SizedBox(height: 6),
                  TextField(
                    key: const Key('incident-phone'),
                    controller: phoneCtrl,
                    decoration: const InputDecoration(hintText: '10 digit mobile number', border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 12),
                  const Text('About:', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<String>(
                    key: const Key('incident-about'),
                    initialValue: about,
                    decoration: const InputDecoration(border: OutlineInputBorder()),
                    items: [
                      for (final entry in _incidentAbout.entries)
                        DropdownMenuItem(value: entry.key, child: Text(entry.value)),
                    ],
                    onChanged: (val) {
                      if (val != null) setDialogState(() => about = val);
                    },
                  ),
                  const SizedBox(height: 12),
                  const Text('Severity:', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<String>(
                    initialValue: severity,
                    decoration: const InputDecoration(border: OutlineInputBorder()),
                    items: const [
                      DropdownMenuItem(value: 'HIGH', child: Text('High')),
                      DropdownMenuItem(value: 'MEDIUM', child: Text('Medium')),
                      DropdownMenuItem(value: 'LOW', child: Text('Low')),
                    ],
                    onChanged: (val) {
                      if (val != null) setDialogState(() => severity = val);
                    },
                  ),
                  const SizedBox(height: 12),
                  const Text('Trip code (optional), e.g. TRP-1001:', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: tripCtrl,
                    decoration: const InputDecoration(hintText: 'Trip reference...', border: OutlineInputBorder()),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
            ElevatedButton(
              key: const Key('incident-log'),
              onPressed: () async {
                if (titleCtrl.text.trim().isEmpty) return;
                Navigator.of(ctx).pop();
                try {
                  final client = ref.read(appDependenciesProvider).apiClient;
                  await client.post('admin/incidents', body: {
                    'title': titleCtrl.text.trim(),
                    'description': titleCtrl.text.trim(),
                    'reporterName': reporterCtrl.text.trim().isNotEmpty ? reporterCtrl.text.trim() : 'Anonymous',
                    if (phoneCtrl.text.trim().isNotEmpty) 'reporterPhone': phoneCtrl.text.trim(),
                    'about': about,
                    'reporterType': 'STAFF',
                    'category': 'OTHER',
                    'severity': severity,
                    'tripId': tripCtrl.text.trim().isNotEmpty ? tripCtrl.text.trim() : null,
                  });
                  ref.invalidate(adminIncidentsProvider);
                  if (mounted) {
                    AbraToast.success(context, 'Incident logged');
                  }
                } catch (e) {
                  if (mounted) {
                    AbraToast.error(context, 'Failed to log incident: $e');
                  }
                }
              },
              child: const Text('Log'),
            ),
          ],
        ),
      ),
    );
  }

  void _showIncidentDetailModal(Map<String, dynamic> item, bool canManage) {
    final id = '${item['id'] ?? item['_id']}';
    String status = '${item['status'] ?? 'OPEN'}'.toUpperCase();
    final noteCtrl = TextEditingController();

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dialogCtx, setDialogState) => AlertDialog(
          scrollable: true,
          title: Text('${_incidentNumber(item)}${item['title'] ?? 'Incident'}'),
          content: SizedBox(
            width: 480,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildKv('Reporter', '${item['reporterName'] ?? item['customer'] ?? 'Unknown'}'),
                _buildKv('About', _aboutText(item)),
                _buildKv('Trip', _tripText(item)),
                _buildKv('Severity', statusWords('${item['severity'] ?? 'MEDIUM'}')),
                _buildKv('Reported', formatIndiaDayTime(item['reportedAt'] ?? item['createdAt'] ?? item['at'])),
                _buildKv('Notes', '${item['resolutionNotes'] ?? item['notes'] ?? '-'}'),
                if (canManage) ...[
                  const SizedBox(height: 16),
                  const Divider(),
                  const SizedBox(height: 8),
                  const Text('Change status:', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<String>(
                    initialValue: ['OPEN', 'INVESTIGATING', 'RESOLVED', 'CLOSED'].contains(status) ? status : 'OPEN',
                    decoration: const InputDecoration(border: OutlineInputBorder()),
                    items: const [
                      DropdownMenuItem(value: 'OPEN', child: Text('Open')),
                      DropdownMenuItem(value: 'INVESTIGATING', child: Text('Investigating')),
                      DropdownMenuItem(value: 'RESOLVED', child: Text('Resolved')),
                      DropdownMenuItem(value: 'CLOSED', child: Text('Closed')),
                    ],
                    onChanged: (val) {
                      if (val != null) setDialogState(() => status = val);
                    },
                  ),
                  const SizedBox(height: 12),
                  const Text('Add note:', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: noteCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(border: OutlineInputBorder()),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Close')),
            if (canManage)
              ElevatedButton(
                onPressed: () async {
                  Navigator.of(ctx).pop();
                  try {
                    final client = ref.read(appDependenciesProvider).apiClient;
                    await client.patch('admin/incidents/$id', body: {
                      'status': status,
                      if (noteCtrl.text.trim().isNotEmpty) 'resolutionNotes': noteCtrl.text.trim(),
                    });
                    ref.invalidate(adminIncidentsProvider);
                    if (mounted) {
                      AbraToast.success(context, 'Incident updated');
                    }
                  } catch (e) {
                    if (mounted) {
                      AbraToast.error(context, 'Failed: $e');
                    }
                  }
                },
                child: const Text('Save'),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _revokeShare(String id) async {
    try {
      final client = ref.read(appDependenciesProvider).apiClient;
      await client.delete('admin/trip-shares/$id');
      ref.invalidate(adminTripSharesProvider);
      if (mounted) {
        AbraToast.success(context, 'Link revoked');
      }
    } catch (e) {
      if (mounted) {
        AbraToast.error(context, 'Failed to revoke link: $e');
      }
    }
  }

  Widget _buildKv(String key, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 90, child: Text('$key: ', style: const TextStyle(color: AbraColors.textSecondary, fontSize: 13))),
          Expanded(child: Text(value, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13))),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceColor = isDark ? const Color(0xFF13222F) : Colors.white;
    final borderColor = isDark ? const Color(0xFF2A3E50) : const Color(0xFFE2E8F0);
    final access = ref.watch(accessProvider);
    final canManage = access.can(PermissionKeys.safetyManage);

    final incidentsAsync = ref.watch(adminIncidentsProvider);
    final sharesAsync = ref.watch(adminTripSharesProvider);

    final incidents = incidentsAsync.value ?? <Map<String, dynamic>>[];
    final shares = sharesAsync.value ?? <Map<String, dynamic>>[];

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Tab Bar
            TabBar(
              controller: _tabController,
              labelColor: AbraColors.blue,
              unselectedLabelColor: isDark ? const Color(0xFF8BA2B9) : const Color(0xFF64748B),
              indicatorColor: AbraColors.blue,
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: [
                Tab(text: 'Incidents (${incidents.length})'),
                Tab(text: 'Trip sharing audit (${shares.length})'),
              ],
            ),
            const SizedBox(height: 16),

            // Tab Content: as tall as it needs, so the page scrolls
            AnimatedBuilder(
              animation: _tabController,
              builder: (context, _) => SizedBox(
                width: double.infinity,
                child: _tabController.index == 0
                    ? _buildIncidentsTab(incidents, isDark, surfaceColor, borderColor, canManage)
                    : _buildSharingTab(shares, isDark, surfaceColor, borderColor, canManage),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildIncidentsTab(
    List<Map<String, dynamic>> incidents,
    bool isDark,
    Color surfaceColor,
    Color borderColor,
    bool canManage,
  ) {
    final filtered = incidents.where((i) {
      final st = '${i['status'] ?? 'OPEN'}'.toUpperCase();
      final sv = '${i['severity'] ?? 'MEDIUM'}'.toUpperCase();
      final q = _searchIncidentsController.text.trim().toLowerCase();
      if (_selectedIncidentStatus != 'ALL' && st != _selectedIncidentStatus) return false;
      if (_selectedIncidentSeverity != 'ALL' && sv != _selectedIncidentSeverity) return false;
      if (q.isNotEmpty) {
        final text = '${i['incidentNumber']} ${i['title']} ${i['reporterName']} ${i['tripLabel']}'.toLowerCase();
        if (!text.contains(q)) return false;
      }
      return true;
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AbraFilterBar(
          filters: [
            AbraFilterSearch(
              controller: _searchIncidentsController,
              hint: 'Search incident, passenger…',
              onChanged: (_) => setState(() {}),
            ),
            AbraFilterDropdown<String>(
              label: 'Status',
              value: _selectedIncidentStatus == 'ALL' ? '' : _selectedIncidentStatus,
              width: 170,
              items: const <String?, String>{
                '': 'All statuses',
                'OPEN': 'Open',
                'INVESTIGATING': 'Investigating',
                'RESOLVED': 'Resolved',
                'CLOSED': 'Closed',
              },
              onChanged: (val) => setState(
                () => _selectedIncidentStatus = (val == null || val.isEmpty) ? 'ALL' : val,
              ),
            ),
            AbraFilterDropdown<String>(
              label: 'Severity',
              value: _selectedIncidentSeverity == 'ALL' ? '' : _selectedIncidentSeverity,
              width: 165,
              items: const <String?, String>{
                '': 'All severities',
                'HIGH': 'High',
                'MEDIUM': 'Medium',
                'LOW': 'Low',
              },
              onChanged: (val) => setState(
                () => _selectedIncidentSeverity = (val == null || val.isEmpty) ? 'ALL' : val,
              ),
            ),
          ],
          onClear: (_searchIncidentsController.text.trim().isNotEmpty ||
                  _selectedIncidentStatus != 'ALL' ||
                  _selectedIncidentSeverity != 'ALL')
              ? () => setState(() {
                  _searchIncidentsController.clear();
                  _selectedIncidentStatus = 'ALL';
                  _selectedIncidentSeverity = 'ALL';
                })
              : null,
          actions: [
            AbraBarButton.export(
              key: const Key('incidentsExportExcel'),
              onPressed: _exportIncidents,
            ),
            if (canManage)
              AbraBarButton.create(
                label: 'Log incident',
                onPressed: _showNewIncidentDialog,
              ),
          ],
          chips: AbraFilterChips(
            chips: [
              if (_searchIncidentsController.text.trim().isNotEmpty)
                AbraFilterChipData('Search', _searchIncidentsController.text.trim()),
              if (_selectedIncidentStatus != 'ALL')
                AbraFilterChipData('Status', statusWords(_selectedIncidentStatus)),
              if (_selectedIncidentSeverity != 'ALL')
                AbraFilterChipData('Severity', statusWords(_selectedIncidentSeverity)),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Full-width square table
        AbraTableFrame(
          child: filtered.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(AbraSpacing.xxl),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.report_outlined, size: 48, color: AbraColors.textDisabled),
                      SizedBox(height: AbraSpacing.md),
                      Text('No reported safety incidents.', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                    ],
                  ),
                )
              : LayoutBuilder(
                  builder: (context, box) => SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minWidth: box.maxWidth),
                      child: AbraGridTable(
                        table: DataTable(
                          showCheckboxColumn: false,
                          columns: const [
                            DataColumn(label: Text('Incident')),
                            DataColumn(label: Text('Reported by')),
                            DataColumn(label: Text('About')),
                            DataColumn(label: Text('Severity')),
                            DataColumn(label: Text('Status')),
                            DataColumn(label: Text('Trip')),
                          ],
                          rows: filtered.map((item) {
                            return DataRow(
                              onSelectChanged: (_) => _showIncidentDetailModal(item, canManage),
                              cells: [
                                DataCell(_narrow(Text('${_incidentNumber(item)}${item['title'] ?? 'Incident'}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)))),
                                DataCell(Text('${item['reporterName'] ?? item['customer'] ?? '-'}')),
                                DataCell(Text(_aboutText(item))),
                                DataCell(Text(statusWords('${item['severity'] ?? 'MEDIUM'}'))),
                                DataCell(Text(statusWords('${item['status'] ?? 'OPEN'}'))),
                                DataCell(Text(_tripText(item))),
                              ],
                            );
                          }).toList(),
                        ),
                      ),
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildSharingTab(
    List<Map<String, dynamic>> shares,
    bool isDark,
    Color surfaceColor,
    Color borderColor,
    bool canManage,
  ) {
    final filtered = shares.where((s) {
      final st = _shareStatus(s);
      final q = _searchSharingController.text.trim().toLowerCase();
      if (_selectedSharingStatus != 'ALL' && st != _selectedSharingStatus) return false;
      if (q.isNotEmpty) {
        final text = '${s['customerName']} ${s['token']} ${s['tripLabel']} ${s['busNumber']} ${s['pnr']}'.toLowerCase();
        if (!text.contains(q)) return false;
      }
      return true;
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AbraFilterBar(
          filters: [
            AbraFilterSearch(
              controller: _searchSharingController,
              hint: 'Search passenger, phone, token…',
              onChanged: (_) => setState(() {}),
            ),
            AbraFilterDropdown<String>(
              label: 'Status',
              value: _selectedSharingStatus == 'ALL' ? '' : _selectedSharingStatus,
              width: 170,
              items: const <String?, String>{
                '': 'All links',
                'ACTIVE': 'Active',
                'EXPIRED': 'Expired',
                'REVOKED': 'Revoked',
              },
              onChanged: (val) => setState(
                () => _selectedSharingStatus = (val == null || val.isEmpty) ? 'ALL' : val,
              ),
            ),
          ],
          onClear: (_searchSharingController.text.trim().isNotEmpty ||
                  _selectedSharingStatus != 'ALL')
              ? () => setState(() {
                  _searchSharingController.clear();
                  _selectedSharingStatus = 'ALL';
                })
              : null,
          chips: AbraFilterChips(
            chips: [
              if (_searchSharingController.text.trim().isNotEmpty)
                AbraFilterChipData('Search', _searchSharingController.text.trim()),
              if (_selectedSharingStatus != 'ALL')
                AbraFilterChipData('Status', statusWords(_selectedSharingStatus)),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Full-width square table
        AbraTableFrame(
          child: filtered.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(AbraSpacing.xxl),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.share_location_outlined, size: 48, color: AbraColors.textDisabled),
                      SizedBox(height: AbraSpacing.md),
                      Text('No trip sharing records found.', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                    ],
                  ),
                )
              : LayoutBuilder(
                  builder: (context, box) => SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minWidth: box.maxWidth),
                      child: AbraGridTable(
                        table: DataTable(
                          showCheckboxColumn: false,
                          columns: const [
                            DataColumn(label: Text('Customer')),
                            DataColumn(label: Text('Trip & Bus')),
                            DataColumn(label: Text('Share link')),
                            DataColumn(label: Text('Expires')),
                            DataColumn(label: Text('Status')),
                            DataColumn(label: Text('Actions')),
                          ],
                          rows: filtered.map((item) {
                            final id = '${item['id'] ?? item['_id']}';
                            final status = _shareStatus(item);
                            final isActive = status == 'ACTIVE';

                            return DataRow(
                              cells: [
                                DataCell(_narrow(Text(_shareCustomerText(item), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)))),
                                DataCell(Text(_shareTripText(item))),
                                DataCell(Text(maskedShareToken('${item['token'] ?? item['shareToken'] ?? ''}'))),
                                DataCell(Text(item['expiresAt'] == null ? 'Active trip' : formatIndiaDayTime(item['expiresAt']))),
                                DataCell(Text(statusWords(status))),
                                DataCell(
                                  isActive && canManage
                                      ? OutlinedButton(
                                          onPressed: () => _revokeShare(id),
                                          style: OutlinedButton.styleFrom(foregroundColor: AbraColors.danger),
                                          child: const Text('Revoke link', style: TextStyle(fontSize: 12)),
                                        )
                                      : const Text('-'),
                            ),
                          ],
                        );
                      }).toList(),
                    ),
                  ),
                ),
                ),
                ),
        ),
      ],
    );
  }
}

/// "INC-2026-3763 - " in front of the title, or nothing when the incident has no number yet.
String _incidentNumber(Map<String, dynamic> item) {
  final number = '${item['incidentNumber'] ?? ''}'.trim();
  return number.isEmpty ? '' : '$number - ';
}

/// The trip as people read it (code, route, date). Never the trip's database id.
String _tripText(Map<String, dynamic> item) {
  final label = '${item['tripLabel'] ?? ''}'.trim();
  if (label.isNotEmpty) return label;
  return item['tripId'] == null ? '-' : 'Trip';
}

/// Trip and bus for the sharing audit, e.g. "TRP-1001 · Hyderabad to Bengaluru · 7 Dec 2026 · TS09AB1234".
String _shareTripText(Map<String, dynamic> item) {
  final parts = [
    '${item['tripLabel'] ?? ''}'.trim(),
    '${item['busNumber'] ?? ''}'.trim(),
  ].where((p) => p.isNotEmpty).toList();
  return parts.isEmpty ? '-' : parts.join(' · ');
}

/// A cell that wraps long text instead of pushing the other columns off a phone screen.
Widget _narrow(Widget child) => ConstrainedBox(constraints: const BoxConstraints(maxWidth: 240), child: child);

/// "In progress" rather than the server's "IN_PROGRESS".
String statusWords(String raw) {
  final words = raw.trim().replaceAll('_', ' ').toLowerCase();
  if (words.isEmpty) return '-';
  return words[0].toUpperCase() + words.substring(1);
}

/// The link's secret token is never shown whole: only its last 6 characters,
/// enough to tell two links apart when a customer reads theirs out.
String maskedShareToken(String token) {
  final t = token.trim();
  if (t.isEmpty) return '-';
  return t.length <= 6 ? '••••' : '••••${t.substring(t.length - 6)}';
}

/// Customer name with the PNR, e.g. "Asha Rani · ABRTQJ44AG".
String _shareCustomerText(Map<String, dynamic> item) {
  final name = '${item['customerName'] ?? item['customer'] ?? ''}'.trim();
  final pnr = '${item['pnr'] ?? ''}'.trim();
  return [name.isEmpty ? 'Customer' : name, pnr].where((p) => p.isNotEmpty).join(' · ');
}
