import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../pos/models/models.dart' as pos_models;
import '../pos/state/pos_store.dart';
import '../services/api_service.dart';
import '../services/audit_service.dart';
import '../services/auth_service.dart';
import '../services/security_service.dart';
import '../theme/app_theme.dart';

class StaffDirectoryScreen extends StatefulWidget {
  final AuthService auth;
  final void Function(int routeIndex)? onRoleSwitched;

  const StaffDirectoryScreen({
    super.key,
    required this.auth,
    this.onRoleSwitched,
  });

  @override
  State<StaffDirectoryScreen> createState() => _StaffDirectoryScreenState();
}

class _StaffDirectoryScreenState extends State<StaffDirectoryScreen> {
  final ApiService _api = ApiService();
  String _search = '';
  bool _loading = true;
  List<Map<String, dynamic>> _staffList = [];

  @override
  void initState() {
    super.initState();
    _loadStaff();
  }

  Future<void> _loadStaff() async {
    setState(() => _loading = true);
    final rows = await _api.getStaff();
    if (!mounted) return;
    if (rows.isNotEmpty) {
      setState(() {
        _staffList = rows;
        _loading = false;
      });
    } else {
      // Fallback roster if offline
      setState(() {
        _staffList = [
          {
            'id': 'a1',
            'loginId': 'admin 1',
            'name': 'Admin 1 (Owner)',
            'email': 'admin1@varkalapark.com',
            'role': 'MANAGER_ADMIN',
            'department': 'Executive Management & Owners',
            'status': 'ACTIVE',
            'hasPassword': true,
          },
          {
            'id': 'a2',
            'loginId': 'admin 2',
            'name': 'Admin 2 (Owner)',
            'email': 'admin2@varkalapark.com',
            'role': 'MANAGER_ADMIN',
            'department': 'Executive Management & Owners',
            'status': 'ACTIVE',
            'hasPassword': true,
          },
          {
            'id': 'm1',
            'loginId': 'manager',
            'name': 'Resort Manager',
            'email': 'manager@varkalapark.com',
            'role': 'MANAGER',
            'department': 'Property Operations & Revenue',
            'status': 'ACTIVE',
            'hasPassword': true,
          },
          {
            'id': 'r1',
            'loginId': 'reception',
            'name': 'Reception & Housekeeping',
            'email': 'reception@varkalapark.com',
            'role': 'FRONT_DESK',
            'department': 'Front Office & Housekeeping',
            'status': 'ACTIVE',
            'hasPassword': true,
          },
        ];
        _loading = false;
      });
    }
  }

