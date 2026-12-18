import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import '../models/models.dart';
import '../services/api_service.dart';
import '../services/audit_service.dart';
import '../services/auth_service.dart';
import '../services/config_service.dart';
import '../theme/app_theme.dart';
import '../utils/csv_exporter.dart';
import '../widgets/agoda_sync_dialog.dart';
import '../widgets/quick_auth_dialog.dart';

class OtaConnectionsScreen extends StatefulWidget {
  const OtaConnectionsScreen({super.key});

  @override
  State<OtaConnectionsScreen> createState() => _OtaConnectionsScreenState();
}

class _OtaConnectionsScreenState extends State<OtaConnectionsScreen> {
  final ApiService _api = ApiService();
  final ConfigService _config = ConfigService();
  final AuthService _auth = AuthService();

  List<OtaChannel> _channels = [];
  bool _loading = true;
  String? _testingId;

  @override
  void initState() {
    super.initState();
    _config.addListener(_onUpdate);
    _auth.addListener(_onUpdate);
    _load();
  }

  void _onUpdate() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final loaded = await _api.getChannelIntegrations();
    await _config.refresh();
    if (!mounted) return;
    setState(() {
      _channels = loaded.isNotEmpty ? loaded : _config.channels;
      _loading = false;
    });
  }

  @override
  void dispose() {
    _config.removeListener(_onUpdate);
    _auth.removeListener(_onUpdate);
    super.dispose();
  }

  Future<void> _runTestPing(OtaChannel ch) async {
    if (!_auth.isAuthenticated || !_auth.canManageOta) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Admin or Manager permission required to run channel sync tests.'),
          backgroundColor: AppTheme.errorRed,
        ),
      );
      return;
    }
    setState(() => _testingId = ch.id);
    final res = await _api.testChannelSync(ch.id);
    if (!mounted) return;
    setState(() => _testingId = null);
    await AuditService().logEvent(
      actor: '${_auth.currentUser.name} (${_auth.currentUser.roleCode})',
      action: res['success'] == true ? 'OTA_SYNC_VERIFIED' : 'OTA_SYNC_FAILED',
      entity: 'Channel • ${ch.name}',
      desc: res['success'] == true
          ? 'Verified sync for ${ch.name} (${res['latencyMs']}ms).'
          : (res['error']?.toString() ?? 'Sync check failed for ${ch.name}.'),
      category: 'SECURITY',
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          res['success'] == true
              ? (res['message']?.toString() ?? '${ch.name} sync verified (${res['latencyMs']}ms)')
              : (res['error']?.toString() ?? 'Diagnostic handshake failed'),
        ),
        backgroundColor: res['success'] == true ? AppTheme.cleanGreen : AppTheme.errorRed,
      ),
    );
    _load();
  }

  Future<void> _runForceSync(OtaChannel ch) async {
    if (!_auth.isAuthenticated || !_auth.canManageOta) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Admin or Manager permission required to run OTA sync.'),
          backgroundColor: AppTheme.errorRed,
        ),
      );
      return;
    }
    setState(() => _testingId = ch.id);
    final res = await _api.forceChannelSync(ch.id);
    if (!mounted) return;
    setState(() => _testingId = null);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          res['success'] == true
              ? (res['message']?.toString() ?? '${ch.name} 2-way sync complete.')
              : (res['error']?.toString() ?? 'Sync failed'),
        ),
        backgroundColor: res['success'] == true ? AppTheme.cleanGreen : AppTheme.errorRed,
      ),
    );
    _load();
  }

  Future<void> _downloadIcalForChannel(OtaChannel ch) async {
    final feedPath = ch.icalExportUrl ?? '/api/ical/${ch.code.toLowerCase()}.ics';
    if (kIsWeb) {
      try {
        final res = await http
            .get(Uri.parse('${Uri.base.origin}$feedPath'))
            .timeout(const Duration(seconds: 4));
        if (res.statusCode == 200 && res.body.contains('BEGIN:VCALENDAR')) {
          CsvExporter.exportCsv(
            content: res.body,
            fileName: 'varkala_park_${ch.code.toLowerCase()}.ics',
          );
          return;
        }
      } catch (_) {}
    }

    final now = DateTime.now().toUtc();
    final nowStamp =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}T${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}${now.second.toString().padLeft(2, '0')}Z';
    final lines = <String>[
      'BEGIN:VCALENDAR',
      'VERSION:2.0',
      'PRODID:-//Hotel Varkala Park International//PMS Channel Manager//EN',
      'CALSCALE:GREGORIAN',
      'METHOD:PUBLISH',
      'X-WR-CALNAME:Varkala Park - ${ch.name} Calendar',
      'X-WR-TIMEZONE:Asia/Kolkata',
    ];

    for (final res in ApiService.fallbackReservations) {
      final start = res.checkInDate.replaceAll('-', '');
      final end = res.checkOutDate.replaceAll('-', '');
      lines.addAll([
        'BEGIN:VEVENT',
        'UID:${res.id}@varkalapark.com',
        'DTSTAMP:$nowStamp',
        'DTSTART;VALUE=DATE:$start',
        'DTEND;VALUE=DATE:$end',
        'SUMMARY:Reserved - ${res.guestName} (${res.roomNumber})',
        'DESCRIPTION:Booking Ref: ${res.reservationNumber} | Status: ${res.status} | Room: ${res.roomTypeName}',
        'STATUS:CONFIRMED',
        'END:VEVENT',
      ]);
    }
    lines.add('END:VCALENDAR');

    CsvExporter.exportCsv(
      content: lines.join('\r\n'),
      fileName: 'varkala_park_${ch.code.toLowerCase()}.ics',
    );
  }

  Future<void> _openChannelDialog({OtaChannel? existing}) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final codeCtrl = TextEditingController(text: existing?.code ?? '');
    final commCtrl = TextEditingController(
      text: existing != null ? (existing.commissionRate * 100).round().toString() : '15',
    );
    final markupCtrl = TextEditingController(
      text: existing != null ? existing.markupPercent.toStringAsFixed(0) : '0',
    );
    final hotelIdCtrl = TextEditingController(text: existing?.hotelId ?? '');
    final clientIdCtrl = TextEditingController(text: existing?.clientId ?? '');
    final clientSecretCtrl = TextEditingController();
    final apiKeyCtrl = TextEditingController();
    final endpointCtrl = TextEditingController(text: existing?.apiEndpoint ?? '');
    final webhookSecretCtrl = TextEditingController();
    final icalImportCtrl = TextEditingController(text: existing?.icalImportUrl ?? '');

    String environment = existing?.environment ?? 'PRODUCTION';
    int syncInterval = existing?.syncIntervalMinutes ?? 15;
    bool autoSyncInventory = existing?.autoSyncInventory ?? true;
    bool autoSyncRates = existing?.autoSyncRates ?? true;
    bool isActive = existing?.isActive ?? true;
    bool saving = false;
    String? errorMsg;
    bool needsSignIn = false;

    try {
      await showDialog(
        context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: [
              const Icon(Icons.hub, color: AppTheme.primaryContainer, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  existing != null ? 'Configure & Connect: ${existing.name}' : 'Add & Connect New OTA Platform',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (errorMsg != null) ...[
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.red.shade50,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.red.shade200),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.error_outline, size: 16, color: Colors.red.shade700),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(errorMsg!, style: TextStyle(fontSize: 11.5, color: Colors.red.shade800)),
                          ),
                          if (needsSignIn)
                            TextButton(
                              onPressed: () async {
                                final ok = await showQuickAuthDialog(ctx);
                                if (ok && ctx.mounted) {
                                  setModalState(() {
                                    errorMsg = null;
                                    needsSignIn = false;
                                  });
                                }
                              },
                              child: const Text('Sign In Now', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],

                  const Text('QUICK OTA PRESETS',
                      style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: AppTheme.textMuted, letterSpacing: 0.6)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      ActionChip(
                        avatar: const Icon(Icons.flash_on, size: 13, color: Color(0xFF2563EB)),
                        label: const Text('Booking.com', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
                        backgroundColor: const Color(0xFFEFF6FF),
                        side: const BorderSide(color: Color(0xFFBFDBFE)),
                        onPressed: () {
                          setModalState(() {
                            nameCtrl.text = 'Booking.com';
                            codeCtrl.text = 'BOOKING_COM';
                            commCtrl.text = '15';
                            markupCtrl.text = '0';
                            endpointCtrl.text = 'https://supply-xml.booking.com/connect';
                            if (hotelIdCtrl.text.isEmpty) hotelIdCtrl.text = 'BKG-9481023';
                            if (icalImportCtrl.text.isEmpty) {
                              icalImportCtrl.text = 'https://admin.booking.com/hotel/hoteladmin/ical.html?t=varkala-park-9481023';
                            }
                            syncInterval = 15;
                          });
                        },
                      ),
                      ActionChip(
                        avatar: const Icon(Icons.flash_on, size: 13, color: Color(0xFFEA580C)),
                        label: const Text('Agoda', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
                        backgroundColor: const Color(0xFFFFF7ED),
                        side: const BorderSide(color: Color(0xFFFED7AA)),
                        onPressed: () {
                          setModalState(() {
                            nameCtrl.text = 'Agoda';
                            codeCtrl.text = 'AGODA';
                            commCtrl.text = '16';
                            markupCtrl.text = '0';
                            endpointCtrl.text = 'https://ycs.agoda.com/api/v2';
                            if (hotelIdCtrl.text.isEmpty) hotelIdCtrl.text = 'AGD-8849102';
                            if (icalImportCtrl.text.isEmpty) {
                              icalImportCtrl.text = 'https://ycs.agoda.com/extranet/ical/varkala-8849102.ics';
                            }
                            syncInterval = 15;
                          });
                        },
                      ),
                      ActionChip(
                        avatar: const Icon(Icons.flash_on, size: 13, color: Color(0xFFE11D48)),
                        label: const Text('Airbnb', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
                        backgroundColor: const Color(0xFFFFF1F2),
                        side: const BorderSide(color: Color(0xFFFECDD3)),
                        onPressed: () {
                          setModalState(() {
                            nameCtrl.text = 'Airbnb';
                            codeCtrl.text = 'AIRBNB';
                            commCtrl.text = '14';
                            markupCtrl.text = '0';
                            endpointCtrl.text = 'https://api.airbnb.com/v2';
                            if (hotelIdCtrl.text.isEmpty) hotelIdCtrl.text = 'HMABNB49102';
                            if (icalImportCtrl.text.isEmpty) {
                              icalImportCtrl.text = 'https://www.airbnb.com/calendar/ical/4910283.ics?s=varkala-park';
                            }
                            syncInterval = 15;
                          });
                        },
                      ),
                      ActionChip(
                        avatar: const Icon(Icons.flash_on, size: 13, color: Color(0xFF4F46E5)),
                        label: const Text('Expedia', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
                        backgroundColor: const Color(0xFFEEF2FF),
                        side: const BorderSide(color: Color(0xFFC7D2FE)),
                        onPressed: () {
                          setModalState(() {
                            nameCtrl.text = 'Expedia';
                            codeCtrl.text = 'EXPEDIA';
                            commCtrl.text = '18';
                            markupCtrl.text = '0';
                            endpointCtrl.text = 'https://services.expediapartnercentral.com';
                            if (hotelIdCtrl.text.isEmpty) hotelIdCtrl.text = 'EXP-7729104';
                            syncInterval = 15;
                          });
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  const Text('1. PLATFORM DETAILS & COMMISSIONS',
                      style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: AppTheme.primary, letterSpacing: 0.6)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Platform Name *', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                            const SizedBox(height: 4),
                            TextField(controller: nameCtrl, decoration: const InputDecoration(hintText: 'e.g. Booking.com, MakeMyTrip, Agoda')),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 2,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Channel Code', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                            const SizedBox(height: 4),
                            TextField(
                              controller: codeCtrl,
                              enabled: existing?.code != 'DIRECT',
                              decoration: const InputDecoration(hintText: 'e.g. MMT (auto)'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Commission (%)', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                            const SizedBox(height: 4),
                            TextField(controller: commCtrl, keyboardType: TextInputType.number),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Rate Markup (%)', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                            const SizedBox(height: 4),
                            TextField(controller: markupCtrl, keyboardType: TextInputType.number),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  const Text('2. API & EXTRANET CONNECTION CREDENTIALS',
                      style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: AppTheme.primary, letterSpacing: 0.6)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Hotel / Property Extranet ID', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                            const SizedBox(height: 4),
                            TextField(controller: hotelIdCtrl, decoration: const InputDecoration(hintText: 'e.g. 9481023 or VARKALA-EXT-1')),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Environment', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                            const SizedBox(height: 4),
                            DropdownButtonFormField<String>(
                              initialValue: (environment == 'SANDBOX') ? 'SANDBOX' : 'PRODUCTION',
                              items: const [
                                DropdownMenuItem(value: 'PRODUCTION', child: Text('PRODUCTION')),
                                DropdownMenuItem(value: 'SANDBOX', child: Text('SANDBOX')),
                              ],
                              onChanged: (v) {
                                if (v != null) setModalState(() => environment = v);
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              existing?.apiKeyMasked != null ? 'API Key (Current: ${existing!.apiKeyMasked})' : 'API Key',
                              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 4),
                            TextField(
                              controller: apiKeyCtrl,
                              decoration: InputDecoration(
                                hintText: existing?.apiKeyMasked != null ? 'Leave blank to keep existing key' : 'Enter partner API key',
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Sync Interval (Mins)', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                            const SizedBox(height: 4),
                            DropdownButtonFormField<int>(
                              initialValue: [5, 15, 30, 60].contains(syncInterval) ? syncInterval : 15,
                              items: const [
                                DropdownMenuItem(value: 5, child: Text('Every 5 mins')),
                                DropdownMenuItem(value: 15, child: Text('Every 15 mins')),
                                DropdownMenuItem(value: 30, child: Text('Every 30 mins')),
                                DropdownMenuItem(value: 60, child: Text('Hourly (60m)')),
                              ],
                              onChanged: (v) {
                                if (v != null) setModalState(() => syncInterval = v);
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Client ID / Partner ID', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                            const SizedBox(height: 4),
                            TextField(controller: clientIdCtrl, decoration: const InputDecoration(hintText: 'Extranet Client ID')),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              existing?.clientSecretMasked != null ? 'Client Secret (${existing!.clientSecretMasked})' : 'Client Secret',
                              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 4),
                            TextField(
                              controller: clientSecretCtrl,
                              obscureText: true,
                              decoration: const InputDecoration(hintText: 'Leave blank to keep existing'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('API Endpoint URL', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                            const SizedBox(height: 4),
                            TextField(controller: endpointCtrl, decoration: const InputDecoration(hintText: 'https://supply-xml.booking.com/...')),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Webhook Secret', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                            const SizedBox(height: 4),
                            TextField(controller: webhookSecretCtrl, obscureText: true, decoration: const InputDecoration(hintText: 'Optional HMAC secret')),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  const Text('3. ICAL TWO-WAY CALENDAR SYNC',
                      style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: AppTheme.primary, letterSpacing: 0.6)),
                  const SizedBox(height: 8),
                  const Text('iCal Import URL (.ics from Airbnb / Booking.com / Agoda)', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  TextField(controller: icalImportCtrl, decoration: const InputDecoration(hintText: 'https://www.airbnb.co.in/calendar/ical/...ics')),
                  if (existing != null) ...[
                    const SizedBox(height: 8),
                    Builder(
                      builder: (bctx) {
                        final feedPath = existing.icalExportUrl ?? '/api/ical/${existing.code.toLowerCase()}.ics';
                        final feedUrl = kIsWeb
                            ? '${Uri.base.origin}$feedPath'
                            : 'https://hotel-varkala-park-pms.web.app$feedPath';
                        return Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: AppTheme.surfaceLow,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: AppTheme.border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Live PMS iCal Export Feed (Paste into OTA Extranet):',
                                  style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: AppTheme.textPrimary)),
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      feedUrl,
                                      style: const TextStyle(fontSize: 11, fontFamily: 'monospace', color: AppTheme.primary),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Copy Live iCal Feed URL',
                                    icon: const Icon(Icons.copy, size: 15, color: AppTheme.primary),
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                                    onPressed: () {
                                      Clipboard.setData(ClipboardData(text: feedUrl));
                                      ScaffoldMessenger.of(ctx).showSnackBar(
                                        const SnackBar(content: Text('Copied live iCal Export URL to clipboard!')),
                                      );
                                    },
                                  ),
                                  IconButton(
                                    tooltip: 'Download .ics Calendar File',
                                    icon: const Icon(Icons.file_download_outlined, size: 16, color: AppTheme.cleanGreen),
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                                    onPressed: () async {
                                      await _downloadIcalForChannel(existing);
                                      if (!ctx.mounted) return;
                                      ScaffoldMessenger.of(ctx).showSnackBar(
                                        SnackBar(content: Text('Exported ${existing.name} .ics calendar feed!')),
                                      );
                                    },
                                  ),
                                ],
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ],
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Active Platform & Connected', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                    value: isActive,
                    onChanged: (v) => setModalState(() => isActive = v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Auto-Sync Room Inventory (Allotments)', style: TextStyle(fontSize: 12)),
                    value: autoSyncInventory,
                    onChanged: (v) => setModalState(() => autoSyncInventory = v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Auto-Push Nightly Tariffs & Restrictions', style: TextStyle(fontSize: 12)),
                    value: autoSyncRates,
                    onChanged: (v) => setModalState(() => autoSyncRates = v),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            if (existing != null && existing.id.isNotEmpty && existing.code != 'DIRECT')
              TextButton(
                onPressed: saving
                    ? null
                    : () async {
                        final res = await _api.deleteChannelIntegration(existing.id);
                        if (!ctx.mounted) return;
                        if (res['success'] == true) {
                          Navigator.pop(ctx);
                          await _load();
                        } else {
                          setModalState(() {
                            errorMsg = res['error']?.toString() ?? 'Could not delete channel.';
                            needsSignIn = res['statusCode'] == 401;
                          });
                        }
                      },
                child: const Text('Remove', style: TextStyle(color: AppTheme.errorRed)),
              ),
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: saving
                  ? null
                  : () async {
                      if (nameCtrl.text.trim().isEmpty) {
                        setModalState(() => errorMsg = 'Platform Name is required.');
                        return;
                      }
                      setModalState(() {
                        saving = true;
                        errorMsg = null;
                        needsSignIn = false;
                      });

                      final payload = <String, dynamic>{
                        if (existing != null && existing.id.isNotEmpty) 'channelId': existing.id,
                        if (existing == null) 'isNewChannel': true,
                        'name': nameCtrl.text.trim(),
                        if (codeCtrl.text.trim().isNotEmpty) 'code': codeCtrl.text.trim().toUpperCase(),
                        'commissionRate': (double.tryParse(commCtrl.text.trim()) ?? 0) / 100.0,
                        'markupPercent': double.tryParse(markupCtrl.text.trim()) ?? 0,
                        'hotelId': hotelIdCtrl.text.trim(),
                        'clientId': clientIdCtrl.text.trim(),
                        if (clientSecretCtrl.text.trim().isNotEmpty) 'clientSecret': clientSecretCtrl.text.trim(),
                        if (apiKeyCtrl.text.trim().isNotEmpty) 'apiKey': apiKeyCtrl.text.trim(),
                        'apiEndpoint': endpointCtrl.text.trim(),
                        if (webhookSecretCtrl.text.trim().isNotEmpty) 'webhookSecret': webhookSecretCtrl.text.trim(),
                        'environment': environment,
                        'syncIntervalMinutes': syncInterval,
                        'autoSyncInventory': autoSyncInventory,
                        'autoSyncRates': autoSyncRates,
                        'icalImportUrl': icalImportCtrl.text.trim(),
                        'isActive': isActive,
                      };

                      final res = await _api.saveChannelIntegration(payload);
                      if (!ctx.mounted) return;
                      if (res['success'] == true) {
                        await AuditService().logEvent(
                          actor: '${_auth.currentUser.name} (${_auth.currentUser.roleCode})',
                          action: 'OTA_CHANNEL_UPDATED',
                          entity: 'Channel • ${nameCtrl.text.trim()}',
                          desc: 'Saved OTA integration configuration for ${nameCtrl.text.trim()}.',
                          category: 'SECURITY',
                        );
                        if (!ctx.mounted) return;
                        Navigator.pop(ctx);
                        await _load();
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(res['message']?.toString() ?? 'Channel saved & synced!'),
                              backgroundColor: AppTheme.cleanGreen,
                            ),
                          );
                        }
                      } else {
                        setModalState(() {
                          saving = false;
                          needsSignIn = res['statusCode'] == 401;
                          errorMsg = res['statusCode'] == 401
                              ? 'Sign in with your password first so edits can be saved to the database.'
                              : (res['error']?.toString() ?? 'Failed to save channel.');
                        });
                      }
                    },
              style: ElevatedButton.styleFrom(backgroundColor: AppTheme.primaryContainer, foregroundColor: Colors.white),
              child: Text(saving ? 'Saving...' : 'Save & Connect'),
            ),
          ],
        ),
      ),
    );
    } finally {
      nameCtrl.dispose();
      codeCtrl.dispose();
      commCtrl.dispose();
      markupCtrl.dispose();
      hotelIdCtrl.dispose();
      clientIdCtrl.dispose();
      clientSecretCtrl.dispose();
      apiKeyCtrl.dispose();
      endpointCtrl.dispose();
      webhookSecretCtrl.dispose();
      icalImportCtrl.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final channels = _channels.isNotEmpty ? _channels : _config.channels;

    final canManageOta = _auth.isAuthenticated && _auth.canManageOta;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!canManageOta) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              margin: const EdgeInsets.only(bottom: 16),
              decoration: BoxDecoration(
                color: Colors.amber.shade50,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.amber.shade300),
              ),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 8,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.lock_open, size: 18, color: Colors.amber.shade900),
                      const SizedBox(width: 8),
                      Text(
                        'Preview mode: Sign in with your Admin/Manager password to save or add OTA integrations.',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.amber.shade900),
                      ),
                    ],
                  ),
                  ElevatedButton.icon(
                    onPressed: () => showQuickAuthDialog(context),
                    icon: const Icon(Icons.login, size: 15),
                    label: const Text('Sign In to Edit', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.amber.shade900,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    ),
                  ),
                ],
              ),
            ),
          ],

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
              spacing: 14,
              runSpacing: 12,
              children: [
                const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('OTA Connections & Channel Manager', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: AppTheme.textPrimary)),
                    SizedBox(height: 4),
                    Text('Connect Booking.com, Agoda, Airbnb, Expedia, or custom OTAs with API credentials & 2-way iCal sync.', style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _load,
                      icon: const Icon(Icons.sync, size: 15),
                      label: const Text('Refresh Sync', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                    ),
                    const SizedBox(width: 10),
                    ElevatedButton.icon(
                      onPressed: () => _openChannelDialog(),
                      icon: const Icon(Icons.add, size: 16),
                      label: const Text('Add Platform', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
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
                final cols = constraints.maxWidth > 950 ? 3 : (constraints.maxWidth > 600 ? 2 : 1);
                final cardWidth = (constraints.maxWidth - (16 * (cols - 1))) / cols;

                return Wrap(
                  spacing: 16,
                  runSpacing: 16,
                  children: channels.map((ch) {
                    final isTesting = _testingId == ch.id;
                    return SizedBox(
                      width: cardWidth,
                      child: Container(
                        padding: const EdgeInsets.all(18),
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
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(ch.name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppTheme.textPrimary)),
                                      Text('${ch.code} • ${ch.environment}', style: const TextStyle(fontSize: 10.5, fontFamily: 'monospace', color: AppTheme.textMuted)),
                                    ],
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: ch.syncStatus == 'CONNECTED'
                                        ? AppTheme.cleanGreenLight
                                        : (ch.syncStatus == 'NOT_CONFIGURED' || ch.syncStatus == 'CONFIGURED'
                                            ? AppTheme.dirtyAmberLight
                                            : (!ch.isActive ? AppTheme.surfaceLow : AppTheme.errorRedLight)),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    !ch.isActive
                                        ? 'DISABLED'
                                        : (ch.syncStatus == 'CONNECTED'
                                            ? 'CONNECTED'
                                            : (ch.syncStatus == 'NOT_CONFIGURED'
                                                ? 'SETUP REQUIRED'
                                                : (ch.syncStatus == 'BRIDGE_UNAVAILABLE'
                                                    ? 'BRIDGE OFFLINE'
                                                    : ch.syncStatus))),
                                    style: TextStyle(
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w800,
                                      color: ch.syncStatus == 'CONNECTED'
                                          ? AppTheme.cleanGreen
                                          : (ch.syncStatus == 'NOT_CONFIGURED' || ch.syncStatus == 'CONFIGURED'
                                              ? AppTheme.dirtyAmber
                                              : (!ch.isActive ? AppTheme.textMuted : AppTheme.errorRed)),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: Container(
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(color: AppTheme.surfaceLow, borderRadius: BorderRadius.circular(8)),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        const Text('Commission', style: TextStyle(fontSize: 10, color: AppTheme.textMuted)),
                                        Text('${(ch.commissionRate * 100).toStringAsFixed(1)}%', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Container(
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(color: AppTheme.surfaceLow, borderRadius: BorderRadius.circular(8)),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        const Text('Sync Interval', style: TextStyle(fontSize: 10, color: AppTheme.textMuted)),
                                        Text('Every ${ch.syncIntervalMinutes}m', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Icon(Icons.sync_alt, size: 13, color: ch.isActive ? AppTheme.cleanGreen : AppTheme.textMuted),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Text(
                                    ch.hotelId != null && ch.hotelId!.isNotEmpty
                                        ? 'ID: ${ch.hotelId} • ${ch.syncStatus == 'CONNECTED' && ch.lastPingLatency > 0 ? 'Ping: ${ch.lastPingLatency}ms' : (ch.syncStatus == 'CONNECTED' ? 'Firebase Live Sync' : 'No external bridge connected')}'
                                        : '2-Way iCal & API • ${ch.syncStatus == 'CONNECTED' && ch.lastPingLatency > 0 ? 'Ping: ${ch.lastPingLatency}ms' : 'Setup required'}',
                                    style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary, fontWeight: FontWeight.w500),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                OutlinedButton.icon(
                                  onPressed: () => _openChannelDialog(existing: ch),
                                  icon: const Icon(Icons.link, size: 14),
                                  label: const Text('Configure / Connect', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                                ),
                                OutlinedButton.icon(
                                  onPressed: isTesting ? null : () => _runTestPing(ch),
                                  icon: Icon(Icons.wifi_tethering, size: 14, color: isTesting ? AppTheme.textMuted : AppTheme.cleanGreen),
                                  label: Text(
                                    isTesting ? 'Pinging...' : 'Test Ping',
                                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                                  ),
                                ),
                                OutlinedButton.icon(
                                  onPressed: isTesting ? null : () => _runForceSync(ch),
                                  icon: const Icon(Icons.sync, size: 14, color: AppTheme.primary),
                                  label: const Text('Sync Now', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                                ),
                                if (ch.code.toUpperCase() == 'AGODA')
                                  OutlinedButton.icon(
                                    onPressed: () => showAgodaSyncDialog(
                                      context,
                                      initialIcalUrl: ch.icalImportUrl,
                                      onImported: _load,
                                    ),
                                    icon: const Icon(Icons.travel_explore, size: 14, color: AppTheme.channelAgoda),
                                    label: const Text(
                                      'Import Agoda Bookings',
                                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AppTheme.channelAgoda),
                                    ),
                                    style: OutlinedButton.styleFrom(
                                      backgroundColor: const Color(0xFFFFF7ED),
                                      side: const BorderSide(color: Color(0xFFFED7AA)),
                                    ),
                                  ),
                                IconButton(
                                  tooltip: 'Download .ics Calendar Feed',
                                  icon: const Icon(Icons.calendar_month_outlined, size: 18, color: AppTheme.textSecondary),
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                  onPressed: () async {
                                    final messenger = ScaffoldMessenger.of(context);
                                    await _downloadIcalForChannel(ch);
                                    if (!mounted) return;
                                    messenger.showSnackBar(
                                      SnackBar(
                                        content: Text('Downloaded ${ch.name} live .ics calendar feed!'),
                                        backgroundColor: AppTheme.cleanGreen,
                                      ),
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
        ],
      ),
    );
  }
}
