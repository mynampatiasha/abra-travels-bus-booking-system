import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:shared_localization/shared_localization.dart';
import 'package:shared_network/shared_network.dart';
import 'package:shared_theme/shared_theme.dart';
import 'package:shared_ui/shared_ui.dart';

import '../../app/providers.dart';
import '../../core/browser_files.dart';
import '../../l10n/admin_strings.dart';
import '../../routing/admin_routes.dart';
import '../common/invite_share_dialog.dart';
import 'add_staff_dialog.dart';
import 'edit_staff_dialog.dart';
import 'staff_access_tabs.dart';

/// A staff member's invitation link with Copy link, WhatsApp and Email, the
/// message written in the admin's language.
Future<void> showStaffInviteShare(
  BuildContext context,
  StaffMember member,
  String link,
) {
  final l10n = AbraLocalizations.of(context);
  return showInviteShareDialog(
    context,
    title: l10n.text(AdminStrings.staffShareTitle),
    link: link,
    message: l10n.text(AdminStrings.staffShareMessage, <String, Object?>{
      'name': member.name,
      'role': member.roleLabel,
      'link': link,
    }),
    emailSubject: l10n.text(AdminStrings.staffShareSubject),
    emailTo: member.email,
  );
}

// ===== 1. MODELS ====================================================================

class StaffMember {
  StaffMember({
    required this.id,
    required this.name,
    required this.email,
    required this.role,
    required this.roleName,
    required this.status,
    required this.mfa,
    this.phone,
    this.lastSeen,
    this.overrides = 0,
    this.inviteUrl,
  });

  factory StaffMember.fromJson(Map<String, dynamic> json) => StaffMember(
        id: '${json['id']}',
        name: '${json['name'] ?? ''}',
        email: '${json['email'] ?? ''}',
        phone: json['phone'] is String && (json['phone'] as String).isNotEmpty
            ? json['phone'] as String
            : null,
        role: '${json['role'] ?? 'SUPPORT'}',
        roleName: '${json['roleName'] ?? json['role'] ?? ''}',
        status: '${json['status'] ?? 'ACTIVE'}',
        mfa: json['mfa'] == true,
        overrides: (json['overrides'] as num?)?.toInt() ?? 0,
        lastSeen: json['lastSeen'] != null
            ? DateTime.tryParse('${json['lastSeen']}')?.toLocal()
            : null,
        inviteUrl: json['inviteUrl'] is String
            ? json['inviteUrl'] as String
            : null,
      );

  final String id;
  String name;
  final String email;

  /// Phone / WhatsApp number in E.164 form (+919876543210); null for older staff.
  final String? phone;
  String role;
  String roleName;
  String status;
  bool mfa;
  DateTime? lastSeen;
  int overrides;

  /// The set-password link, only in the answer to an invite (never listed).
  final String? inviteUrl;

  String get roleLabel => roleName.isNotEmpty ? roleName : role;
}

class StaffRole {
  const StaffRole({required this.key, required this.name});

  factory StaffRole.fromJson(Map<String, dynamic> json) => StaffRole(
        key: '${json['key'] ?? ''}',
        name: '${json['name'] ?? json['key'] ?? ''}',
      );

  final String key;
  final String name;
}

class StaffPage {
  const StaffPage({
    required this.items,
    required this.page,
    required this.pageSize,
    required this.total,
  });

  final List<StaffMember> items;
  final int page;
  final int pageSize;
  final int total;
}

class StaffQuery {
  const StaffQuery({
    this.search = '',
    this.role = 'ALL',
    this.status = 'ALL',
    this.page = 1,
    this.pageSize = 15,
  });

  final String search;
  final String role;
  final String status;
  final int page;
  final int pageSize;

  StaffQuery copyWith({
    String? search,
    String? role,
    String? status,
    int? page,
    int? pageSize,
  }) =>
      StaffQuery(
        search: search ?? this.search,
        role: role ?? this.role,
        status: status ?? this.status,
        page: page ?? this.page,
        pageSize: pageSize ?? this.pageSize,
      );