  Future<void> _openUserDialog({Map<String, dynamic>? existing}) async {
    final isEdit = existing != null;
    final loginIdCtrl = TextEditingController(text: existing?['loginId']?.toString() ?? '');
    final nameCtrl = TextEditingController(text: existing?['name']?.toString() ?? '');
    final emailCtrl = TextEditingController(text: existing?['email']?.toString() ?? '');
    final phoneCtrl = TextEditingController(text: existing?['phone']?.toString() ?? '');
    final passwordCtrl = TextEditingController();
    String selectedRole = existing?['role']?.toString() ?? 'FRONT_DESK';
    if (!['MANAGER_ADMIN', 'MANAGER', 'FRONT_DESK'].contains(selectedRole)) {
      selectedRole = 'FRONT_DESK';
    }
    String selectedStatus = existing?['status']?.toString() ?? 'ACTIVE';
    bool showPw = false;
    bool saving = false;
    String? errorMsg;

    try {
      await showDialog(
        context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text(
            isEdit ? 'Edit Account: ${existing['loginId'] ?? existing['name']}' : 'Create New User Account',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (errorMsg != null) ...[
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppTheme.errorRedLight,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(errorMsg!, style: const TextStyle(fontSize: 11.5, color: AppTheme.errorRed, fontWeight: FontWeight.w600)),
                    ),
                    const SizedBox(height: 10),
                  ],
                  const Text('Login ID *', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  TextField(
                    controller: loginIdCtrl,
                    decoration: const InputDecoration(hintText: 'e.g. admin 1, manager, reception'),
                  ),
                  const SizedBox(height: 10),
                  Text(isEdit ? 'Set New Password (leave blank to keep existing)' : 'Password * (min 4 chars)', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  TextField(
                    controller: passwordCtrl,
                    obscureText: !showPw,
                    decoration: InputDecoration(
                      hintText: isEdit ? 'Enter new password to change' : 'Enter password',
                      suffixIcon: IconButton(
                        icon: Icon(showPw ? Icons.visibility_off : Icons.visibility, size: 17),
                        onPressed: () => setModalState(() => showPw = !showPw),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  const Text('Full Name *', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(hintText: 'Display Name'),
                  ),
                  const SizedBox(height: 10),
                  const Text('Role & Access Tier', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  DropdownButtonFormField<String>(
                    initialValue: selectedRole,
                    items: const [
                      DropdownMenuItem(value: 'MANAGER_ADMIN', child: Text('Owner / Admin (Full Control)')),
                      DropdownMenuItem(value: 'MANAGER', child: Text('Manager (Operations, Rates & Settings)')),
                      DropdownMenuItem(value: 'FRONT_DESK', child: Text('Reception & Housekeeping')),
                    ],
                    onChanged: (v) {
                      if (v != null) setModalState(() => selectedRole = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  const Text('Account Status', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  DropdownButtonFormField<String>(
                    initialValue: selectedStatus,
                    items: const [
                      DropdownMenuItem(value: 'ACTIVE', child: Text('Active')),
                      DropdownMenuItem(value: 'ON_LEAVE', child: Text('On Leave')),
                      DropdownMenuItem(value: 'INACTIVE', child: Text('Disabled (Blocked from Login)')),
                    ],
                    onChanged: (v) {
                      if (v != null) setModalState(() => selectedStatus = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  const Text('Email (Optional)', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  TextField(controller: emailCtrl, decoration: const InputDecoration(hintText: 'Auto-generated if blank')),
                  const SizedBox(height: 10),
                  const Text('Phone (Optional)', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  TextField(controller: phoneCtrl, decoration: const InputDecoration(hintText: '+91 98765 43210')),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: saving
                  ? null
                  : () async {
                      if (loginIdCtrl.text.trim().isEmpty || nameCtrl.text.trim().isEmpty) {
                        setModalState(() => errorMsg = 'Login ID and Full Name are required.');
                        return;
                      }
                      if (!isEdit && passwordCtrl.text.trim().isEmpty) {
                        setModalState(() => errorMsg = 'Initial password is required.');
                        return;
                      }
                      if (passwordCtrl.text.trim().isNotEmpty) {
                        final pwErr = SecurityService().validateStrongPassword(passwordCtrl.text.trim());
                        if (pwErr != null) {
                          setModalState(() => errorMsg = pwErr);
                          return;
                        }
                      }
                      setModalState(() {
                        saving = true;
                        errorMsg = null;
                      });

                      String dept = 'Front Office & Housekeeping';
                      if (selectedRole == 'MANAGER_ADMIN') dept = 'Executive Management & Owners';
                      if (selectedRole == 'MANAGER') dept = 'Property Operations & Revenue';

                      final payload = <String, dynamic>{
                        'loginId': loginIdCtrl.text.trim(),
                        'name': nameCtrl.text.trim(),
                        'email': emailCtrl.text.trim(),
                        'phone': phoneCtrl.text.trim(),
                        'role': selectedRole,
                        'department': dept,
                        'status': selectedStatus,
                        if (passwordCtrl.text.trim().isNotEmpty) 'password': passwordCtrl.text.trim(),
                      };

                      if (passwordCtrl.text.trim().isNotEmpty) {
                        await widget.auth.updateStaffPassword(
                          loginId: loginIdCtrl.text.trim(),
                          newPassword: passwordCtrl.text.trim(),
                          staffId: isEdit ? existing['id']?.toString() : null,
                        );
                      }

                      final res = await _api.createOrUpdateStaff(
                        id: isEdit ? existing['id']?.toString() : null,
                        payload: payload,
                      );

                      if (!ctx.mounted) return;
                      if (res['success'] == true) {
                        await AuditService().logEvent(
                          actor: '${widget.auth.currentUser.name} (${widget.auth.currentUser.roleCode})',
                          action: isEdit ? 'STAFF_ACCOUNT_UPDATED' : 'STAFF_ACCOUNT_CREATED',
                          entity: 'Staff • ${loginIdCtrl.text.trim()}',
                          desc: '${isEdit ? "Updated" : "Created"} staff user ${nameCtrl.text.trim()} (${loginIdCtrl.text.trim()}) with role $selectedRole.',
                          category: 'SECURITY',
                        );
                        if (!ctx.mounted) return;
                        Navigator.pop(ctx);
                        await _loadStaff();
                        await widget.auth.syncCurrentSession();
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('Account ${loginIdCtrl.text.trim()} updated successfully.'),
                              backgroundColor: AppTheme.cleanGreen,
                            ),
                          );
                        }
                      } else {
                        setModalState(() {
                          saving = false;
                          errorMsg = res['error']?.toString() ?? 'Failed to save account.';
                        });
                      }
                    },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primaryContainer,
                foregroundColor: Colors.white,
              ),
              child: Text(saving ? 'Saving...' : (isEdit ? 'Save Account & Password' : 'Create User')),
            ),
          ],
        ),
      ),
    );
    } finally {
      loginIdCtrl.dispose();
      nameCtrl.dispose();
      emailCtrl.dispose();
      phoneCtrl.dispose();
      passwordCtrl.dispose();
    }
  }

  Future<void> _deleteUser(Map<String, dynamic> staff) async {
    final targetId = (staff['loginId'] ?? '').toString().trim().toLowerCase().replaceAll(RegExp(r'\s+'), '');
    final currentId = widget.auth.currentUser.loginId.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '');
    if (targetId == currentId && currentId.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Self-deletion blocked: You cannot delete the currently signed-in account.'),
          backgroundColor: AppTheme.errorRed,
        ),
      );
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete User Account?'),
        content: Text("Delete '${staff['loginId'] ?? staff['name']}'? They will no longer be able to sign in."),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.errorRed, foregroundColor: Colors.white),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final res = await _api.deleteStaff(staff['id'].toString());
    if (!mounted) return;
    if (res['success'] == true) {
      await AuditService().logEvent(
        actor: '${widget.auth.currentUser.name} (${widget.auth.currentUser.roleCode})',
        action: 'STAFF_ACCOUNT_DELETED',
        entity: 'Staff • ${staff['loginId'] ?? staff['name']}',
        desc: 'Removed staff account ${staff['loginId'] ?? staff['name']}.',
        category: 'SECURITY',
      );
      _loadStaff();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(res['error']?.toString() ?? 'Cannot delete user'), backgroundColor: AppTheme.errorRed),
      );
    }
  }

  Future<void> _openChangePasswordDialog(Map<String, dynamic> staff) async {
    final newPwCtrl = TextEditingController();
    final confirmPwCtrl = TextEditingController();
    bool showPw = false;
    bool saving = false;
    String? errorMsg;
    final staffName = (staff['name'] ?? staff['loginId'] ?? 'Staff').toString();
    final staffLoginId = (staff['loginId'] ?? '').toString();

    try {
      await showDialog(
        context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppTheme.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(Icons.lock_reset, color: AppTheme.primary, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Change Password', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                    Text('$staffName ($staffLoginId)', style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary, fontWeight: FontWeight.normal)),
                  ],
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (errorMsg != null) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppTheme.errorRedLight,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppTheme.errorRed.withValues(alpha: 0.3)),
                    ),
                    child: Text(errorMsg!, style: const TextStyle(fontSize: 11.5, color: AppTheme.errorRed, fontWeight: FontWeight.w600)),
                  ),
                  const SizedBox(height: 12),
                ],
                const Text('New Password * (min 4 chars)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                TextField(
                  controller: newPwCtrl,
                  obscureText: !showPw,
                  style: const TextStyle(fontSize: 13),
                  decoration: InputDecoration(
                    hintText: 'Enter new password',
                    suffixIcon: IconButton(
                      icon: Icon(showPw ? Icons.visibility_off : Icons.visibility, size: 18),
                      onPressed: () => setModalState(() => showPw = !showPw),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                const Text('Confirm New Password *', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                TextField(
                  controller: confirmPwCtrl,
                  obscureText: !showPw,
                  style: const TextStyle(fontSize: 13),
                  decoration: const InputDecoration(
                    hintText: 'Re-enter new password',
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceLow,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppTheme.border),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.info_outline, size: 14, color: AppTheme.textSecondary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'The new password will be immediately active for "$staffLoginId" to sign in.',
                          style: const TextStyle(fontSize: 10.5, color: AppTheme.textSecondary),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: saving
                  ? null
                  : () async {
                      final p1 = newPwCtrl.text.trim();
                      final p2 = confirmPwCtrl.text.trim();
                      if (p1.isEmpty) {
                        setModalState(() => errorMsg = 'Please enter a new password.');
                        return;
                      }
                      if (p1.length < 4) {
                        setModalState(() => errorMsg = 'Password must be at least 4 characters.');
                        return;
                      }
                      if (p1 != p2) {
                        setModalState(() => errorMsg = 'Passwords do not match.');
                        return;
                      }

                      setModalState(() {
                        saving = true;
                        errorMsg = null;
                      });

                      await widget.auth.updateStaffPassword(
                        loginId: staffLoginId,
                        newPassword: p1,
                        staffId: staff['id']?.toString(),
                      );

                      await _api.createOrUpdateStaff(
                        id: staff['id']?.toString(),
                        payload: {
                          'loginId': staffLoginId,
                          'name': staffName,
                          'password': p1,
                        },
                      );

                      if (!ctx.mounted) return;
                      Navigator.pop(ctx);
                      await _loadStaff();

                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('Password for "$staffName" ($staffLoginId) updated successfully!'),
                            backgroundColor: AppTheme.cleanGreen,
                          ),
                        );
                      }
                    },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primary,
                foregroundColor: Colors.white,
              ),
              child: Text(saving ? 'Updating...' : 'Update Password'),
            ),
          ],
        ),
      ),
    );
    } finally {
      newPwCtrl.dispose();
      confirmPwCtrl.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _staffList.where((u) {
      final role = (u['role'] ?? '').toString();
      final loginId = (u['loginId'] ?? '').toString().toLowerCase();
      // Super Admin is completely hidden from staff directory for all regular staff & admins
      if ((role == 'SUPER_ADMIN' || loginId == 'superadmin') && widget.auth.currentUser.role != UserRole.superAdmin) {
        return false;
      }
      if (_search.trim().isEmpty) return true;
      final q = _search.toLowerCase();
      return (u['name'] ?? '').toString().toLowerCase().contains(q) ||
          (u['loginId'] ?? '').toString().toLowerCase().contains(q) ||
          (u['role'] ?? '').toString().toLowerCase().contains(q) ||
          (u['department'] ?? '').toString().toLowerCase().contains(q);
    }).toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppTheme.border),
            ),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 16,
              runSpacing: 12,
              children: [
                const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Staff Accounts, Login IDs & Passwords', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700, color: AppTheme.textPrimary)),
                    SizedBox(height: 4),
                    Text('Create users, edit Login IDs (admin 1, admin 2, manager, reception), and reset passwords directly in the app.', style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 220,
                      child: TextField(
                        onChanged: (v) => setState(() => _search = v),
                        style: const TextStyle(fontSize: 12),
                        decoration: const InputDecoration(
                          prefixIcon: Icon(Icons.search, size: 18, color: AppTheme.textMuted),
                          hintText: 'Search ID or name...',
                          contentPadding: EdgeInsets.symmetric(vertical: 8, horizontal: 12),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    ElevatedButton.icon(
                      onPressed: () => _openUserDialog(),
                      icon: const Icon(Icons.person_add_alt_1, size: 16),
                      label: const Text('Add User', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primaryContainer,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          if (_loading)
            const Center(child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator()))
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final cols = constraints.maxWidth > 900 ? 3 : (constraints.maxWidth > 560 ? 2 : 1);
                final cardWidth = (constraints.maxWidth - (16 * (cols - 1))) / cols;

                return Wrap(
                  spacing: 16,
                  runSpacing: 16,
                  children: filtered.map((staff) {
                    final isCurrent = widget.auth.currentUser.id == staff['id'];
                    final role = AuthService.parseRole(staff['role']?.toString());
                    final preset = AuthService.presetUsers[role];
                    final status = (staff['status'] ?? 'ACTIVE').toString();
                    final loginId = (staff['loginId'] ?? 'unset').toString();

                    return SizedBox(
                      width: cardWidth,
                      child: Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: AppTheme.surface,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isCurrent ? AppTheme.primaryContainer : AppTheme.border,
                            width: isCurrent ? 1.5 : 1,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 36,
                                        height: 36,
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFF1F5F9),
                                          shape: BoxShape.circle,
                                          border: Border.all(color: const Color(0xFFCBD5E1), width: 1.2),
                                        ),
                                        alignment: Alignment.center,
                                        child: Icon(
                                          preset?.icon ?? Icons.person_outline,
                                          size: 18,
                                          color: const Color(0xFF1E293B),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text((staff['name'] ?? '').toString(), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppTheme.textPrimary), overflow: TextOverflow.ellipsis),
                                            Text(preset?.title ?? (staff['role'] ?? '').toString(), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppTheme.primary)),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: status == 'ACTIVE' ? AppTheme.cleanGreenLight : AppTheme.dirtyAmberLight,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    status,
                                    style: TextStyle(
                                      fontSize: 9,
                                      fontWeight: FontWeight.w800,
                                      color: status == 'ACTIVE' ? AppTheme.cleanGreen : AppTheme.dirtyAmber,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: AppTheme.surfaceLow,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text('Login ID: $loginId', style: const TextStyle(fontSize: 11.5, fontFamily: 'monospace', fontWeight: FontWeight.w700, color: AppTheme.primary)),
                                      const Text('Password Set', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: AppTheme.cleanGreen)),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text('Dept: ${(staff['department'] ?? '').toString()}', style: const TextStyle(fontSize: 10.5, color: AppTheme.textSecondary)),
                                  if ((staff['email'] ?? '').toString().isNotEmpty)
                                    Text('Email: ${staff['email']}', style: const TextStyle(fontSize: 10.5, color: AppTheme.textMuted), overflow: TextOverflow.ellipsis),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: ElevatedButton.icon(
                                    onPressed: () => _openChangePasswordDialog(staff),
                                    icon: const Icon(Icons.lock_reset, size: 14),
                                    label: const Text('Password', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: AppTheme.primary,
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 8),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: OutlinedButton.icon(
                                    onPressed: () => _openUserDialog(existing: staff),
                                    icon: const Icon(Icons.edit_outlined, size: 14),
                                    label: const Text('Edit', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: AppTheme.textPrimary,
                                      side: const BorderSide(color: AppTheme.border),
                                      padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 8),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Builder(
                                  builder: (_) {
                                    final targetId = (staff['loginId'] ?? '').toString().trim().toLowerCase().replaceAll(RegExp(r'\s+'), '');
                                    final currentId = widget.auth.currentUser.loginId.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '');
                                    final isSelf = targetId == currentId && currentId.isNotEmpty;
                                    return IconButton(
                                      onPressed: isSelf ? null : () => _deleteUser(staff),
                                      icon: Icon(
                                        Icons.delete_outline,
                                        size: 18,
                                        color: isSelf ? Colors.grey.shade400 : AppTheme.errorRed,
                                      ),
                                      tooltip: isSelf ? 'Cannot delete currently signed-in user' : 'Delete User',
                                    );
                                  },
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                );
              },
            ),
          const SizedBox(height: 24),
          _buildPosStaffSection(context),
        ],
      ),
    );
  }

  Widget _buildPosStaffSection(BuildContext context) {
    final posStore = context.watch<POSStore>();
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
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Bar & Restaurant POS Staff & Credentials',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                  SizedBox(height: 2),
                  Text(
                    'Manage Bartenders, Cashiers, Waiters & Kitchen KDS staff passwords and roles.',
                    style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                  ),
                ],
              ),
              ElevatedButton.icon(
                onPressed: () => _openPosStaffDialog(context, posStore),
                icon: const Icon(Icons.person_add, size: 16),
                label: const Text('Add POS Staff',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFB45309),
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: posStore.staffAccounts.map((u) {
              return Container(
                width: 280,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppTheme.surfaceLow,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppTheme.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            u.name,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13.5,
                              color: AppTheme.textPrimary,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEF3C7),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            u.role.label,
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF92400E),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      u.email,
                      style: const TextStyle(
                          fontSize: 11, color: AppTheme.textSecondary),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Password: Configured',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.primary,
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TextButton(
                              onPressed: () => _openPosStaffDialog(
                                  context, posStore,
                                  existing: u),
                              child: const Text('Reset Password',
                                  style: TextStyle(fontSize: 11)),
                            ),
                            if (posStore.staffAccounts.length > 1)
                              IconButton(
                                tooltip: 'Remove POS Staff',
                                icon: const Icon(Icons.delete_outline,
                                    size: 16, color: AppTheme.errorRed),
                                onPressed: () => posStore.deleteStaff(u.id),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Future<void> _openPosStaffDialog(BuildContext context, POSStore store,
      {pos_models.AppUser? existing}) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final emailCtrl = TextEditingController(text: existing?.email ?? '');
    final pinCtrl = TextEditingController();
    pos_models.UserRole role = existing?.role ?? pos_models.UserRole.bartender;
    String? errMsg;

    try {
      await showDialog(
        context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(existing == null ? 'Add POS Staff' : 'Edit POS Staff / Reset Password'),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Full Name'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: emailCtrl,
                  decoration: const InputDecoration(labelText: 'Work Email / ID'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: pinCtrl,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: existing == null
                        ? 'Password'
                        : 'New Password (blank = keep)',
                    hintText: existing == null ? 'Min 6 chars (letters + numbers)' : '••••••',
                  ),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<pos_models.UserRole>(
                  initialValue: role,
                  items: pos_models.UserRole.values
                      .map((r) =>
                          DropdownMenuItem(value: r, child: Text(r.label)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setDlg(() => role = v);
                  },
                ),
                if (errMsg != null) ...[
                  const SizedBox(height: 8),
                  Text(errMsg!, style: const TextStyle(color: AppTheme.errorRed, fontSize: 12, fontWeight: FontWeight.w600)),
                ],
              ],
            ),
          ),
          actions: [
            OutlinedButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () {
                if (nameCtrl.text.trim().isEmpty) {
                  setDlg(() => errMsg = 'Name is required.');
                  return;
                }
                final enteredPin = pinCtrl.text.trim();
                String finalPin;
                if (enteredPin.isEmpty && existing != null) {
                  finalPin = existing.pin;
                } else {
                  final pwErr = SecurityService().validateStrongPassword(enteredPin);
                  if (pwErr != null) {
                    setDlg(() => errMsg = pwErr);
                    return;
                  }
                  finalPin = SecurityService().hashSecret(enteredPin);
                }
                final user = pos_models.AppUser(
                  id: existing?.id ??
                      'pos_${DateTime.now().millisecondsSinceEpoch}',
                  name: nameCtrl.text.trim(),
                  email: emailCtrl.text.trim(),
                  role: role,
                  pin: finalPin,
                );
                if (existing != null) {
                  store.updateStaff(user);
                } else {
                  store.addStaff(user);
                }
                Navigator.pop(ctx);
              },
              child: const Text('Save POS Staff'),
            ),
          ],
        ),
      ),
    );
    } finally {
      nameCtrl.dispose();
      emailCtrl.dispose();
      pinCtrl.dispose();
    }
  }
}
