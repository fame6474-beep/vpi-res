import 'package:flutter/material.dart';
import '../services/audit_service.dart';
import '../theme/app_theme.dart';

class AuditLogsScreen extends StatefulWidget {
  const AuditLogsScreen({super.key});

  @override
  State<AuditLogsScreen> createState() => _AuditLogsScreenState();
}

class _AuditLogsScreenState extends State<AuditLogsScreen> {
  final AuditService _audit = AuditService();
  String _filter = 'ALL';
  String _search = '';

  @override
  void initState() {
    super.initState();
    _audit.addListener(_onAuditChanged);
    _audit.init();
  }

  @override
  void dispose() {
    _audit.removeListener(_onAuditChanged);
    super.dispose();
  }

  void _onAuditChanged() {
    if (mounted) setState(() {});
  }

  IconData _getIconForAction(String action) {
    if (action.contains('LOGIN')) return Icons.login_rounded;
    if (action.contains('LOGOUT')) return Icons.logout_rounded;
    if (action.contains('APP_OPENED')) return Icons.open_in_browser_rounded;
    if (action.contains('SESSION_CLOSED')) return Icons.exit_to_app_rounded;
    if (action.contains('CHECKIN')) return Icons.vpn_key_rounded;
    if (action.contains('RATE') || action.contains('HAPPY_HOUR')) {
      return Icons.shield_outlined;
    }
    if (action.contains('HOUSEKEEPING')) return Icons.cleaning_services_outlined;
    if (action.contains('NIGHT_AUDIT') || action.contains('SHIFT')) {
      return Icons.receipt_long_outlined;
    }
    if (action.contains('STOCK')) return Icons.inventory_2_outlined;
    if (action.contains('REFUND') || action.contains('DISCOUNT') || action.contains('COMP')) {
      return Icons.payments_outlined;
    }
    if (action.contains('POS_')) return Icons.local_bar_outlined;
    return Icons.security_rounded;
  }

  Color _getBadgeColor(String action) {
    if (action.contains('LOGIN') || action.contains('APP_OPENED')) return const Color(0xFF16A34A);
    if (action.contains('SESSION_CLOSED') || action.contains('CANCEL') || action.contains('VOID') || action.contains('REFUND')) {
      return const Color(0xFFEA580C);
    }
    if (action.contains('LOGOUT')) return const Color(0xFF64748B);
    if (action.contains('CHECKIN')) return const Color(0xFF2563EB);
    if (action.contains('RATE') || action.contains('HAPPY_HOUR') || action.contains('DISCOUNT')) {
      return const Color(0xFF7C3AED);
    }
    return AppTheme.primary;
  }

  Color _getBadgeBg(String action) {
    if (action.contains('LOGIN') || action.contains('APP_OPENED')) return const Color(0xFFDCFCE7);
    if (action.contains('SESSION_CLOSED') || action.contains('CANCEL') || action.contains('VOID') || action.contains('REFUND')) {
      return const Color(0xFFFFEDD5);
    }
    if (action.contains('LOGOUT')) return const Color(0xFFF1F5F9);
    if (action.contains('CHECKIN')) return const Color(0xFFDBEAFE);
    if (action.contains('RATE') || action.contains('HAPPY_HOUR') || action.contains('DISCOUNT')) {
      return const Color(0xFFF3E8FF);
    }
    return AppTheme.secondaryContainer;
  }