  Map<String, String> queryParameters() => <String, String>{
        if (search.trim().isNotEmpty) 'search': search.trim(),
        if (role != 'ALL') 'role': role,
        if (status != 'ALL') 'status': status,
        'page': '$page',
        'pageSize': '$pageSize',
      };

  @override
  bool operator ==(Object other) =>
      other is StaffQuery &&
      other.search == search &&
      other.role == role &&
      other.status == status &&
      other.page == page &&
      other.pageSize == pageSize;

  @override
  int get hashCode => Object.hash(search, role, status, page, pageSize);
}

class StaffInvitationPreview {
  const StaffInvitationPreview({
    required this.name,
    required this.email,
    required this.roleKey,
    required this.roleName,
  });

  factory StaffInvitationPreview.fromJson(Map<String, dynamic> json) =>
      StaffInvitationPreview(
        name: '${json['name'] ?? ''}',
        email: '${json['email'] ?? ''}',
        roleKey: '${json['roleKey'] ?? ''}',
        roleName: '${json['roleName'] ?? json['roleKey'] ?? ''}',
      );

  final String name;
  final String email;
  final String roleKey;
  final String roleName;
}

// ===== 2. API SERVICE & PROVIDERS ===================================================

class StaffAdminApi {
  StaffAdminApi(this._client);
  final ApiClient _client;

  Future<StaffPage> list(StaffQuery query) async {
    final response = await _client.get(
      'admin/staff',
      query: query.queryParameters(),
    );
    final pageInfo = response.page;
    final items = response.decodeList(
      (json) => StaffMember.fromJson(Map<String, dynamic>.from(json)),
    );
    return StaffPage(
      items: items,
      page: pageInfo?.page ?? query.page,
      pageSize: pageInfo?.pageSize ?? query.pageSize,
      total: pageInfo?.total ?? items.length,
    );
  }

  Future<StaffMember> get(String id) async {
    final response = await _client.get('admin/staff/$id');
    return response.decodeObject(
      (json) => StaffMember.fromJson(Map<String, dynamic>.from(json)),
    );
  }

  /// Creates an active staff account with [password] (no email is sent).
  /// The answer never holds the password.
  Future<StaffMember> create({
    required String name,
    required String email,
    required String phone,
    required String role,
    required String password,
    required bool mustChangePassword,
  }) async {
    final response = await _client.post(
      'admin/staff',
      body: <String, Object?>{
        'name': name,
        'email': email,
        'phone': phone,
        'role': role,
        'password': password,
        'mustChangePassword': mustChangePassword,
      },
    );
    return response.decodeObject(
      (json) => StaffMember.fromJson(Map<String, dynamic>.from(json)),
    );
  }

  Future<StaffMember> update(
    String id, {
    String? name,
    String? role,
  }) async {
    final body = <String, Object?>{};
    if (name != null) body['name'] = name;
    if (role != null) body['role'] = role;
    final response = await _client.patch(
      'admin/staff/$id',
      body: body,
    );
    return response.decodeObject(
      (json) => StaffMember.fromJson(Map<String, dynamic>.from(json)),
    );
  }

  /// Gives a staff member a new password (POST admin/staff/:id/password).
  /// The server stores only its hash and signs the person out everywhere;
  /// the answer never holds the password.
  Future<void> setPassword(
    String id, {
    required String password,
    required bool mustChangePassword,
  }) async {
    await _client.post(
      'admin/staff/$id/password',
      body: <String, Object?>{
        'password': password,
        'mustChangePassword': mustChangePassword,
      },
    );
  }

  /// Makes a fresh link (the old one stops working); returns it.
  Future<String?> resend(String id) async {
    final response = await _client.post('admin/staff/$id/resend');
    final link = response.decodeObject((json) => json['inviteUrl']);
    return link is String && link.isNotEmpty ? link : null;
  }

  Future<StaffMember> deactivate(String id, {String? reason}) async {
    final response = await _client.post(
      'admin/staff/$id/deactivate',
      body: <String, Object?>{
        if (reason != null && reason.isNotEmpty) 'reason': reason,
      },
    );
    return response.decodeObject(
      (json) => StaffMember.fromJson(Map<String, dynamic>.from(json)),
    );
  }

