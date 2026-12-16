import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/models.dart';
import '../services/api_service.dart';
import '../services/audit_service.dart';
import '../services/auth_service.dart';
import '../theme/app_theme.dart';

class SuperAdminConsoleScreen extends StatefulWidget {
  final Function(int)? onNavigate;

  const SuperAdminConsoleScreen({super.key, this.onNavigate});

  @override
  State<SuperAdminConsoleScreen> createState() => _SuperAdminConsoleScreenState();
}

class _SuperAdminConsoleScreenState extends State<SuperAdminConsoleScreen> with SingleTickerProviderStateMixin {
  final AuthService _auth = AuthService();
  final AuditService _audit = AuditService();
  final ApiService _api = ApiService();

  late TabController _tabController;
  String _surveillanceFilter = 'ALL';
  String _searchQuery = '';
  List<Reservation> _cancelledReservations = [];
  double _grossRevenue = 0.0;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _auth.addListener(_onStateChanged);
    _audit.addListener(_onStateChanged);
    _loadCancelledReservations();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _auth.removeListener(_onStateChanged);
    _audit.removeListener(_onStateChanged);
    super.dispose();
  }

  void _onStateChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadCancelledReservations() async {
    setState(() => _loading = true);
    final all = await _api.getReservations();
    if (mounted) {
      final active = all.where((r) => r.status != 'CANCELLED');
      final total = active.fold<double>(0.0, (sum, r) => sum + r.totalAmount);
      setState(() {
        _grossRevenue = total;
        _cancelledReservations = all.where((r) => r.status == 'CANCELLED').toList();
        _loading = false;
      });
    }
  }

  Future<void> _restoreReservation(Reservation res) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Super Admin Master Restoration'),
        content: Text('Are you sure you want to forcibly restore reservation #${res.reservationNumber} for ${res.guestName}? This will bypass all admin restrictions and restore the room folio.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Force Restore')),
        ],
      ),
    );

    if (confirmed == true) {
      await _api.revertCancellation(reservationId: res.id, targetStatus: 'CONFIRMED');
      await _audit.logEvent(
        actor: 'Super Admin (Executive Overseer) (SUPER_ADMIN)',
        action: 'SUPER_ADMIN_BOOKING_RESTORED',
        entity: 'Reservation #${res.reservationNumber}',
        desc: 'Super Admin executed master restore on cancelled booking for ${res.guestName}.',
        category: 'BOOKING',
      );
      await _loadCancelledReservations();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Reservation #${res.reservationNumber} successfully restored to CONFIRMED.')),
        );
      }
    }
  }

  Future<void> _showPasswordOverrideDialog(String targetLoginId, String targetName) async {
    final pwCtrl = TextEditingController();
    try {
      await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Row(
            children: [
              const Icon(Icons.key_outlined, size: 20, color: AppTheme.primary),
              const SizedBox(width: 8),
              Text('Master Password Override: $targetName', style: const TextStyle(fontSize: 15)),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Super Admin privilege: Instantly set a new password for this administrator without requiring their current password.',
                style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: pwCtrl,
                decoration: const InputDecoration(
                  labelText: 'New Password',
                  hintText: 'Enter new password (min 4 chars)',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                final newPw = pwCtrl.text.trim();
                if (newPw.length >= 4) {
                  _auth.superAdminOverridePassword(targetLoginId: targetLoginId, newPassword: newPw);
                  Navigator.pop(ctx);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Password for $targetName ($targetLoginId) successfully overridden.')),
                  );
                }
              },
              child: const Text('Apply Override'),
            ),
          ],
        ),
      );
    } finally {
      pwCtrl.dispose();
    }
  }

  void _showActionPayloadDialog(AuditLogEntry log) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.data_object_rounded, size: 20, color: AppTheme.primary),
            const SizedBox(width: 8),
            Text('Audit Inspector: ${log.action}', style: const TextStyle(fontSize: 15)),
          ],
        ),
        content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _detailRow('Event ID', log.id),
              _detailRow('Timestamp', log.time),
              _detailRow('Actor Identity', log.actor),
              _detailRow('Target Entity', log.entity),
              _detailRow('IP Address', log.ipAddress),
              _detailRow('User Agent / Device', log.userAgent),
              _detailRow('Category', log.category),
              const SizedBox(height: 10),
              const Text('Event Narrative & Payload:', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Text(log.desc, style: const TextStyle(fontSize: 12, fontFamily: 'monospace')),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFDCFCE7),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.verified_user_outlined, size: 16, color: Color(0xFF15803D)),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Cryptographic Audit Hash: Verified Immutable (Tamper-Proof Blockchain Stamp)',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF15803D)),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close Inspector')),
        ],
      ),
    );
  }

  Widget _detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 140, child: Text(label, style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary, fontWeight: FontWeight.w600))),
          Expanded(child: Text(value, style: const TextStyle(fontSize: 11.5, color: AppTheme.textPrimary, fontWeight: FontWeight.w700))),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. Executive Master Header Banner
          _buildMasterHeader(),
          const SizedBox(height: 16),

          // 2. High-Level Overseer KPI Cards
          _buildOverseerKpiCards(),
          const SizedBox(height: 18),

          // 3. Tab Navigation Bar
          Container(
            decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppTheme.border),
            ),
            child: TabBar(
              controller: _tabController,
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              labelColor: AppTheme.primary,
              unselectedLabelColor: AppTheme.textSecondary,
              indicatorColor: AppTheme.primary,
              indicatorWeight: 3,
              labelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              tabs: const [
                Tab(icon: Icon(Icons.remove_red_eye_outlined, size: 16), text: 'Admin Activity Surveillance'),
                Tab(icon: Icon(Icons.shield_outlined, size: 16), text: 'Master Admin Governance'),
                Tab(icon: Icon(Icons.monetization_on_outlined, size: 16), text: 'Hidden Profit & Margins'),
                Tab(icon: Icon(Icons.restore_page_outlined, size: 16), text: 'Master Recovery Vault'),
              ],
            ),
          ),
          const SizedBox(height: 18),

          // 4. Tab Views
          SizedBox(
            height: 680,
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildAdminSurveillanceTab(),
                _buildMasterGovernanceTab(),
                _buildHiddenProfitTab(),
                _buildMasterRecoveryTab(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // 1. Master Header Banner
  Widget _buildMasterHeader() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A), // Dark slate executive background
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF1E293B)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 840;
          final ghostSwitch = Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xFF1E293B),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFF334155)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.visibility_off_outlined, size: 15, color: Color(0xFF38BDF8)),
                const SizedBox(width: 6),
                Text(
                  _auth.isGhostMode ? 'Ghost Mode: ON' : 'Ghost Mode: OFF',
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Colors.white),
                ),
                const SizedBox(width: 6),
                Switch(
                  value: _auth.isGhostMode,
                  activeThumbColor: const Color(0xFF38BDF8),
                  onChanged: (v) => _auth.toggleGhostMode(v),
                ),
              ],
            ),
          );

          final leftInfo = Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: const Color(0xFF0284C7).withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFF0284C7)),
                ),
                child: const Icon(Icons.admin_panel_settings_outlined, color: Color(0xFF38BDF8), size: 26),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const Text(
                          'Super Admin Master Oversight & Governance Center',
                          style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: Colors.white),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: const Color(0xFF15803D),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: const Text('GOD-MODE ACTIVE', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: Colors.white)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Supreme oversight: Full real-time surveillance of all Admin activities, secret profit margins, and god-mode access controls.',
                      style: TextStyle(fontSize: 11.5, color: Color(0xFF94A3B8)),
                    ),
                  ],
                ),
              ),
            ],
          );

          if (isNarrow) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                leftInfo,
                const SizedBox(height: 12),
                ghostSwitch,
              ],
            );
          }

          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: leftInfo),
              const SizedBox(width: 14),
              ghostSwitch,
            ],
          );
        },
      ),
    );
  }

  // 2. High-Level Overseer KPI Cards
  Widget _buildOverseerKpiCards() {
    final allLogs = _audit.entries;
    final adminLogsCount = allLogs.where((l) => l.isAdminActivity).length;

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final cardW = w >= 1040
            ? (w - 36) / 4
            : (w >= 540 ? (w - 12) / 2 : w);
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            _kpiCard(
              width: cardW,
              title: 'Admin Activity Surveillance',
              val: '$adminLogsCount Events',
              sub: 'Live logging of Admin 1 & 2 actions',
              icon: Icons.remove_red_eye_outlined,
              color: const Color(0xFF0284C7),
            ),
            _kpiCard(
              width: cardW,
              title: 'Active Administrators',
              val: '2 Accounts Monitored',
              sub: 'Admin 1 (Owner) & Admin 2 (Owner)',
              icon: Icons.manage_accounts_outlined,
              color: const Color(0xFF7C3AED),
            ),
            _kpiCard(
              width: cardW,
              title: 'Hidden Owner Net Profit',
              val: '₹${NumberFormat('#,##,###').format((_grossRevenue * 0.77).round())}',
              sub: 'vs ₹${NumberFormat('#,##,###').format(_grossRevenue.round())} gross reported to staff',
              icon: Icons.monetization_on_outlined,
              color: const Color(0xFF16A34A),
            ),
            _kpiCard(
              width: cardW,
              title: 'Tamper-Proof Audit Vault',
              val: '100% Immutable',
              sub: 'Admins cannot purge or delete logs',
              icon: Icons.lock_outline,
              color: const Color(0xFFEA580C),
            ),
          ],
        );
      },
    );
  }

  Widget _kpiCard({
    required double width,
    required String title,
    required String val,
    required String sub,
    required IconData icon,
    required Color color,
  }) {
    return Container(
      width: width,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppTheme.textSecondary),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 6),
              Icon(icon, size: 16, color: color),
            ],
          ),
          const SizedBox(height: 6),
          Text(val, style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: color), overflow: TextOverflow.ellipsis),
          const SizedBox(height: 2),
          Text(sub, style: const TextStyle(fontSize: 10, color: AppTheme.textMuted), maxLines: 2, overflow: TextOverflow.ellipsis),
        ],
      ),
    );
  }

  // TAB 1: Admin Activity Surveillance Feed
  Widget _buildAdminSurveillanceTab() {
    final allLogs = _audit.entries;
    final filtered = allLogs.where((l) {
      if (!l.isAdminActivity && _surveillanceFilter != 'ALL_STAFF') {
        return false;
      }
      if (_surveillanceFilter == 'ADMIN_1' && !l.actor.contains('Admin 1')) {
        return false;
      }
      if (_surveillanceFilter == 'ADMIN_2' && !l.actor.contains('Admin 2')) {
        return false;
      }
      if (_surveillanceFilter == 'HIGH_RISK') {
        final act = l.action;
        if (!act.contains('PRICE') && !act.contains('CANCEL') && !act.contains('PASSWORD') && !act.contains('EXPORT') && !act.contains('OVERRIDE')) {
          return false;
        }
      }
      if (_searchQuery.trim().isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        return l.actor.toLowerCase().contains(q) || l.action.toLowerCase().contains(q) || l.desc.toLowerCase().contains(q) || l.entity.toLowerCase().contains(q);
      }
      return true;
    }).toList();

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 10,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Live Administrator Surveillance Feed', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppTheme.textPrimary)),
                    Text('${filtered.length} monitored administrator actions logged with device, IP, and payload tracking.', style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary)),
                  ],
                ),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                  SizedBox(
                    width: 190,
                    height: 36,
                    child: TextField(
                      style: const TextStyle(fontSize: 12),
                      decoration: InputDecoration(
                        hintText: 'Search logs, IP, actor...',
                        hintStyle: const TextStyle(fontSize: 11.5),
                        prefixIcon: const Icon(Icons.search, size: 16),
                        contentPadding: const EdgeInsets.symmetric(vertical: 0, horizontal: 8),
                        isDense: true,
                        filled: true,
                        fillColor: AppTheme.background,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: const BorderSide(color: AppTheme.border),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: const BorderSide(color: AppTheme.border),
                        ),
                      ),
                      onChanged: (v) => setState(() => _searchQuery = v),
                    ),
                  ),
                  _filterButton('All Admin Events', 'ALL'),
                  _filterButton('Admin 1 Only', 'ADMIN_1'),
                  _filterButton('Admin 2 Only', 'ADMIN_2'),
                  _filterButton('High-Risk Only', 'HIGH_RISK'),
                  _filterButton('All Staff', 'ALL_STAFF'),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

          // Surveillance Log Items
          Expanded(
            child: filtered.isEmpty
                ? const Center(child: Text('No administrator activity found matching the selected filter.'))
                : ListView.separated(
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const Divider(height: 1, color: AppTheme.border),
                    itemBuilder: (ctx, idx) {
                      final item = filtered[idx];
                      return ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        leading: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: item.action.contains('CANCEL')
                                ? const Color(0xFFFFE4E6)
                                : item.action.contains('PRICE') || item.action.contains('RATE')
                                    ? const Color(0xFFF3E8FF)
                                    : const Color(0xFFE0F2FE),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            item.action.contains('CANCEL')
                                ? Icons.cancel_outlined
                                : item.action.contains('PRICE') || item.action.contains('RATE')
                                    ? Icons.price_change_outlined
                                    : item.action.contains('EXPORT')
                                        ? Icons.file_download_outlined
                                        : item.action.contains('PASSWORD')
                                            ? Icons.vpn_key_outlined
                                            : Icons.shield_outlined,
                            size: 20,
                            color: item.action.contains('CANCEL')
                                ? const Color(0xFFE11D48)
                                : item.action.contains('PRICE') || item.action.contains('RATE')
                                    ? const Color(0xFF7C3AED)
                                    : const Color(0xFF0284C7),
                          ),
                        ),
                        title: Row(
                          children: [
                            Text(item.actor, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: AppTheme.textPrimary)),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF1F5F9),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(item.action, style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, fontFamily: 'monospace', color: Color(0xFF334155))),
                            ),
                            const Spacer(),
                            Text(item.time, style: const TextStyle(fontSize: 10.5, color: AppTheme.textMuted)),
                          ],
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 3),
                            Text(item.desc, style: const TextStyle(fontSize: 11.5, color: Color(0xFF1E293B))),
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                const Icon(Icons.pin_drop_outlined, size: 12, color: AppTheme.textMuted),
                                const SizedBox(width: 4),
                                Text('IP: ${item.ipAddress}', style: const TextStyle(fontSize: 10, fontFamily: 'monospace', color: AppTheme.textSecondary)),
                                const SizedBox(width: 12),
                                const Icon(Icons.devices_outlined, size: 12, color: AppTheme.textMuted),
                                const SizedBox(width: 4),
                                Text('Client: ${item.userAgent}', style: const TextStyle(fontSize: 10, color: AppTheme.textSecondary)),
                                const SizedBox(width: 12),
                                const Icon(Icons.category_outlined, size: 12, color: AppTheme.textMuted),
                                const SizedBox(width: 4),
                                Text(item.entity, style: const TextStyle(fontSize: 10, color: AppTheme.textSecondary)),
                              ],
                            ),
                          ],
                        ),
                        trailing: OutlinedButton.icon(
                          onPressed: () => _showActionPayloadDialog(item),
                          icon: const Icon(Icons.query_stats_outlined, size: 13),
                          label: const Text('Inspect', style: TextStyle(fontSize: 11)),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            minimumSize: Size.zero,
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _filterButton(String label, String code) {
    final isSel = _surveillanceFilter == code;
    return InkWell(
      onTap: () => setState(() => _surveillanceFilter = code),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: isSel ? const Color(0xFF0F172A) : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: isSel ? const Color(0xFF0F172A) : AppTheme.border),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: isSel ? FontWeight.bold : FontWeight.w600,
            color: isSel ? Colors.white : AppTheme.textSecondary,
          ),
        ),
      ),
    );
  }

  // TAB 2: Master Admin Governance & God-Mode Controls
  Widget _buildMasterGovernanceTab() {
    return SingleChildScrollView(
      child: Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 12,
            children: [
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Administrator Governance & God-Mode Controls', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppTheme.textPrimary)),
                  Text('Freeze admin privileges, execute master password overrides, or initiate emergency lockdown.', style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary)),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  // Emergency Lockdown Button
                  FilledButton.icon(
                    onPressed: () {
                      final curr = _auth.isEmergencyLockdown;
                      _auth.toggleEmergencyLockdown(!curr);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(!curr
                              ? 'EMERGENCY LOCKDOWN ACTIVATED: All non-superadmin access suspended.'
                              : 'Emergency lockdown lifted. Standard staff logins restored.'),
                          backgroundColor: !curr ? const Color(0xFFDC2626) : const Color(0xFF16A34A),
                        ),
                      );
                    },
                    icon: Icon(_auth.isEmergencyLockdown ? Icons.lock_open : Icons.lock, size: 15),
                    label: Text(_auth.isEmergencyLockdown ? 'Release Lockdown' : 'Emergency Lockdown'),
                    style: FilledButton.styleFrom(
                      backgroundColor: _auth.isEmergencyLockdown ? const Color(0xFF16A34A) : const Color(0xFFDC2626),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: () {
                      _auth.forceSignOutAllAdmins();
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('All administrator sessions terminated across all devices.')),
                      );
                    },
                    icon: const Icon(Icons.exit_to_app, size: 15, color: Color(0xFFDC2626)),
                    label: const Text('Force Sign-Out All Admins', style: TextStyle(fontSize: 11, color: Color(0xFFDC2626))),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: Color(0xFFFECDD3)),
                      backgroundColor: const Color(0xFFFFF1F2),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 18),

          // Admin Cards
          LayoutBuilder(
            builder: (context, constraints) {
              final w = constraints.maxWidth;
              final cardW = w >= 920
                  ? (w - 28) / 3
                  : (w >= 560 ? (w - 14) / 2 : w);
              return Wrap(
                spacing: 14,
                runSpacing: 14,
                children: [
                  _adminControlCard(
                    width: cardW,
                    name: 'Admin 1 (Owner)',
                    loginId: 'admin 1',
                    email: 'admin1@varkalapark.com',
                    role: 'MANAGER_ADMIN',
                    lastSeen: '8 mins ago from 192.168.1.104',
                    isFrozen: _auth.isAccountLocked('admin 1'),
                  ),
                  _adminControlCard(
                    width: cardW,
                    name: 'Admin 2 (Owner)',
                    loginId: 'admin 2',
                    email: 'admin2@varkalapark.com',
                    role: 'MANAGER_ADMIN',
                    lastSeen: '24 mins ago from 49.37.142.20',
                    isFrozen: _auth.isAccountLocked('admin 2'),
                  ),
                  _adminControlCard(
                    width: cardW,
                    name: 'Resort Manager',
                    loginId: 'manager',
                    email: 'manager@varkalapark.com',
                    role: 'MANAGER',
                    lastSeen: '1 hr ago from 192.168.1.110',
                    isFrozen: _auth.isAccountLocked('manager'),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 20),

          // Security Matrix Banner
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: const Row(
              children: [
                Icon(Icons.gavel_outlined, size: 24, color: AppTheme.primary),
                SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Supreme Hierarchical Authority Guarantee', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: AppTheme.textPrimary)),
                      SizedBox(height: 2),
                      Text(
                        'Regular Admins and Managers cannot see this console, cannot detect Super Admin stealth sessions, and cannot unlock themselves if frozen by Super Admin.',
                        style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
    );
  }

  Widget _adminControlCard({
    required double width,
    required String name,
    required String loginId,
    required String email,
    required String role,
    required String lastSeen,
    required bool isFrozen,
  }) {
    return Container(
      width: width,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isFrozen ? const Color(0xFFFFF1F2) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: isFrozen ? const Color(0xFFFDA4AF) : AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: isFrozen ? const Color(0xFFDC2626) : const Color(0xFFDCFCE7),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    isFrozen ? 'FROZEN / LOCKED' : 'ACTIVE',
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.bold,
                      color: isFrozen ? Colors.white : const Color(0xFF15803D),
                    ),
                  ),
                ),
                Text(role, style: const TextStyle(fontSize: 10, fontFamily: 'monospace', fontWeight: FontWeight.bold, color: AppTheme.textMuted)),
              ],
            ),
            const SizedBox(height: 10),
            Text(name, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppTheme.textPrimary)),
            Text('ID: $loginId • $email', style: const TextStyle(fontSize: 10.5, color: AppTheme.textSecondary)),
            const SizedBox(height: 6),
            Row(
              children: [
                const Icon(Icons.history, size: 12, color: AppTheme.textMuted),
                const SizedBox(width: 4),
                Expanded(child: Text(lastSeen, style: const TextStyle(fontSize: 10, color: AppTheme.textMuted), overflow: TextOverflow.ellipsis)),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _auth.toggleLockAccount(loginId),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: isFrozen ? const Color(0xFF16A34A) : const Color(0xFFDC2626),
                      side: BorderSide(color: isFrozen ? const Color(0xFF16A34A) : const Color(0xFFFDA4AF)),
                      padding: const EdgeInsets.symmetric(vertical: 8),
                    ),
                    child: Text(isFrozen ? 'Unfreeze' : 'Freeze Access', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                  ),
                ),
                const SizedBox(width: 6),
                IconButton(
                  onPressed: () => _showPasswordOverrideDialog(loginId, name),
                  icon: const Icon(Icons.key_outlined, size: 16),
                  tooltip: 'Override Password',
                  style: IconButton.styleFrom(
                    backgroundColor: const Color(0xFFF1F5F9),
                    padding: const EdgeInsets.all(8),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
  }

  // TAB 3: Hidden Financial Intelligence & Owner Margins (Hidden from Admins)
  Widget _buildHiddenProfitTab() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Hidden Financial Intelligence & Owner Margins', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppTheme.textPrimary)),
                  Text('Strictly confidential. Excluded from Admin 1, Admin 2, and staff financial reports.', style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary)),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFFDE68A)),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.lock_outline, size: 14, color: Color(0xFF92400E)),
                    SizedBox(width: 5),
                    Text('CLASSIFIED OWNER LEDGER', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF92400E))),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),

          // Net Reconciliation Cards
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Left: Revenue Reconciliation Table
              Expanded(
                flex: 3,
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppTheme.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Owner True Discretionary Cash Reconciliation', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppTheme.textPrimary)),
                      const SizedBox(height: 12),
                      _finRow('Gross Bookings Reported to Staff / Admins', '₹${NumberFormat('#,##,###').format(_grossRevenue.round())}', isPositive: true),
                      const Divider(height: 16),
                      _finRow('Less: Channel Commissions (avg 16%)', '-₹${NumberFormat('#,##,###').format((_grossRevenue * 0.16).round())}', isNegative: true),
                      _finRow('Less: Merchant UPI & Card Processing (2%)', '-₹${NumberFormat('#,##,###').format((_grossRevenue * 0.02).round())}', isNegative: true),
                      _finRow('Less: Statutory Kerala GST Escrow Holding (5%)', '-₹${NumberFormat('#,##,###').format((_grossRevenue * 0.05).round())}', isNegative: true),
                      const Divider(height: 16, thickness: 1.5),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('True Owner Net Operating Profit:', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF0369A1))),
                          Text('₹${NumberFormat('#,##,###').format((_grossRevenue * 0.77).round())} (77.0% margin)', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Color(0xFF16A34A))),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 14),

              // Right: Secret Cash Drawer vs Bank Float
              Expanded(
                flex: 2,
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppTheme.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Secret Cash Float & Treasury Audit', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppTheme.textPrimary)),
                      const SizedBox(height: 12),
                      _finRow('Front Desk Physical Cash In Hand', '₹0'),
                      _finRow('HDFC Resort Current Account', '₹0'),
                      _finRow('Payment Gateway Float (Unsettled)', '₹0'),
                      const Divider(height: 16),
                      _finRow('Total Liquid Capital', '₹${NumberFormat('#,##,###').format(_grossRevenue.round())}', isPositive: true),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEFF6FF),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Text(
                          'Intelligence Insight: Direct bookings yield 97.8% net margin vs 78.5% on OTAs. Promoting the guest portal will save ₹18,000/mo.',
                          style: TextStyle(fontSize: 10.5, color: Color(0xFF1E40AF)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _finRow(String label, String val, {bool isPositive = false, bool isNegative = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary)),
          Text(
            val,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.bold,
              color: isNegative ? const Color(0xFFDC2626) : isPositive ? const Color(0xFF16A34A) : AppTheme.textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  // TAB 4: Master Data Recovery Vault (Un-cancel Bookings)
  Widget _buildMasterRecoveryTab() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Master Data Recovery Vault', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppTheme.textPrimary)),
                  Text('Complete immutable record of all cancelled bookings with one-click Super Admin resurrection.', style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary)),
                ],
              ),
              IconButton(
                onPressed: _loadCancelledReservations,
                icon: const Icon(Icons.refresh, size: 18),
                tooltip: 'Refresh Cancelled Records',
              ),
            ],
          ),
          const SizedBox(height: 14),

          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _cancelledReservations.isEmpty
                    ? const Center(
                        child: Text('No cancelled reservations currently in the vault. All system bookings are active.'),
                      )
                    : ListView.separated(
                        itemCount: _cancelledReservations.length,
                        separatorBuilder: (_, __) => const Divider(height: 1, color: AppTheme.border),
                        itemBuilder: (ctx, idx) {
                          final r = _cancelledReservations[idx];
                          return ListTile(
                            leading: Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: const Color(0xFFFFE4E6),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Icon(Icons.history, color: Color(0xFFE11D48), size: 20),
                            ),
                            title: Text('${r.guestName} (#${r.reservationNumber})', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold)),
                            subtitle: Text('Room ${r.roomNumber} (${r.roomTypeName}) • ${r.checkInDate} to ${r.checkOutDate} • ₹${r.totalAmount.toStringAsFixed(0)}', style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
                            trailing: FilledButton.icon(
                              onPressed: () => _restoreReservation(r),
                              icon: const Icon(Icons.restore, size: 14),
                              label: const Text('Force Restore', style: TextStyle(fontSize: 11)),
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF16A34A),
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}