  @override
  Widget build(BuildContext context) {
    final allLogs = _audit.entries;
    final visible = allLogs.where((log) {
      // Completely hide all superadmin activities from standard Security & Audit Logs screen
      if (log.isSuperAdminActivity) {
        return false;
      }
      if (_filter != 'ALL') {
        if (_filter == 'SESSION' && log.category != 'SESSION' && !log.action.contains('SESSION') && !log.action.contains('LOGIN') && !log.action.contains('LOGOUT')) {
          return false;
        } else if (_filter != 'SESSION' && !log.action.contains(_filter) && log.category != _filter) {
          return false;
        }
      }
      if (_search.trim().isNotEmpty) {
        final q = _search.toLowerCase();
        return log.actor.toLowerCase().contains(q) ||
            log.action.toLowerCase().contains(q) ||
            log.desc.toLowerCase().contains(q) ||
            log.entity.toLowerCase().contains(q);
      }
      return true;
    }).toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1280),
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
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final isNarrow = constraints.maxWidth < 720;
                    return Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 16,
                      runSpacing: 12,
                      children: [
                        ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: isNarrow ? constraints.maxWidth : constraints.maxWidth - 280),
                          child: const Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Security & System Audit Logs', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: AppTheme.textPrimary)),
                              SizedBox(height: 4),
                              Text('Immutable ledger of staff logins, active web sessions, tab closes, keycard issuances, and rate overrides.', style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
                            ],
                          ),
                        ),
                        SizedBox(
                          width: isNarrow ? constraints.maxWidth : 240,
                          child: TextField(
                            onChanged: (v) => setState(() => _search = v),
                            style: const TextStyle(fontSize: 12),
                            decoration: const InputDecoration(
                              prefixIcon: Icon(Icons.search, size: 18, color: AppTheme.textMuted),
                              hintText: 'Search user, action, ID...',
                              contentPadding: EdgeInsets.symmetric(vertical: 8, horizontal: 12),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
          const SizedBox(height: 16),

          Wrap(
            spacing: 8,
            children: [
              {'key': 'ALL', 'label': 'All Events'},
              {'key': 'POS', 'label': 'Bar & Restaurant POS'},
              {'key': 'FINANCIAL', 'label': 'Refunds, Comps & Cash Drops'},
              {'key': 'INVENTORY', 'label': 'Stock & Wastage'},
              {'key': 'SESSION', 'label': 'User Logins & Sessions'},
              {'key': 'CHECKIN', 'label': 'Front Desk & Keycards'},
              {'key': 'RATE', 'label': 'Tariff, Rates & Happy Hour'},
              {'key': 'SECURITY', 'label': 'Security, Voids & Staff PINs'},
              {'key': 'NIGHT_AUDIT', 'label': 'Night Audit & Shift Z-Reports'},
              {'key': 'HOUSEKEEPING', 'label': 'Housekeeping'},
            ].map((item) {
              final k = item['key']!;
              final active = _filter == k;
              return ChoiceChip(
                label: Text(item['label']!, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: active ? Colors.white : AppTheme.textSecondary)),
                selected: active,
                selectedColor: AppTheme.primaryContainer,
                backgroundColor: AppTheme.surface,
                onSelected: (_) => setState(() => _filter = k),
              );
            }).toList(),
          ),
          const SizedBox(height: 16),

          if (visible.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(40),
              decoration: BoxDecoration(
                color: AppTheme.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppTheme.border),
              ),
              child: const Column(
                children: [
                  Icon(Icons.shield_outlined, size: 40, color: Color(0xFF94A3B8)),
                  SizedBox(height: 12),
                  Text('No audit records match the current filter', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppTheme.textPrimary)),
                ],
              ),
            )
          else
            Container(
              decoration: BoxDecoration(
                color: AppTheme.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppTheme.border),
              ),
              child: ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: visible.length,
                separatorBuilder: (_, __) => const Divider(height: 1, color: AppTheme.surfaceContainer),
                itemBuilder: (context, index) {
                  final log = visible[index];
                  final icon = _getIconForAction(log.action);
                  final badgeColor = _getBadgeColor(log.action);
                  final badgeBg = _getBadgeBg(log.action);

                  return Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: badgeBg,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: badgeColor.withValues(alpha: 0.25)),
                          ),
                          child: Icon(icon, size: 18, color: badgeColor),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 8,
                                runSpacing: 4,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: badgeBg,
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(color: badgeColor.withValues(alpha: 0.3)),
                                    ),
                                    child: Text(
                                      log.action.replaceAll('_', ' '),
                                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: badgeColor),
                                    ),
                                  ),
                                  Text(log.time, style: const TextStyle(fontSize: 11, fontFamily: 'monospace', color: AppTheme.textMuted)),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(log.desc, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppTheme.textPrimary)),
                              const SizedBox(height: 3),
                              Text(
                                '${log.actor}   •   ${log.entity}',
                                style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
        ],
          ),
        ),
      ),
    );
  }
}