  Future<StaffMember> activate(String id, {String? reason}) async {
    final response = await _client.post(
      'admin/staff/$id/activate',
      body: <String, Object?>{
        if (reason != null && reason.isNotEmpty) 'reason': reason,
      },
    );
    return response.decodeObject(
      (json) => StaffMember.fromJson(Map<String, dynamic>.from(json)),
    );
  }

  Future<Uint8List> export(StaffQuery query, String format) {
    final params = Map<String, String>.from(query.queryParameters())
      ..['format'] = format;
    final uri = Uri(queryParameters: params);
    return _client.getBytes('admin/staff/export?${uri.query}');
  }

  Future<StaffInvitationPreview> inspectInvitation(String token) async {
    final response = await _client.post(
      'staff-invitations/inspect',
      body: {'token': token},
    );
    return response.decodeObject(
      (json) => StaffInvitationPreview.fromJson(Map<String, dynamic>.from(json)),
    );
  }

  Future<void> acceptInvitation({
    required String token,
    required String password,
  }) async {
    await _client.post(
      'staff-invitations/accept',
      body: {
        'token': token,
        'password': password,
      },
    );
  }

  Future<List<StaffRole>> roles() async {
    final response = await _client.get('admin/staff/roles');
    return response.decodeList(
      (json) => StaffRole.fromJson(Map<String, dynamic>.from(json)),
    );
  }
}

final staffApiProvider = Provider<StaffAdminApi>(
  (ref) => StaffAdminApi(ref.watch(appDependenciesProvider).apiClient),
);

final staffRolesProvider = FutureProvider<List<StaffRole>>(
  (ref) => ref.watch(staffApiProvider).roles(),
);

class StaffQueryNotifier extends Notifier<StaffQuery> {
  @override
  StaffQuery build() => const StaffQuery();

  void set(StaffQuery next) {
    state = next;
  }
}

final staffQueryProvider =
    NotifierProvider<StaffQueryNotifier, StaffQuery>(StaffQueryNotifier.new);

final staffListFutureProvider = FutureProvider.family<StaffPage, StaffQuery>(
  (ref, query) => ref.watch(staffApiProvider).list(query),
);

// ===== 3. MAIN STAFF SCREEN =========================================================

class StaffAdminManageScreen extends ConsumerStatefulWidget {
  const StaffAdminManageScreen({super.key});

  @override
  ConsumerState<StaffAdminManageScreen> createState() =>
      _StaffAdminManageScreenState();
}

class _StaffAdminManageScreenState extends ConsumerState<StaffAdminManageScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final _searchController = TextEditingController();

  static const _defaultRoles = [
    StaffRole(key: 'SUPER_ADMIN', name: 'Super Admin'),
    StaffRole(key: 'ADMIN', name: 'Admin'),
    StaffRole(key: 'SUPPORT', name: 'Support'),
    StaffRole(key: 'ACCOUNTS', name: 'Accounts'),
  ];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = ref.watch(staffQueryProvider);
    final staffAsync = ref.watch(staffListFutureProvider(query));
    final rolesAsync = ref.watch(staffRolesProvider);
    final rolesList = rolesAsync.value ?? _defaultRoles;

    final totalCount = staffAsync.value?.total ?? 0;

    return Scaffold(
      backgroundColor: Colors.grey.shade50,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Tab Bar
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.grey.shade200),
              ),
              child: TabBar(
                controller: _tabController,
                labelColor: AbraColors.blue,
                unselectedLabelColor: Colors.grey.shade600,
                indicatorColor: AbraColors.blue,
                indicatorWeight: 3,
                tabs: [
                  Tab(text: 'Staff ($totalCount)'),
                  const Tab(text: 'Permission matrix'),
                  const Tab(text: 'Sessions'),
                ],
                onTap: (_) => setState(() {}),
              ),
            ),
            const SizedBox(height: 20),

            IndexedStack(
              index: _tabController.index,
              children: [
                _buildStaffListTab(context, query, staffAsync, rolesList),
                const AccessMatrixTab(),
                const StaffSessionsTab(),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStaffListTab(
    BuildContext context,
    StaffQuery query,
    AsyncValue<StaffPage> staffAsync,
    List<StaffRole> rolesList,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AbraFilterBar(
          filters: [
            AbraFilterSearch(
              controller: _searchController,
              hint: 'Search name or email…',
              onChanged: (_) {},
              onSubmitted: (value) {
                ref.read(staffQueryProvider.notifier).set(
                      query.copyWith(search: value, page: 1),
                    );
              },
            ),
            AbraFilterDropdown<String>(
              label: 'Role',
              value: query.role == 'ALL' ? '' : query.role,
              width: 170,
              items: <String?, String>{
                '': 'All roles',
                for (final r in rolesList) r.key: r.name,
              },
              onChanged: (v) => ref.read(staffQueryProvider.notifier).set(
                    query.copyWith(role: (v == null || v.isEmpty) ? 'ALL' : v, page: 1),
                  ),
            ),
            AbraFilterDropdown<String>(
              label: 'Status',
              value: query.status == 'ALL' ? '' : query.status,
              width: 170,
              items: const <String?, String>{
                '': 'All statuses',
                'ACTIVE': 'Active',
                'INVITED': 'Invited',
                'DEACTIVATED': 'Deactivated',
              },
              onChanged: (v) => ref.read(staffQueryProvider.notifier).set(
                    query.copyWith(status: (v == null || v.isEmpty) ? 'ALL' : v, page: 1),
                  ),
            ),
          ],
          onClear: (query.search.isNotEmpty || query.role != 'ALL' || query.status != 'ALL')
              ? () {
                  _searchController.clear();
                  ref.read(staffQueryProvider.notifier).set(const StaffQuery());
                }
              : null,
          actions: [
            AbraBarButton.export(
              key: const Key('staffExportExcel'),
              onPressed: () => _exportCsv(context, query),
            ),
            AbraBarButton.create(
              label: 'Add staff',
              icon: Icons.person_add,
              onPressed: () => _openAddStaffModal(context, rolesList: rolesList),
            ),
          ],
          chips: AbraFilterChips(
            chips: [
              if (query.search.trim().isNotEmpty)
                AbraFilterChipData('Search', query.search.trim()),
              if (query.role != 'ALL')
                AbraFilterChipData(
                  'Role',
                  rolesList
                          .where((r) => r.key == query.role)
                          .map((r) => r.name)
                          .firstOrNull ??
                      query.role,
                ),
              if (query.status != 'ALL')
                AbraFilterChipData('Status', query.status),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Full-width square table
        AbraTableFrame(
          child: staffAsync.when(
            loading: () => const Padding(
              padding: EdgeInsets.all(40),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (err, _) => Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                children: [
                  const Icon(Icons.error_outline, color: Colors.red, size: 36),
                  const SizedBox(height: 8),
                  Text(
                    'Failed to load staff list: $err',
                    style: const TextStyle(color: Colors.red),
                  ),
                  const SizedBox(height: 12),
                  ElevatedButton(
                    onPressed: () => ref.refresh(staffListFutureProvider(query)),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
            data: (page) {
              if (page.items.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.all(40),
                  child: Center(
                    child: Text(
                      'No staff members found matching the criteria.',
                      style: TextStyle(color: Colors.grey),
                    ),
                  ),
                );
              }

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LayoutBuilder(
                    builder: (context, box) => SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minWidth: box.maxWidth),
                        child: AbraGridTable(
                          table: DataTable(
                            // Room for name, email and phone in the Person cell
                            dataRowMaxHeight: 64,
                            columns: const [
                              DataColumn(label: Text('Person')),
                              DataColumn(label: Text('Role')),
                              DataColumn(label: Text('Two-step')),
                              DataColumn(label: Text('Status')),
                              DataColumn(label: Text('Overrides')),
                              DataColumn(label: Text('Last seen')),
                              DataColumn(label: Text('Actions')),
                            ],
                        rows: page.items.map((s) {
                          return DataRow(
                            cells: [
                              DataCell(
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(
                                      s.name,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.bold),
                                    ),
                                    Text(
                                      s.email,
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: Colors.grey.shade600,
                                      ),
                                    ),
                                    if (s.phone != null)
                                      Text(
                                        s.phone!,
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: Colors.grey.shade600,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              DataCell(
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.blue.shade50,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    s.roleLabel,
                                    style: const TextStyle(
                                      color: AbraColors.blue,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 11,
                                    ),
                                  ),
                                ),
                              ),
                              DataCell(
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: s.mfa
                                        ? Colors.green.shade50
                                        : Colors.red.shade50,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    s.mfa ? 'On' : 'Off',
                                    style: TextStyle(
                                      color: s.mfa
                                          ? Colors.green.shade800
                                          : Colors.red.shade800,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 11,
                                    ),
                                  ),
                                ),
                              ),
                              DataCell(_buildStatusBadge(s.status)),
                              DataCell(
                                Text(s.overrides > 0
                                    ? '${s.overrides} custom'
                                    : '-'),
                              ),
                              DataCell(
                                Text(
                                  s.lastSeen != null
                                      ? DateFormat('MMM dd, hh:mm a')
                                          .format(s.lastSeen!)
                                      : '-',
                                ),
                              ),
                              DataCell(
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      icon: const Icon(Icons.edit_outlined,
                                          size: 16),
                                      tooltip: 'Edit',
                                      onPressed: () =>
                                          _openEditStaffModal(context, member: s, rolesList: rolesList),
                                    ),
                                    if (s.status == 'ACTIVE')
                                      TextButton(
                                        onPressed: () =>
                                            _confirmDeactivate(context, s),
                                        style: TextButton.styleFrom(
                                          foregroundColor: Colors.red.shade700,
                                        ),
                                        child: const Text('Deactivate'),
                                      )
                                    else if (s.status == 'DEACTIVATED')
                                      TextButton(
                                        onPressed: () =>
                                            _confirmActivate(context, s),
                                        style: TextButton.styleFrom(
                                          foregroundColor: Colors.green.shade700,
                                        ),
                                        child: const Text('Activate'),
                                      )
                                    else if (s.status == 'INVITED')
                                      TextButton(
                                        onPressed: () => _resendInvite(context, s),
                                        style: TextButton.styleFrom(
                                          foregroundColor: AbraColors.blue,
                                        ),
                                        child: const Text('Resend invite'),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          );
                        }).toList(),
                      ),
                    ),
                    ),
                    ),
                    ),
                    // Paging controls footer
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      child: Row(
                        children: [
                          Text(
                            '${page.total} staff',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.grey.shade600,
                            ),
                          ),
                          const Spacer(),
                          IconButton(
                            icon: const Icon(Icons.chevron_left, size: 20),
                            onPressed: page.page > 1
                                ? () {
                                    ref.read(staffQueryProvider.notifier).set(
                                          query.copyWith(page: page.page - 1),
                                        );
                                  }
                                : null,
                          ),
                          Text(
                            'Page ${page.page} of ${((page.total - 1) ~/ page.pageSize) + 1}',
                            style: const TextStyle(fontSize: 12),
                          ),
                          IconButton(
                            icon: const Icon(Icons.chevron_right, size: 20),
                            onPressed: (page.page * page.pageSize) < page.total
                                ? () {
                                    ref.read(staffQueryProvider.notifier).set(
                                          query.copyWith(page: page.page + 1),
                                        );
                                  }
                                : null,
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
        ),
      ],
    );
  }

  Future<void> _exportCsv(BuildContext context, StaffQuery query) async {
    try {
      final bytes = await ref.read(staffApiProvider).export(query, 'csv');
      downloadBytesFile(
        AbraExcel.fileName('staff'),
        AbraExcel.fromCsv(utf8.decode(bytes, allowMalformed: true)),
        mimeType: AbraExcel.mimeType,
      );
      if (context.mounted) {
        AbraToast.success(context, 'Staff list downloaded (Excel)');
      }
    } catch (e) {
      if (context.mounted) {
        AbraToast.error(context, 'Failed to download staff export: $e');
      }
    }
  }

  /// Add staff: the account is made at once with the password typed in (no
  /// invitation email); the dialog then offers WhatsApp, Share and Copy.
  Future<void> _openAddStaffModal(
    BuildContext context, {
    required List<StaffRole> rolesList,
  }) async {
    await showAddStaffDialog(context, roles: rolesList);
    // Done (or Esc after creating) closes the dialog: show the new person
    ref.invalidate(staffListFutureProvider);
  }

  /// Edit staff: name and role, and optionally a new password; a new
  /// password ends with the same WhatsApp / Share / Copy summary as Add staff.
  Future<void> _openEditStaffModal(
    BuildContext context, {
    required StaffMember member,
    required List<StaffRole> rolesList,
  }) async {
    final result = await showEditStaffDialog(context, member: member, roles: rolesList);
    if (result == EditStaffResult.cancelled) return;
    ref.invalidate(staffListFutureProvider);
    if (result == EditStaffResult.updated && context.mounted) {
      AbraToast.success(context, 'Staff member updated');
    }
  }

  void _confirmDeactivate(BuildContext context, StaffMember member) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text('Deactivate ${member.name}'),
        content: const Text(
          'They are signed out at once and cannot sign in.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.of(ctx).pop();
              try {
                await ref.read(staffApiProvider).deactivate(member.id);
                ref.invalidate(staffListFutureProvider);
                if (context.mounted) {
                  AbraToast.success(context, 'Deactivated ${member.name}');
                }
              } catch (e) {
                String msg = 'Failed to deactivate: $e';
                if (e.toString().contains('at least one active Super Admin') ||
                    e.toString().contains('Keep at least one active Super Admin')) {
                  msg = 'Keep at least one active Super Admin';
                } else if (e.toString().contains('own account')) {
                  msg = 'You cannot deactivate your own account';
                }
                if (context.mounted) {
                  AbraToast.error(context, msg);
                }
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red.shade700,
              foregroundColor: Colors.white,
            ),
            child: const Text('Deactivate'),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmActivate(BuildContext context, StaffMember member) async {
    try {
      await ref.read(staffApiProvider).activate(member.id);
      ref.invalidate(staffListFutureProvider);
      if (context.mounted) {
        AbraToast.success(context, 'Activated ${member.name}');
      }
    } catch (e) {
      if (context.mounted) {
        AbraToast.error(context, 'Failed to activate: $e');
      }
    }
  }

  Future<void> _resendInvite(BuildContext context, StaffMember member) async {
    try {
      final link = await ref.read(staffApiProvider).resend(member.id);
      if (context.mounted) {
        AbraToast.success(context, 'Invitation resent to ${member.email}');
        if (link != null) await showStaffInviteShare(context, member, link);
      }
    } catch (e) {
      if (context.mounted) {
        AbraToast.error(context, 'Failed to resend invitation: $e');
      }
    }
  }




  Widget _buildStatusBadge(String status) {
    Color bg;
    Color fg;
    switch (status) {
      case 'ACTIVE':
        bg = Colors.green.shade50;
        fg = Colors.green.shade800;
        break;
      case 'INVITED':
        bg = Colors.blue.shade50;
        fg = AbraColors.blue;
        break;
      case 'DEACTIVATED':
      default:
        bg = Colors.red.shade50;
        fg = Colors.red.shade800;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        status,
        style: TextStyle(
          color: fg,
          fontWeight: FontWeight.bold,
          fontSize: 11,
        ),
      ),
    );
  }
}

// ===== 4. SET PASSWORD SCREEN FOR INVITED STAFF =====================================

class StaffSetPasswordScreen extends ConsumerStatefulWidget {
  const StaffSetPasswordScreen({required this.token, super.key});
  final String token;

  @override
  ConsumerState<StaffSetPasswordScreen> createState() =>
      _StaffSetPasswordScreenState();
}

class _StaffSetPasswordScreenState extends ConsumerState<StaffSetPasswordScreen> {
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  bool _obscure = true;
  bool _submitting = false;
  String? _error;
  bool _success = false;

  StaffInvitationPreview? _preview;
  bool _loading = true;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _inspect();
  }

  @override
  void dispose() {
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _inspect() async {
    if (widget.token.isEmpty) {
      setState(() {
        _loading = false;
        _loadError = 'This invitation link is missing a valid token.';
      });
      return;
    }

    try {
      final preview =
          await ref.read(staffApiProvider).inspectInvitation(widget.token);
      setState(() {
        _preview = preview;
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _loading = false;
        _loadError = 'This invitation link is not valid or has expired.';
      });
    }
  }

  Future<void> _submit() async {
    final password = _passwordController.text;
    final confirm = _confirmPasswordController.text;

    if (password.length < 10) {
      setState(() => _error = 'Password must be at least 10 characters.');
      return;
    }
    if (password != confirm) {
      setState(() => _error = 'Passwords do not match.');
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      await ref.read(staffApiProvider).acceptInvitation(
            token: widget.token,
            password: password,
          );
      setState(() {
        _submitting = false;
        _success = true;
      });
    } catch (e) {
      setState(() {
        _submitting = false;
        _error = 'Failed to set password: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey.shade100,
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Card(
              elevation: 2,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: _buildBody(context),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_loading) {
      return const Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircularProgressIndicator(),
          SizedBox(height: 16),
          Text('Checking invitation...'),
        ],
      );
    }

    if (_loadError != null) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.link_off, color: Colors.red, size: 48),
          const SizedBox(height: 16),
          const Text(
            'Invalid Invitation Link',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Text(
            _loadError!,
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey.shade700),
          ),
          const SizedBox(height: 24),
          ElevatedButton(
            onPressed: () => context.go(AdminRoutes.signIn),
            style: ElevatedButton.styleFrom(
              backgroundColor: AbraColors.blue,
              foregroundColor: Colors.white,
            ),
            child: const Text('Back to Sign In'),
          ),
        ],
      );
    }

    if (_success) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.check_circle_outline, color: Colors.green, size: 54),
          const SizedBox(height: 16),
          const Text(
            'Account Activated',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Text(
            'Your password has been set. You can now sign in to the Abra Travels admin portal.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey.shade700),
          ),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () => context.go(AdminRoutes.signIn),
              style: ElevatedButton.styleFrom(
                backgroundColor: AbraColors.blue,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              child: const Text('Sign in now'),
            ),
          ),
        ],
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Join Abra Travels Staff',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
            color: AbraColors.navy,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Welcome ${_preview?.name}! Set a password for your account (${_preview?.email}) as ${_preview?.roleName}.',
          style: TextStyle(fontSize: 13, color: Colors.grey.shade700),
        ),
        const SizedBox(height: 20),
        TextField(
          controller: _passwordController,
          obscureText: _obscure,
          decoration: InputDecoration(
            labelText: 'New password',
            hintText: 'At least 10 characters',
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(
              icon: Icon(
                _obscure ? Icons.visibility : Icons.visibility_off,
              ),
              onPressed: () => setState(() => _obscure = !_obscure),
            ),
          ),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _confirmPasswordController,
          obscureText: _obscure,
          decoration: const InputDecoration(
            labelText: 'Confirm password',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.blue.shade50,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: Colors.blue.shade200),
          ),
          child: Row(
            children: [
              const Icon(Icons.shield_outlined,
                  color: AbraColors.blue, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Password must be at least 10 characters and cannot contain your name or email. You will set up two-step verification on your first sign in.',
                  style: TextStyle(fontSize: 11, color: Colors.blue.shade900),
                ),
              ),
            ],
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(
            _error!,
            style: const TextStyle(color: Colors.red, fontSize: 12),
          ),
        ],
        const SizedBox(height: 20),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: _submitting ? null : _submit,
            style: ElevatedButton.styleFrom(
              backgroundColor: AbraColors.blue,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            child: _submitting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Text('Set password & activate'),
          ),
        ),
      ],
    );
  }
}
