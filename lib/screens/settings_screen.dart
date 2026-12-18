import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/models.dart';
import '../pos/pos_app.dart';
import '../pos/state/pos_store.dart';
import '../pos/widgets/admin_feature_control_panel.dart';
import '../pos/widgets/menu_manager_dialog.dart';
import '../services/api_service.dart';
import '../services/audit_service.dart';
import '../services/auth_service.dart';
import '../services/backup_service.dart';
import '../services/config_service.dart';
import '../services/offline_sync_service.dart';
import '../theme/app_theme.dart';
import '../widgets/quick_auth_dialog.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final ApiService _api = ApiService();
  final AuthService _auth = AuthService();
  final ConfigService _config = ConfigService();

  int _selectedTab = 0; // 0: Hotel & GST, 1: Room Categories & Rates, 2: Rooms & Maintenance, 3: OTA Platforms
  bool _loading = true;
  bool _savingPolicy = false;
  String? _vaultFeedbackMsg;
  bool _vaultFeedbackIsError = false;

  late TextEditingController _nameCtrl;
  late TextEditingController _phoneCtrl;
  late TextEditingController _emailCtrl;
  late TextEditingController _addressCtrl;
  late TextEditingController _cityCtrl;
  late TextEditingController _wifiSsidCtrl;
  late TextEditingController _wifiPwCtrl;
  late TextEditingController _checkInCtrl;
  late TextEditingController _checkOutCtrl;
  late TextEditingController _gstCtrl;
  late TextEditingController _targetCtrl;
  late TextEditingController _gstinCtrl;
  late TextEditingController _invoiceSeqCtrl;
  late TextEditingController _invoicePrefixCtrl;
  bool _gstInclusive = false;
  bool _allowRateReduction = false;
  bool _allowManagerDashboard = false;
  bool _allowManagerReports = false;
  bool _allowManagerPriceEdit = false;
  bool _allowManagerOtaSync = false;
  bool _allowManagerStaffManagement = false;
  bool _allowManagerSettingsEdit = false;
  bool _allowManagerHousekeeping = true;
  bool _allowManagerGuestDirectory = true;
  bool _allowManagerFrontDesk = true;
  bool _allowManagerPosAccess = false;
  bool _allowReceptionPosAccess = false;

  @override
  void initState() {
    super.initState();
    if (_auth.currentUser.role == UserRole.manager && !_auth.canEditHotelSettings && _auth.canEditPrices) {
      _selectedTab = 1;
    }
    _initControllers(_config.property);
    _config.addListener(_onConfigUpdated);
    _auth.addListener(_onConfigUpdated);
    _refresh();
  }

  void _initControllers(PropertySettings p) {
    _nameCtrl = TextEditingController(text: p.name);
    _phoneCtrl = TextEditingController(text: p.phone);
    _emailCtrl = TextEditingController(text: p.email);
    _addressCtrl = TextEditingController(text: p.address);
    _cityCtrl = TextEditingController(text: p.city);
    _wifiSsidCtrl = TextEditingController(text: p.wifiSsid);
    _wifiPwCtrl = TextEditingController(text: p.wifiPassword);
    _checkInCtrl = TextEditingController(text: p.checkInTime);
    _checkOutCtrl = TextEditingController(text: p.checkOutTime);
    _gstCtrl = TextEditingController(text: p.gstPercent.toStringAsFixed(p.gstPercent % 1 == 0 ? 0 : 1));
    _targetCtrl = TextEditingController(text: p.monthlyRevenueTarget.toStringAsFixed(0));
    _gstinCtrl = TextEditingController(text: p.gstNumber.isNotEmpty ? p.gstNumber : '32AXTPS9216Q1ZF');
    _invoiceSeqCtrl = TextEditingController(text: p.nextInvoiceSequence.toString());
    _invoicePrefixCtrl = TextEditingController(text: p.invoicePrefix);
    _gstInclusive = p.gstInclusive;
    _allowRateReduction = p.allowRateReduction;
    _allowManagerDashboard = p.allowManagerDashboard;
    _allowManagerReports = p.allowManagerReports;
    _allowManagerPriceEdit = p.allowManagerPriceEdit;
    _allowManagerOtaSync = p.allowManagerOtaSync;
    _allowManagerStaffManagement = p.allowManagerStaffManagement;
    _allowManagerSettingsEdit = p.allowManagerSettingsEdit;
    _allowManagerHousekeeping = p.allowManagerHousekeeping;
    _allowManagerGuestDirectory = p.allowManagerGuestDirectory;
    _allowManagerFrontDesk = p.allowManagerFrontDesk;
    _allowManagerPosAccess = p.allowManagerPosAccess;
    _allowReceptionPosAccess = p.allowReceptionPosAccess;
  }

  void _onConfigUpdated() {
    if (!mounted) return;
    setState(() {});
  }

  Future<void> _refresh() async {
    setState(() => _loading = true);
    await _config.refresh();
    final p = _config.property;
    _nameCtrl.text = p.name;
    _phoneCtrl.text = p.phone;
    _emailCtrl.text = p.email;
    _addressCtrl.text = p.address;
    _cityCtrl.text = p.city;
    _wifiSsidCtrl.text = p.wifiSsid;
    _wifiPwCtrl.text = p.wifiPassword;
    _checkInCtrl.text = p.checkInTime;
    _checkOutCtrl.text = p.checkOutTime;
    _gstCtrl.text = p.gstPercent.toStringAsFixed(p.gstPercent % 1 == 0 ? 0 : 1);
    _targetCtrl.text = p.monthlyRevenueTarget.toStringAsFixed(0);
    _gstinCtrl.text = p.gstNumber.isNotEmpty ? p.gstNumber : '32AXTPS9216Q1ZF';
    _invoiceSeqCtrl.text = p.nextInvoiceSequence.toString();
    _invoicePrefixCtrl.text = p.invoicePrefix;
    _gstInclusive = p.gstInclusive;
    _allowRateReduction = p.allowRateReduction;
    _allowManagerDashboard = p.allowManagerDashboard;
    _allowManagerReports = p.allowManagerReports;
    _allowManagerPriceEdit = p.allowManagerPriceEdit;
    _allowManagerOtaSync = p.allowManagerOtaSync;
    _allowManagerStaffManagement = p.allowManagerStaffManagement;
    _allowManagerSettingsEdit = p.allowManagerSettingsEdit;
    _allowManagerHousekeeping = p.allowManagerHousekeeping;
    _allowManagerGuestDirectory = p.allowManagerGuestDirectory;
    _allowManagerFrontDesk = p.allowManagerFrontDesk;
    _allowManagerPosAccess = p.allowManagerPosAccess;
    _allowReceptionPosAccess = p.allowReceptionPosAccess;
    if (mounted) setState(() => _loading = false);
  }

  @override
  void dispose() {
    _config.removeListener(_onConfigUpdated);
    _auth.removeListener(_onConfigUpdated);
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _emailCtrl.dispose();
    _addressCtrl.dispose();
    _cityCtrl.dispose();
    _wifiSsidCtrl.dispose();
    _wifiPwCtrl.dispose();
    _checkInCtrl.dispose();
    _checkOutCtrl.dispose();
    _gstCtrl.dispose();
    _targetCtrl.dispose();
    _gstinCtrl.dispose();
    _invoiceSeqCtrl.dispose();
    _invoicePrefixCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveHotelPolicies() async {
    if (!_auth.isAuthenticated || !_auth.canEditHotelSettings) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Admin or Manager authorization required to save hotel settings.'),
          backgroundColor: AppTheme.errorRed,
        ),
      );
      return;
    }
    setState(() => _savingPolicy = true);
    final gstVal = double.tryParse(_gstCtrl.text.trim()) ?? 5.0;
    final targetVal = double.tryParse(_targetCtrl.text.trim()) ?? 300000.0;
    final res = await _config.updateSettings({
      'name': _nameCtrl.text.trim(),
      'phone': _phoneCtrl.text.trim(),
      'email': _emailCtrl.text.trim(),
      'address': _addressCtrl.text.trim(),
      'city': _cityCtrl.text.trim(),
      'wifiSsid': _wifiSsidCtrl.text.trim(),
      'wifiPassword': _wifiPwCtrl.text.trim(),
      'checkInTime': _checkInCtrl.text.trim(),
      'checkOutTime': _checkOutCtrl.text.trim(),
      'gstPercent': gstVal.clamp(0, 40),
      'gstInclusive': _gstInclusive,
      'gstNumber': _gstinCtrl.text.trim().toUpperCase(),
      'nextInvoiceSequence': int.tryParse(_invoiceSeqCtrl.text.trim()) ?? 224,
      'invoicePrefix': _invoicePrefixCtrl.text.trim().isEmpty ? 'VP-INV-' : _invoicePrefixCtrl.text.trim(),
      'monthlyRevenueTarget': targetVal,
      'allowRateReduction': _allowRateReduction,
      'allowManagerDashboard': _allowManagerDashboard,
      'allowManagerReports': _allowManagerReports,
      'allowManagerPriceEdit': _allowManagerPriceEdit,
      'allowManagerOtaSync': _allowManagerOtaSync,
      'allowManagerStaffManagement': _allowManagerStaffManagement,
      'allowManagerSettingsEdit': _allowManagerSettingsEdit,
      'allowManagerHousekeeping': _allowManagerHousekeeping,
      'allowManagerGuestDirectory': _allowManagerGuestDirectory,
      'allowManagerFrontDesk': _allowManagerFrontDesk,
      'allowManagerPosAccess': _allowManagerPosAccess,
      'allowReceptionPosAccess': _allowReceptionPosAccess,
    });
    _auth.updateManagerPermissions(
      allowDashboard: _allowManagerDashboard,
      allowReports: _allowManagerReports,
      allowPriceEdit: _allowManagerPriceEdit,
      allowOtaSync: _allowManagerOtaSync,
      allowStaffManagement: _allowManagerStaffManagement,
      allowSettingsEdit: _allowManagerSettingsEdit,
      allowHousekeeping: _allowManagerHousekeeping,
      allowGuestDirectory: _allowManagerGuestDirectory,
      allowFrontDesk: _allowManagerFrontDesk,
      allowPosAccess: _allowManagerPosAccess,
      allowReceptionPosAccess: _allowReceptionPosAccess,
    );
    if (!mounted) return;
    if (res['success'] == true) {
      await AuditService().logEvent(
        actor: '${_auth.currentUser.name} (${_auth.currentUser.roleCode})',
        action: 'SETTINGS_UPDATED',
        entity: 'Hotel Setup & Tax Policies',
        desc: 'Saved property settings (GST: ${gstVal.toStringAsFixed(1)}%, Check-out: ${_checkOutCtrl.text.trim()}, Monthly Target: ₹${targetVal.toStringAsFixed(0)}).',
        category: 'SECURITY',
      );
    }
    if (!mounted) return;
    setState(() => _savingPolicy = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(res['success'] == true
            ? 'Hotel, GST & policy settings saved cleanly.'
            : (res['error']?.toString() ?? 'Could not save settings.')),
        backgroundColor: res['success'] == true ? AppTheme.primaryContainer : AppTheme.errorRed,
      ),
    );
  }

  Future<void> _openRoomTypeDialog({RoomCatalogItem? existing}) async {
    final isAdmin = _auth.currentUser.role == UserRole.managerAdmin;
    final isManager = _auth.currentUser.role == UserRole.manager;
    final canEditPrices = isAdmin || (isManager && _allowManagerPriceEdit);

    if (!canEditPrices) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Room price editing is locked by Admin. The Owner must enable price editing toggle in Settings.'),
          backgroundColor: AppTheme.errorRed,
        ),
      );
      return;
    }

    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final codeCtrl = TextEditingController(text: existing?.code ?? '');
    final priceCtrl = TextEditingController(text: existing != null ? existing.price.toInt().toString() : '2000');
    final occCtrl = TextEditingController(text: existing != null ? existing.maxOccupancy.toString() : '2');
    final unitsCtrl = TextEditingController(text: existing != null ? existing.totalUnits.toString() : '3');
    final descCtrl = TextEditingController(text: existing?.description ?? '');
    bool saving = false;

    try {
      await showDialog(
        context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text(existing != null ? 'Edit Category: ${existing.name}' : 'Add Room Category'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Category Name *', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                TextField(controller: nameCtrl, decoration: const InputDecoration(hintText: 'e.g. AC Deluxe Room / Non-AC Room')),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Nightly Rate (₹) *', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                          const SizedBox(height: 4),
                          TextField(
                            controller: priceCtrl,
                            keyboardType: TextInputType.number,
                            enabled: canEditPrices,
                            decoration: InputDecoration(
                              prefixText: '₹ ',
                              hintText: '2000',
                              filled: !canEditPrices,
                              fillColor: canEditPrices ? null : Colors.grey.shade100,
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
                          const Text('Short Code', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                          const SizedBox(height: 4),
                          TextField(controller: codeCtrl, decoration: const InputDecoration(hintText: 'AC / NAC')),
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
                          const Text('Max Occupancy', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                          const SizedBox(height: 4),
                          TextField(controller: occCtrl, keyboardType: TextInputType.number),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Total Units', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                          const SizedBox(height: 4),
                          TextField(controller: unitsCtrl, keyboardType: TextInputType.number),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                const Text('Description', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                TextField(controller: descCtrl, maxLines: 2),
              ],
            ),
          ),
          actions: [
            if (existing != null && existing.id.isNotEmpty && isAdmin)
              TextButton(
                onPressed: saving
                    ? null
                    : () async {
                        await _config.deleteRoomType(existing.id);
                        if (ctx.mounted) Navigator.pop(ctx);
                        await _config.refresh();
                        if (mounted) setState(() {});
                      },
                child: const Text('Delete', style: TextStyle(color: AppTheme.errorRed)),
              ),
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: saving
                  ? null
                  : () async {
                      if (nameCtrl.text.trim().isEmpty) return;
                      setModalState(() => saving = true);
                      await _config.saveRoomType({
                        if (existing != null && existing.id.isNotEmpty) 'id': existing.id,
                        'propertyId': _config.property.id,
                        'name': nameCtrl.text.trim(),
                        if (codeCtrl.text.trim().isNotEmpty) 'code': codeCtrl.text.trim().toUpperCase(),
                        'basePrice': double.tryParse(priceCtrl.text.trim()) ?? 2000,
                        'maxOccupancy': int.tryParse(occCtrl.text.trim()) ?? 2,
                        'totalUnits': int.tryParse(unitsCtrl.text.trim()) ?? 3,
                        'description': descCtrl.text.trim(),
                      });
                      await AuditService().logEvent(
                        actor: '${_auth.currentUser.name} (${_auth.currentUser.roleCode})',
                        action: 'RATE_CATEGORY_UPDATED',
                        entity: 'Room Category • ${nameCtrl.text.trim()}',
                        desc: 'Updated tariff to ₹${(double.tryParse(priceCtrl.text.trim()) ?? 2000).toInt()}/night.',
                        category: 'RATE',
                      );
                      if (ctx.mounted) Navigator.pop(ctx);
                      await _config.refresh();
                      if (mounted) setState(() {});
                    },
              style: ElevatedButton.styleFrom(backgroundColor: AppTheme.primaryContainer, foregroundColor: Colors.white),
              child: Text(saving ? 'Saving...' : 'Save Category'),
            ),
          ],
        ),
      ),
    );
    } finally {
      nameCtrl.dispose();
      codeCtrl.dispose();
      priceCtrl.dispose();
      occCtrl.dispose();
      unitsCtrl.dispose();
      descCtrl.dispose();
    }
  }

  Future<void> _openRoomDialog({Room? existing}) async {
    final numCtrl = TextEditingController(text: existing?.roomNumber ?? '');
    final floorCtrl = TextEditingController(text: (existing?.floor ?? 1).toString());
    final bookingIdCtrl = TextEditingController(text: existing?.otaMappings['booking'] ?? '');
    final agodaIdCtrl = TextEditingController(text: existing?.otaMappings['agoda'] ?? '');
    final agodaIcalCtrl = TextEditingController(text: existing?.otaMappings['agodaIcal'] ?? '');
    final airbnbIdCtrl = TextEditingController(text: existing?.otaMappings['airbnb'] ?? '');
    bool isAc = existing != null
        ? (existing.roomTypeName.toLowerCase().contains('ac') && !existing.roomTypeName.toLowerCase().contains('non'))
        : true;
    String status = existing?.status ?? 'CLEAN';
    if (!['CLEAN', 'DIRTY', 'INSPECTED', 'MAINTENANCE'].contains(status)) {
      status = 'CLEAN';
    }
    bool saving = false;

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
                  color: isAc ? const Color(0xFFEFF6FF) : const Color(0xFFF0FDF4),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(isAc ? Icons.ac_unit : Icons.air, size: 20, color: isAc ? const Color(0xFF2563EB) : const Color(0xFF16A34A)),
              ),
              const SizedBox(width: 10),
              Text(existing != null ? 'Configure Room ${existing.roomNumber}' : 'Add Physical Room', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            ],
          ),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Room Number *', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                const SizedBox(height: 5),
                TextField(
                  controller: numCtrl,
                  decoration: InputDecoration(
                    hintText: 'e.g. 101, 102, 201...',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  ),
                ),
                const SizedBox(height: 14),
                const Text('AC / Non-AC Category *', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        onTap: () => setModalState(() => isAc = true),
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                          decoration: BoxDecoration(
                            color: isAc ? const Color(0xFFEFF6FF) : const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: isAc ? const Color(0xFF2563EB) : const Color(0xFFCBD5E1),
                              width: isAc ? 2 : 1,
                            ),
                          ),
                          child: Column(
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.ac_unit, size: 16, color: isAc ? const Color(0xFF2563EB) : const Color(0xFF64748B)),
                                  const SizedBox(width: 4),
                                  Text('AC Room', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: isAc ? const Color(0xFF2563EB) : const Color(0xFF334155))),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text('Deluxe AC • ₹2,000', style: TextStyle(fontSize: 10, color: isAc ? const Color(0xFF1D4ED8) : const Color(0xFF64748B))),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: InkWell(
                        onTap: () => setModalState(() => isAc = false),
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                          decoration: BoxDecoration(
                            color: !isAc ? const Color(0xFFF0FDF4) : const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: !isAc ? const Color(0xFF16A34A) : const Color(0xFFCBD5E1),
                              width: !isAc ? 2 : 1,
                            ),
                          ),
                          child: Column(
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.air, size: 16, color: !isAc ? const Color(0xFF16A34A) : const Color(0xFF64748B)),
                                  const SizedBox(width: 4),
                                  Text('Non-AC Room', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: !isAc ? const Color(0xFF16A34A) : const Color(0xFF334155))),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text('Deluxe Non-AC • ₹1,700', style: TextStyle(fontSize: 10, color: !isAc ? const Color(0xFF15803D) : const Color(0xFF64748B))),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Floor Number', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                          const SizedBox(height: 5),
                          TextField(
                            controller: floorCtrl,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              hintText: '1, 2, 3...',
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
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
                          const Text('Room Status', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                          const SizedBox(height: 5),
                          DropdownButtonFormField<String>(
                            initialValue: status,
                            decoration: InputDecoration(
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            ),
                            items: const [
                              DropdownMenuItem(value: 'CLEAN', child: Text('Clean (Ready)', style: TextStyle(fontSize: 12))),
                              DropdownMenuItem(value: 'DIRTY', child: Text('Dirty', style: TextStyle(fontSize: 12))),
                              DropdownMenuItem(value: 'INSPECTED', child: Text('Inspected', style: TextStyle(fontSize: 12))),
                              DropdownMenuItem(value: 'MAINTENANCE', child: Text('Closed (Maint)', style: TextStyle(fontSize: 12))),
                            ],
                            onChanged: (v) {
                              if (v != null) setModalState(() => status = v);
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                const Text('OTA Room Mappings (Optional)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: bookingIdCtrl,
                        style: const TextStyle(fontSize: 12),
                        decoration: InputDecoration(
                          labelText: 'Booking.com Room ID',
                          hintText: 'e.g. 9481023-101',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: agodaIdCtrl,
                        style: const TextStyle(fontSize: 12),
                        decoration: InputDecoration(
                          labelText: 'Agoda Room ID',
                          hintText: 'e.g. 8849102-101',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: agodaIcalCtrl,
                  style: const TextStyle(fontSize: 12),
                  decoration: InputDecoration(
                    labelText: 'Agoda Room iCal (.ics) Feed URL',
                    hintText: 'e.g. https://ycs.agoda.com/.../calendar.ics',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: airbnbIdCtrl,
                  style: const TextStyle(fontSize: 12),
                  decoration: InputDecoration(
                    labelText: 'Airbnb Listing ID / Room iCal URL',
                    hintText: 'e.g. https://www.airbnb.com/calendar/ical/...ics',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  ),
                ),
              ],
            ),
            ),
          ),
          actions: [
            if (existing != null && existing.id.isNotEmpty)
              TextButton(
                onPressed: saving
                    ? null
                    : () async {
                        final confirm = await showDialog<bool>(
                          context: ctx,
                          builder: (c) => AlertDialog(
                            title: const Text('Delete Room?'),
                            content: Text('Are you sure you want to permanently remove Room ${existing.roomNumber}?'),
                            actions: [
                              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
                              ElevatedButton(
                                onPressed: () => Navigator.pop(c, true),
                                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFDC2626), foregroundColor: Colors.white),
                                child: const Text('Delete'),
                              ),
                            ],
                          ),
                        );
                        if (confirm == true) {
                          await _api.deleteRoom(existing.id);
                          if (ctx.mounted) Navigator.pop(ctx);
                          await _config.refresh();
                          if (mounted) setState(() {});
                        }
                      },
                child: const Text('Delete Room', style: TextStyle(color: Color(0xFFDC2626))),
              ),
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: saving
                  ? null
                  : () async {
                      if (numCtrl.text.trim().isEmpty) return;
                      setModalState(() => saving = true);
                      final rNum = numCtrl.text.trim();
                      final fl = int.tryParse(floorCtrl.text.trim()) ?? 1;
                      final Map<String, String> mappings = {
                        if (bookingIdCtrl.text.trim().isNotEmpty) 'booking': bookingIdCtrl.text.trim(),
                        if (agodaIdCtrl.text.trim().isNotEmpty) 'agoda': agodaIdCtrl.text.trim(),
                        if (agodaIcalCtrl.text.trim().isNotEmpty) 'agodaIcal': agodaIcalCtrl.text.trim(),
                        if (airbnbIdCtrl.text.trim().isNotEmpty) 'airbnb': airbnbIdCtrl.text.trim(),
                      };
                      await _api.saveRoom({
                        if (existing != null && existing.id.isNotEmpty) 'id': existing.id,
                        'propertyId': _config.property.id,
                        'roomNumber': rNum,
                        'floor': fl,
                        'status': status,
                        'roomTypeId': isAc ? 'cat_ac' : 'cat_non_ac',
                        'roomTypeCode': isAc ? 'DELUXE_AC' : 'DELUXE_NON_AC',
                        'roomTypeName': isAc ? 'Deluxe AC Room' : 'Deluxe Non-AC Room',
                        'basePrice': isAc ? 2000.0 : 1700.0,
                        'otaMappings': mappings,
                      });
                      if (ctx.mounted) Navigator.pop(ctx);
                      await _config.refresh();
                      if (mounted) {
                        setState(() {});
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('Room $rNum updated to ${isAc ? "Deluxe AC Room (₹2,000)" : "Deluxe Non-AC Room (₹1,700)"}.'),
                            duration: const Duration(seconds: 2),
                            backgroundColor: isAc ? const Color(0xFF2563EB) : const Color(0xFF16A34A),
                          ),
                        );
                      }
                    },
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2563EB), foregroundColor: Colors.white),
              child: Text(saving ? 'Saving...' : 'Save Room'),
            ),
          ],
        ),
      ),
    );
    } finally {
      numCtrl.dispose();
      floorCtrl.dispose();
      bookingIdCtrl.dispose();
      agodaIdCtrl.dispose();
      agodaIcalCtrl.dispose();
      airbnbIdCtrl.dispose();
    }
  }

  void _openBulkRoomManagerDialog() {
    List<Room> draftRooms = _config.rooms.map((r) => r.copyWith()).toList();
    bool saving = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final acCount = draftRooms.where((r) => r.roomTypeName.toLowerCase().contains('ac') && !r.roomTypeName.toLowerCase().contains('non')).length;
          final nonAcCount = draftRooms.length - acCount;

          return Dialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Container(
              width: 820,
              constraints: const BoxConstraints(maxHeight: 750),
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(color: const Color(0xFFEFF6FF), borderRadius: BorderRadius.circular(10)),
                            child: const Icon(Icons.tune, color: Color(0xFF2563EB), size: 22),
                          ),
                          const SizedBox(width: 12),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Bulk Room Numbers & AC Category Manager', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Color(0xFF0F172A))),
                              Text('Quickly configure room numbers, floor levels, and AC vs Non-AC assignments.', style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                            ],
                          ),
                        ],
                      ),
                      IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
                    ],
                  ),
                  const SizedBox(height: 16),
                  // Summary Banner
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Total Inventory: ${draftRooms.length} Rooms', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF1E293B))),
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(color: const Color(0xFFEFF6FF), borderRadius: BorderRadius.circular(6)),
                              child: Text('$acCount Deluxe AC (₹2,000)', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5, color: Color(0xFF2563EB))),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(color: const Color(0xFFF0FDF4), borderRadius: BorderRadius.circular(6)),
                              child: Text('$nonAcCount Deluxe Non-AC (₹1,700)', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5, color: Color(0xFF16A34A))),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  // Table Header
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(color: const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(8)),
                    child: const Row(
                      children: [
                        SizedBox(width: 100, child: Text('ROOM #', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF475569)))),
                        SizedBox(width: 80, child: Text('FLOOR', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF475569)))),
                        Expanded(child: Text('CATEGORY (AC / NON-AC)', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF475569)))),
                        SizedBox(width: 100, child: Text('TARIFF', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF475569)))),
                        SizedBox(width: 120, child: Text('STATUS', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF475569)))),
                        SizedBox(width: 50, child: Text('', textAlign: TextAlign.center)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  // Scrollable Room List
                  Expanded(
                    child: ListView.separated(
                      itemCount: draftRooms.length,
                      separatorBuilder: (_, __) => const Divider(height: 1, color: Color(0xFFF1F5F9)),
                      itemBuilder: (c, idx) {
                        final rm = draftRooms[idx];
                        final isAc = rm.roomTypeName.toLowerCase().contains('ac') && !rm.roomTypeName.toLowerCase().contains('non');

                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                          child: Row(
                            children: [
                              // Room Number TextField
                              SizedBox(
                                width: 95,
                                height: 38,
                                child: TextFormField(
                                  initialValue: rm.roomNumber,
                                  decoration: InputDecoration(
                                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
                                    isDense: true,
                                  ),
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                                  onChanged: (v) {
                                    draftRooms[idx] = rm.copyWith(roomNumber: v.trim());
                                  },
                                ),
                              ),
                              const SizedBox(width: 8),
                              // Floor Dropdown
                              SizedBox(
                                width: 75,
                                height: 38,
                                child: DropdownButtonFormField<int>(
                                  initialValue: rm.floor,
                                  decoration: InputDecoration(
                                    contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
                                    isDense: true,
                                  ),
                                  items: const [
                                    DropdownMenuItem(value: 1, child: Text('F1', style: TextStyle(fontSize: 12))),
                                    DropdownMenuItem(value: 2, child: Text('F2', style: TextStyle(fontSize: 12))),
                                    DropdownMenuItem(value: 3, child: Text('F3', style: TextStyle(fontSize: 12))),
                                  ],
                                  onChanged: (v) {
                                    if (v != null) {
                                      setModalState(() {
                                        draftRooms[idx] = rm.copyWith(floor: v);
                                      });
                                    }
                                  },
                                ),
                              ),
                              const SizedBox(width: 10),
                              // Category AC / Non-AC Switch Button
                              Expanded(
                                child: Row(
                                  children: [
                                    InkWell(
                                      onTap: () {
                                        setModalState(() {
                                          draftRooms[idx] = rm.copyWith(
                                            roomTypeId: 'cat_ac',
                                            roomTypeCode: 'DELUXE_AC',
                                            roomTypeName: 'Deluxe AC Room',
                                            basePrice: 2000.0,
                                          );
                                        });
                                      },
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                        decoration: BoxDecoration(
                                          color: isAc ? const Color(0xFF2563EB) : const Color(0xFFF1F5F9),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(Icons.ac_unit, size: 13, color: isAc ? Colors.white : const Color(0xFF64748B)),
                                            const SizedBox(width: 4),
                                            Text('AC', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: isAc ? Colors.white : const Color(0xFF64748B))),
                                          ],
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    InkWell(
                                      onTap: () {
                                        setModalState(() {
                                          draftRooms[idx] = rm.copyWith(
                                            roomTypeId: 'cat_non_ac',
                                            roomTypeCode: 'DELUXE_NON_AC',
                                            roomTypeName: 'Deluxe Non-AC Room',
                                            basePrice: 1700.0,
                                          );
                                        });
                                      },
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                        decoration: BoxDecoration(
                                          color: !isAc ? const Color(0xFF16A34A) : const Color(0xFFF1F5F9),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(Icons.air, size: 13, color: !isAc ? Colors.white : const Color(0xFF64748B)),
                                            const SizedBox(width: 4),
                                            Text('Non-AC', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: !isAc ? Colors.white : const Color(0xFF64748B))),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              // Tariff
                              SizedBox(
                                width: 95,
                                child: Text('₹${rm.basePrice.toInt()}/night', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Color(0xFF0F172A))),
                              ),
                              // Status Dropdown
                              SizedBox(
                                width: 115,
                                height: 38,
                                child: DropdownButtonFormField<String>(
                                  initialValue: rm.status,
                                  decoration: InputDecoration(
                                    contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
                                    isDense: true,
                                  ),
                                  items: const [
                                    DropdownMenuItem(value: 'CLEAN', child: Text('Clean', style: TextStyle(fontSize: 11.5))),
                                    DropdownMenuItem(value: 'DIRTY', child: Text('Dirty', style: TextStyle(fontSize: 11.5))),
                                    DropdownMenuItem(value: 'MAINTENANCE', child: Text('Closed', style: TextStyle(fontSize: 11.5))),
                                  ],
                                  onChanged: (v) {
                                    if (v != null) {
                                      setModalState(() {
                                        draftRooms[idx] = rm.copyWith(status: v);
                                      });
                                    }
                                  },
                                ),
                              ),
                              const SizedBox(width: 8),
                              // Delete Button
                              SizedBox(
                                width: 40,
                                child: IconButton(
                                  icon: const Icon(Icons.delete_outline, color: Color(0xFFDC2626), size: 18),
                                  onPressed: () {
                                    setModalState(() {
                                      draftRooms.removeAt(idx);
                                    });
                                  },
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 14),
                  // Bottom Buttons
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () {
                          setModalState(() {
                            final nextNum = (draftRooms.length + 101).toString();
                            draftRooms.add(
                              Room(
                                id: 'r$nextNum',
                                roomNumber: nextNum,
                                floor: 1,
                                status: 'CLEAN',
                                roomTypeId: 'cat_ac',
                                roomTypeCode: 'DELUXE_AC',
                                roomTypeName: 'Deluxe AC Room',
                                basePrice: 2000.0,
                              ),
                            );
                          });
                        },
                        icon: const Icon(Icons.add, size: 16),
                        label: const Text('Add Another Room'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF2563EB),
                          side: const BorderSide(color: Color(0xFF2563EB)),
                        ),
                      ),
                      Row(
                        children: [
                          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
                          const SizedBox(width: 8),
                          ElevatedButton.icon(
                            onPressed: saving
                                ? null
                                : () async {
                                    setModalState(() => saving = true);
                                    await _api.saveAllRooms(draftRooms);
                                    await _config.refresh();
                                    if (ctx.mounted) Navigator.pop(ctx);
                                    if (mounted) {
                                      setState(() {});
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(
                                          content: Text('Room numbers and AC categories updated successfully!'),
                                          backgroundColor: Color(0xFF16A34A),
                                        ),
                                      );
                                    }
                                  },
                            icon: const Icon(Icons.check, size: 16),
                            label: Text(saving ? 'Saving...' : 'Save All Changes'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF2563EB),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _openChannelDialog({OtaChannel? existing}) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final commCtrl = TextEditingController(
        text: existing != null ? (existing.commissionRate * 100).round().toString() : '15');
    bool isActive = existing?.isActive ?? true;
    bool saving = false;

    try {
      await showDialog(
        context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text(existing != null ? 'Edit ${existing.name}' : 'Add Booking Platform / OTA'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Platform Name *', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                TextField(controller: nameCtrl, decoration: const InputDecoration(hintText: 'e.g. Treebo, Agoda, Booking.com')),
                const SizedBox(height: 10),
                const Text('Commission (%)', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                TextField(controller: commCtrl, keyboardType: TextInputType.number),
                const SizedBox(height: 10),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Active Booking Channel', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                  value: isActive,
                  onChanged: (v) => setModalState(() => isActive = v),
                ),
              ],
            ),
          ),
          actions: [
            if (existing != null && existing.id.isNotEmpty)
              TextButton(
                onPressed: () async {
                  await _api.deleteChannel(existing.id);
                  if (ctx.mounted) Navigator.pop(ctx);
                  await _config.refresh();
                },
                child: const Text('Remove', style: TextStyle(color: AppTheme.errorRed)),
              ),
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: saving
                  ? null
                  : () async {
                      if (nameCtrl.text.trim().isEmpty) return;
                      setModalState(() => saving = true);
                      final pct = (double.tryParse(commCtrl.text.trim()) ?? 0) / 100.0;
                      final res = await _api.saveChannel({
                        if (existing != null && existing.id.isNotEmpty) 'id': existing.id,
                        'name': nameCtrl.text.trim(),
                        'commissionRate': pct,
                        'isActive': isActive,
                      });
                      if (!ctx.mounted) return;
                      if (res['success'] == true) {
                        Navigator.pop(ctx);
                        await _config.refresh();
                      } else {
                        setModalState(() => saving = false);
                        if (res['statusCode'] == 401) {
                          final ok = await showQuickAuthDialog(ctx);
                          if (ok && ctx.mounted) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              const SnackBar(content: Text('Signed in! Click Save Platform again.')),
                            );
                          }
                        } else {
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            SnackBar(
                              content: Text(res['error']?.toString() ?? 'Failed to save platform'),
                              backgroundColor: AppTheme.errorRed,
                            ),
                          );
                        }
                      }
                    },
              style: ElevatedButton.styleFrom(backgroundColor: AppTheme.primaryContainer, foregroundColor: Colors.white),
              child: Text(saving ? 'Saving...' : 'Save Platform'),
            ),
          ],
        ),
      ),
    );
    } finally {
      nameCtrl.dispose();
      commCtrl.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final tabs = [
      ('Hotel, GST & Policies', Icons.tune),
      ('Room Categories & Rates (${_config.roomCatalog.length})', Icons.bed_outlined),
      ('Rooms & Maintenance (${_config.rooms.length})', Icons.layers_outlined),
      ('OTA Platforms (${_config.channels.length})', Icons.hub_outlined),
      ('Bar & Restaurant POS Settings', Icons.point_of_sale_outlined),
    ];

    final canEditSettings = _auth.isAuthenticated && _auth.canEditHotelSettings;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!canEditSettings) ...[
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
                        'Sign in with Admin/Manager password to save GST, policies, or OTA changes.',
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
              spacing: 12,
              runSpacing: 10,
              children: [
                const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Hotel Setup, GST & Master Configuration', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: AppTheme.textPrimary)),
                    SizedBox(height: 4),
                    Text('Edit room prices, closed maintenance rooms, GST %, Wi-Fi, timings, and OTA platforms without changing any code.', style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
                  ],
                ),
                OutlinedButton.icon(
                  onPressed: _refresh,
                  icon: const Icon(Icons.refresh, size: 15),
                  label: const Text('Reload Live DB', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: List.generate(tabs.length, (i) {
              final active = _selectedTab == i;
              return InkWell(
                onTap: () => setState(() => _selectedTab = i),
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                  decoration: BoxDecoration(
                    color: active ? AppTheme.primaryContainer : AppTheme.surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: active ? AppTheme.primaryContainer : AppTheme.border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(tabs[i].$2, size: 15, color: active ? Colors.white : AppTheme.textSecondary),
                      const SizedBox(width: 6),
                      Text(
                        tabs[i].$1,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: active ? Colors.white : AppTheme.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ),
          const SizedBox(height: 20),

          if (_loading)
            const Center(child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator()))
          else if (_selectedTab == 0)
            _buildPoliciesTab()
          else if (_selectedTab == 1)
            _buildRoomTypesTab()
          else if (_selectedTab == 2)
            _buildRoomsTab()
          else if (_selectedTab == 3)
            _buildChannelsTab()
          else
            _buildPosSettingsTab(context),
        ],
      ),
    );
  }

  Widget _buildPoliciesTab() {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Property Info, Tax (GST) & Front Desk Policy Rules', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const Divider(height: 24, color: AppTheme.border),
          LayoutBuilder(
            builder: (context, constraints) {
              final twoCols = constraints.maxWidth > 700;
              final left = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _field('Hotel / Resort Name', _nameCtrl),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(child: _field('Front Desk Phone', _phoneCtrl)),
                      const SizedBox(width: 12),
                      Expanded(child: _field('Email', _emailCtrl)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(child: _field('Address', _addressCtrl)),
                      const SizedBox(width: 12),
                      Expanded(child: _field('City', _cityCtrl)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(child: _field('Guest Wi-Fi SSID', _wifiSsidCtrl)),
                      const SizedBox(width: 12),
                      Expanded(child: _field('Wi-Fi Password', _wifiPwCtrl)),
                    ],
                  ),
                ],
              );

              final right = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: _field('Hospitality GST (%)', _gstCtrl, number: true)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Tax Calculation Mode', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                            const SizedBox(height: 4),
                            DropdownButtonFormField<bool>(
                              initialValue: _gstInclusive,
                              items: const [
                                DropdownMenuItem(value: false, child: Text('Exclusive (+GST added)')),
                                DropdownMenuItem(value: true, child: Text('Inclusive (Inside rate)')),
                              ],
                              onChanged: (v) {
                                if (v != null) setState(() => _gstInclusive = v);
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: _field('Hotel GSTIN (Tax ID)', _gstinCtrl, hint: '32AXTPS9216Q1ZF'),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _field('Invoice Prefix', _invoicePrefixCtrl, hint: 'VP-INV-'),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _field('Next Invoice No.', _invoiceSeqCtrl, number: true, hint: '224'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(child: _field('Check-In Time', _checkInCtrl)),
                      const SizedBox(width: 12),
                      Expanded(child: _field('Check-Out Time', _checkOutCtrl)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _field('Monthly Revenue Target (₹)', _targetCtrl, number: true),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppTheme.surfaceLow,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppTheme.border),
                    ),
                    child: CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: !_allowRateReduction,
                      onChanged: (v) => setState(() => _allowRateReduction = !(v ?? true)),
                      title: const Text('Block Front Desk Rate Reductions', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                      subtitle: const Text('Locks booking rate below room catalog price (only surcharges permitted).', style: TextStyle(fontSize: 11)),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppTheme.surfaceLow,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppTheme.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.admin_panel_settings, size: 18, color: AppTheme.primaryContainer),
                            const SizedBox(width: 8),
                            const Text('Resort Manager Approvals (Admin Controls)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                            const Spacer(),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: _auth.currentUser.role == UserRole.managerAdmin
                                    ? AppTheme.primaryFixed.withValues(alpha: 0.5)
                                    : Colors.grey.shade200,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                _auth.currentUser.role == UserRole.managerAdmin ? 'ADMIN ACTIVE' : 'VIEW ONLY',
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                  color: _auth.currentUser.role == UserRole.managerAdmin ? AppTheme.primary : AppTheme.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Granular toggles governing every action and module the Resort Manager can access. Disabled by default unless approved by the Owner/Admin.',
                          style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                        ),
                        const Divider(height: 16, color: AppTheme.border),
                        _managerSwitch(
                          title: 'Overview Dashboard Access',
                          subtitle: 'View occupancy rates, today arrivals queue, and revenue summary cards.',
                          value: _allowManagerDashboard,
                          onChanged: _auth.currentUser.role == UserRole.managerAdmin
                              ? (v) => setState(() => _allowManagerDashboard = v)
                              : null,
                        ),
                        _managerSwitch(
                          title: 'Financial Reports & Ledgers',
                          subtitle: 'View ADR, RevPAR, 5% GST tax ledgers, and revenue reports.',
                          value: _allowManagerReports,
                          onChanged: _auth.currentUser.role == UserRole.managerAdmin
                              ? (v) => setState(() => _allowManagerReports = v)
                              : null,
                        ),
                        _managerSwitch(
                          title: 'Room Price & Tariff Editing',
                          subtitle: 'Modify catalog room nightly rates and peak pricing.',
                          value: _allowManagerPriceEdit,
                          onChanged: _auth.currentUser.role == UserRole.managerAdmin
                              ? (v) async {
                                  setState(() => _allowManagerPriceEdit = v);
                                  _auth.updateManagerPermissions(allowPriceEdit: v);
                                  await _config.updateSettings({'allowManagerPriceEdit': v});
                                  if (!mounted || !context.mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        v
                                            ? 'Resort Manager Price Editing is now ENABLED.'
                                            : 'Resort Manager Price Editing is now DISABLED.',
                                      ),
                                      backgroundColor: v ? const Color(0xFF16A34A) : const Color(0xFFDC2626),
                                      duration: const Duration(seconds: 3),
                                    ),
                                  );
                                }
                              : null,
                        ),
                        _managerSwitch(
                          title: 'OTA Channel Connections & Sync',
                          subtitle: 'Connect OTAs, edit channel credentials, and trigger 2-way sync.',
                          value: _allowManagerOtaSync,
                          onChanged: _auth.currentUser.role == UserRole.managerAdmin
                              ? (v) => setState(() => _allowManagerOtaSync = v)
                              : null,
                        ),
                        _managerSwitch(
                          title: 'Staff Management & Passwords',
                          subtitle: 'Create staff accounts and reset team passwords.',
                          value: _allowManagerStaffManagement,
                          onChanged: _auth.currentUser.role == UserRole.managerAdmin
                              ? (v) => setState(() => _allowManagerStaffManagement = v)
                              : null,
                        ),
                        _managerSwitch(
                          title: 'Hotel Setup & Policies Editing',
                          subtitle: 'Edit Wi-Fi, check-in/out timings, GST %, and policies.',
                          value: _allowManagerSettingsEdit,
                          onChanged: _auth.currentUser.role == UserRole.managerAdmin
                              ? (v) => setState(() => _allowManagerSettingsEdit = v)
                              : null,
                        ),
                        _managerSwitch(
                          title: 'Housekeeping Hub Access',
                          subtitle: 'Monitor room cleanliness, mark clean/dirty, and assign maids.',
                          value: _allowManagerHousekeeping,
                          onChanged: _auth.currentUser.role == UserRole.managerAdmin
                              ? (v) => setState(() => _allowManagerHousekeeping = v)
                              : null,
                        ),
                        _managerSwitch(
                          title: 'Guest Directory & CRM Access',
                          subtitle: 'Search customer directory, stay records, and view KYC ID proofs.',
                          value: _allowManagerGuestDirectory,
                          onChanged: _auth.currentUser.role == UserRole.managerAdmin
                              ? (v) => setState(() => _allowManagerGuestDirectory = v)
                              : null,
                        ),
                        _managerSwitch(
                          title: 'Front Desk Operations Access',
                          subtitle: 'Check-in arrivals, issue keys, and process guest check-outs.',
                          value: _allowManagerFrontDesk,
                          onChanged: (_auth.currentUser.role == UserRole.managerAdmin ||
                                  _auth.currentUser.role == UserRole.superAdmin)
                              ? (v) => setState(() => _allowManagerFrontDesk = v)
                              : null,
                        ),
                        _managerSwitch(
                          title: 'Bar & Restaurant POS Portal Switch',
                          subtitle: 'Allow Resort Manager to switch into Bar & Restaurant POS without signing out (Admin-controlled).',
                          value: _allowManagerPosAccess,
                          onChanged: (_auth.currentUser.role == UserRole.managerAdmin ||
                                  _auth.currentUser.role == UserRole.superAdmin)
                              ? (v) async {
                                  setState(() => _allowManagerPosAccess = v);
                                  _auth.updateManagerPermissions(allowPosAccess: v);
                                  await _config.updateSettings({'allowManagerPosAccess': v});
                                  await AuditService().logEvent(
                                    actor: '${_auth.currentUser.name} (${_auth.currentUser.roleCode})',
                                    action: v ? 'MANAGER_POS_ACCESS_ENABLED' : 'MANAGER_POS_ACCESS_DISABLED',
                                    entity: 'Manager Portal Permissions',
                                    desc: v
                                        ? 'Admin enabled Resort Manager switching to Bar & Restaurant POS.'
                                        : 'Admin disabled Resort Manager switching to Bar & Restaurant POS.',
                                    category: 'SECURITY',
                                  );
                                  if (!mounted || !context.mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        v
                                            ? 'Resort Manager Bar & Restaurant POS switch is now ENABLED.'
                                            : 'Resort Manager Bar & Restaurant POS switch is now DISABLED.',
                                      ),
                                      backgroundColor: v ? const Color(0xFF16A34A) : const Color(0xFFDC2626),
                                      duration: const Duration(seconds: 3),
                                    ),
                                  );
                                }
                              : null,
                        ),
                        _managerSwitch(
                          title: 'Reception Room Order & Bar/Restaurant Switch',
                          subtitle: 'Allow Reception & Housekeeping to switch into Bar & Restaurant POS to take room service orders (Admin-controlled).',
                          value: _allowReceptionPosAccess,
                          onChanged: (_auth.currentUser.role == UserRole.managerAdmin ||
                                  _auth.currentUser.role == UserRole.superAdmin)
                              ? (v) async {
                                  setState(() => _allowReceptionPosAccess = v);
                                  _auth.updateManagerPermissions(allowReceptionPosAccess: v);
                                  await _config.updateSettings({'allowReceptionPosAccess': v});
                                  await AuditService().logEvent(
                                    actor: '${_auth.currentUser.name} (${_auth.currentUser.roleCode})',
                                    action: v ? 'RECEPTION_POS_ACCESS_ENABLED' : 'RECEPTION_POS_ACCESS_DISABLED',
                                    entity: 'Reception Portal Permissions',
                                    desc: v
                                        ? 'Admin enabled Reception switching to Bar & Restaurant POS for room orders.'
                                        : 'Admin disabled Reception switching to Bar & Restaurant POS.',
                                    category: 'SECURITY',
                                  );
                                  if (!mounted || !context.mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        v
                                            ? 'Reception Bar & Restaurant POS switch is now ENABLED.'
                                            : 'Reception Bar & Restaurant POS switch is now DISABLED.',
                                      ),
                                      backgroundColor: v ? const Color(0xFF16A34A) : const Color(0xFFDC2626),
                                      duration: const Duration(seconds: 3),
                                    ),
                                  );
                                }
                              : null,
                        ),
                      ],
                    ),
                  ),
                ],
              );

              if (twoCols) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: left),
                    const SizedBox(width: 24),
                    Expanded(child: right),
                  ],
                );
              }
              return Column(children: [left, const SizedBox(height: 20), right]);
            },
          ),
          const SizedBox(height: 20),
          Align(
            alignment: Alignment.centerRight,
            child: ElevatedButton.icon(
              onPressed: _savingPolicy ? null : _saveHotelPolicies,
              icon: const Icon(Icons.save_outlined, size: 16),
              label: Text(_savingPolicy ? 'Saving...' : 'Save Hotel & Tax Settings', style: const TextStyle(fontWeight: FontWeight.w700)),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primaryContainer,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
              ),
            ),
          ),
          if (_auth.currentUser.role == UserRole.superAdmin ||
              _auth.currentUser.role == UserRole.managerAdmin) ...[
            const SizedBox(height: 24),
            _buildSelfRelianceVaultCard(context),
          ],
        ],
      ),
    );
  }

  Widget _buildSelfRelianceVaultCard(BuildContext context) {
    final posStore = context.read<POSStore>();
    final offline = OfflineSyncService();
    return FutureBuilder<Map<String, dynamic>?>(
      future: BackupService().fetchLocalServerHealth(),
      builder: (context, snap) {
        final health = snap.data;
        final vaultOnline = health != null && health['ok'] == true;
        final lastVault = health?['vaultSavedAt']?.toString();
        return Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFCBD5E1)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE0F2FE),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.verified_user_outlined, color: Color(0xFF0369A1), size: 20),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Self-Reliance, Local Disk Vault & Integrity Backups',
                          style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: AppTheme.textPrimary),
                        ),
                        SizedBox(height: 2),
                        Text(
                          '100% offline-capable Hive cache + local host disk vault + SHA-256 verified JSON snapshots.',
                          style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _vaultStatusChip(
                    icon: Icons.storage_rounded,
                    label: 'Local Browser Cache: Active',
                    color: AppTheme.cleanGreen,
                  ),
                  _vaultStatusChip(
                    icon: vaultOnline ? Icons.dns_outlined : Icons.cloud_off,
                    label: vaultOnline
                        ? 'Local Server Disk Vault: Connected${lastVault != null ? ' (Saved)' : ''}'
                        : 'Local Server Vault: Offline Standby',
                    color: vaultOnline ? AppTheme.cleanGreen : const Color(0xFFB45309),
                  ),
                  _vaultStatusChip(
                    icon: Icons.sync,
                    label: 'Pending Sync Queue: ${offline.pendingCount}',
                    color: offline.pendingCount > 0 ? const Color(0xFFB45309) : AppTheme.primary,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  ElevatedButton.icon(
                    onPressed: () async {
                      final res = await BackupService().syncToLocalVault(
                        posStore: posStore,
                        auditEvent: true,
                      );
                      if (!context.mounted) return;
                      final ok = res['ok'] == true;
                      final msg = ok
                          ? 'Snapshot synced & verified on local server disk.'
                          : 'Local vault sync failed: ${res['error'] ?? 'Unavailable'}';
                      setState(() {
                        _vaultFeedbackMsg = msg;
                        _vaultFeedbackIsError = !ok;
                      });
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          backgroundColor: ok ? AppTheme.cleanGreen : AppTheme.errorRed,
                          content: Text(msg),
                        ),
                      );
                    },
                    icon: const Icon(Icons.backup_outlined, size: 16),
                    label: const Text('Sync Snapshot to Local Disk'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0369A1),
                      foregroundColor: Colors.white,
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: () async {
                      await BackupService().downloadSnapshotFile(posStore: posStore);
                      if (!context.mounted) return;
                      const msg = 'Full JSON backup downloaded with SHA-256 integrity checksum.';
                      setState(() {
                        _vaultFeedbackMsg = msg;
                        _vaultFeedbackIsError = false;
                      });
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          backgroundColor: AppTheme.cleanGreen,
                          content: Text(msg),
                        ),
                      );
                    },
                    icon: const Icon(Icons.download_outlined, size: 16),
                    label: const Text('Download Full Backup (.json)'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final picked = await FilePicker.pickFile(
                        type: FileType.custom,
                        allowedExtensions: ['json'],
                      );
                      if (picked == null) return;
                      final bytes = await picked.readAsBytes();
                      final raw = utf8.decode(bytes, allowMalformed: false);
                      final res = await BackupService().restoreFromJsonString(
                        rawJson: raw,
                        posStore: posStore,
                      );
                      if (!context.mounted) return;
                      final ok = res['success'] == true;
                      final msg = ok
                          ? 'Verified backup restored across PMS & POS!'
                          : (res['error']?.toString() ?? 'Restore failed.');
                      setState(() {
                        _vaultFeedbackMsg = msg;
                        _vaultFeedbackIsError = !ok;
                      });
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          backgroundColor: ok ? AppTheme.cleanGreen : AppTheme.errorRed,
                          content: Text(msg),
                        ),
                      );
                      if (ok) _refresh();
                    },
                    icon: const Icon(Icons.restore_page_outlined, size: 16),
                    label: const Text('Restore from Backup File'),
                  ),
                  if (vaultOnline)
                    OutlinedButton.icon(
                      onPressed: () async {
                        final res = await BackupService().restoreFromLocalVault(posStore: posStore);
                        if (!context.mounted) return;
                        final ok = res['success'] == true;
                        final msg = ok
                            ? 'Restored latest snapshot from local server disk!'
                            : (res['error']?.toString() ?? 'Vault restore failed.');
                        setState(() {
                          _vaultFeedbackMsg = msg;
                          _vaultFeedbackIsError = !ok;
                        });
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            backgroundColor: ok ? AppTheme.cleanGreen : AppTheme.errorRed,
                            content: Text(msg),
                          ),
                        );
                        if (ok) _refresh();
                      },
                      icon: const Icon(Icons.history_edu_outlined, size: 16),
                      label: const Text('Restore from Local Vault'),
                    ),
                  if (offline.pendingCount > 0)
                    OutlinedButton.icon(
                      onPressed: () async {
                        final count = await offline.syncPendingQueue(headers: ApiService.authHeaders());
                        if (!context.mounted) return;
                        final msg = 'Replayed $count queued offline operation(s).';
                        setState(() {
                          _vaultFeedbackMsg = msg;
                          _vaultFeedbackIsError = false;
                        });
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            backgroundColor: AppTheme.cleanGreen,
                            content: Text(msg),
                          ),
                        );
                      },
                      icon: const Icon(Icons.cloud_sync_outlined, size: 16),
                      label: const Text('Replay Offline Queue'),
                    ),
                ],
              ),
              if (_vaultFeedbackMsg != null) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  decoration: BoxDecoration(
                    color: _vaultFeedbackIsError
                        ? const Color(0xFFFEF2F2)
                        : const Color(0xFFECFDF5),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: _vaultFeedbackIsError
                          ? const Color(0xFFFCA5A5)
                          : const Color(0xFF6EE7B7),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _vaultFeedbackIsError ? Icons.error_outline : Icons.check_circle_outline,
                        size: 16,
                        color: _vaultFeedbackIsError ? AppTheme.errorRed : AppTheme.cleanGreen,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _vaultFeedbackMsg!,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: _vaultFeedbackIsError ? AppTheme.errorRed : const Color(0xFF065F46),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _vaultStatusChip({
    required IconData icon,
    required String label,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: color),
          ),
        ],
      ),
    );
  }

  Widget _field(String label, TextEditingController ctrl, {bool number = false, String? hint}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: AppTheme.textPrimary)),
        const SizedBox(height: 4),
        TextField(
          controller: ctrl,
          keyboardType: number ? TextInputType.number : TextInputType.text,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
          decoration: InputDecoration(
            hintText: hint,
            isDense: true,
            filled: true,
            fillColor: const Color(0xFFF8FAFC),
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: Color(0xFF94A3B8), width: 1.2),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: Color(0xFFCBD5E1), width: 1.2),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: AppTheme.primaryContainer, width: 1.8),
            ),
          ),
        ),
      ],
    );
  }

  Widget _managerSwitch({
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool>? onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: SwitchListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        value: value,
        activeColor: AppTheme.primaryContainer,
        onChanged: onChanged,
        title: Text(title, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppTheme.textPrimary)),
        subtitle: Text(subtitle, style: const TextStyle(fontSize: 10.5, color: AppTheme.textSecondary)),
      ),
    );
  }

  Widget _buildRoomTypesTab() {
    final isAdmin = _auth.currentUser.role == UserRole.managerAdmin;
    final isManager = _auth.currentUser.role == UserRole.manager;
    final canEditPrices = isAdmin || (isManager && _allowManagerPriceEdit);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (isAdmin)
          Container(
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: _allowManagerPriceEdit ? const Color(0xFFF0FDF4) : const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: _allowManagerPriceEdit ? const Color(0xFF86EFAC) : const Color(0xFFFECACA),
              ),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: _allowManagerPriceEdit ? const Color(0xFFDCFCE7) : const Color(0xFFFEE2E2),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    _allowManagerPriceEdit ? Icons.lock_open_rounded : Icons.lock_rounded,
                    size: 20,
                    color: _allowManagerPriceEdit ? const Color(0xFF16A34A) : const Color(0xFFDC2626),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Text(
                            'Resort Manager Room Price Editing: ',
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppTheme.textPrimary),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: _allowManagerPriceEdit ? const Color(0xFF16A34A) : const Color(0xFFDC2626),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              _allowManagerPriceEdit ? 'ENABLED' : 'DISABLED',
                              style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Colors.white),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        _allowManagerPriceEdit
                            ? 'The Resort Manager is permitted to modify room tariffs, edit prices, and add categories.'
                            : 'The Resort Manager cannot change room rates. Toggle ON to grant manager price editing access.',
                        style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Switch(
                  value: _allowManagerPriceEdit,
                  activeColor: const Color(0xFF16A34A),
                  onChanged: (v) async {
                    setState(() => _allowManagerPriceEdit = v);
                    _auth.updateManagerPermissions(allowPriceEdit: v);
                    await _config.updateSettings({'allowManagerPriceEdit': v});
                    if (!mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          v
                              ? 'Resort Manager Room Price Editing is now ENABLED.'
                              : 'Resort Manager Room Price Editing is now DISABLED.',
                        ),
                        backgroundColor: v ? const Color(0xFF16A34A) : const Color(0xFFDC2626),
                        duration: const Duration(seconds: 3),
                      ),
                    );
                  },
                ),
              ],
            ),
          )
        else if (isManager)
          Container(
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: _allowManagerPriceEdit ? const Color(0xFFF0FDF4) : const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: _allowManagerPriceEdit ? const Color(0xFF86EFAC) : const Color(0xFFFECACA),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  _allowManagerPriceEdit ? Icons.check_circle_outline : Icons.lock_outline,
                  size: 20,
                  color: _allowManagerPriceEdit ? const Color(0xFF16A34A) : const Color(0xFFDC2626),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _allowManagerPriceEdit
                            ? 'Manager Price Editing Permission: ACTIVE'
                            : 'Manager Price Editing: LOCKED BY ADMIN',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: _allowManagerPriceEdit ? const Color(0xFF16A34A) : const Color(0xFFDC2626),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _allowManagerPriceEdit
                            ? 'You are authorized by the Owner / Admin to edit room nightly rates and manage room categories.'
                            : 'The Owner / Admin has locked room price editing. You cannot change room prices or add categories.',
                        style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text('Manage Room Categories & Standard Nightly Tariffs', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            ElevatedButton.icon(
              onPressed: canEditPrices ? () => _openRoomTypeDialog() : null,
              icon: Icon(canEditPrices ? Icons.add : Icons.lock, size: 16),
              label: Text(canEditPrices ? 'Add Room Category' : 'Add Category (Admin Locked)'),
              style: ElevatedButton.styleFrom(
                backgroundColor: canEditPrices ? AppTheme.primaryContainer : Colors.grey.shade400,
                foregroundColor: Colors.white,
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 14,
          runSpacing: 14,
          children: _config.roomCatalog.map((rt) {
            return SizedBox(
              width: 300,
              child: Container(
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
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(color: AppTheme.primaryFixed, borderRadius: BorderRadius.circular(6)),
                          child: Text(rt.code, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppTheme.primary)),
                        ),
                        Text('₹${rt.price.toInt()}/night', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppTheme.textPrimary)),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(rt.name, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Builder(
                      builder: (_) {
                        final isNonAc = rt.name.toLowerCase().contains('non') || rt.code.toUpperCase() == 'DNAC';
                        final matchingRooms = _config.rooms.where((r) {
                          final rn = r.roomTypeName.toLowerCase();
                          return isNonAc ? rn.contains('non') : (rn.contains('ac') && !rn.contains('non'));
                        }).length;
                        final unitCount = matchingRooms > 0 ? matchingRooms : rt.totalUnits;
                        return Text('$unitCount Active Units • Max ${rt.maxOccupancy} Guests', style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary));
                      },
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: canEditPrices ? () => _openRoomTypeDialog(existing: rt) : null,
                        icon: Icon(canEditPrices ? Icons.edit : Icons.lock, size: 14),
                        label: Text(canEditPrices ? 'Edit Category & Price' : 'Price Locked by Admin'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: canEditPrices ? AppTheme.primary : Colors.grey.shade500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  Widget _buildRoomsTab() {
    final acCount = _config.rooms.where((r) => r.roomTypeName.toLowerCase().contains('ac') && !r.roomTypeName.toLowerCase().contains('non')).length;
    final nonAcCount = _config.rooms.length - acCount;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 10,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Physical Rooms, AC / Non-AC & Maintenance Status', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                const SizedBox(height: 3),
                Text(
                  'Total: ${_config.rooms.length} Rooms ($acCount AC • $nonAcCount Non-AC) • Tap the AC pill to toggle instantly, or click Edit to configure room numbers.',
                  style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                ),
              ],
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                OutlinedButton.icon(
                  onPressed: () => _openBulkRoomManagerDialog(),
                  icon: const Icon(Icons.tune, size: 16),
                  label: const Text('Bulk AC & Room Manager', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF2563EB),
                    side: const BorderSide(color: Color(0xFF2563EB)),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                ),
                const SizedBox(width: 10),
                ElevatedButton.icon(
                  onPressed: () => _openRoomDialog(),
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('Add Physical Room', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2563EB),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: _config.rooms.map((rm) {
            final isAc = rm.roomTypeName.toLowerCase().contains('ac') && !rm.roomTypeName.toLowerCase().contains('non');
            final isMaint = rm.status == 'MAINTENANCE';
            final statusColor = isMaint
                ? AppTheme.errorRed
                : (rm.status == 'DIRTY' ? AppTheme.dirtyAmber : AppTheme.cleanGreen);

            return Container(
              width: 210,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: isMaint ? AppTheme.errorRed.withValues(alpha: 0.5) : const Color(0xFFE2E8F0),
                  width: 1.2,
                ),
                boxShadow: const [
                  BoxShadow(color: Color(0x08000000), blurRadius: 8, offset: Offset(0, 2)),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Text('Room ${rm.roomNumber}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Color(0xFF0F172A))),
                          const SizedBox(width: 6),
                          Container(width: 8, height: 8, decoration: BoxDecoration(color: statusColor, shape: BoxShape.circle)),
                        ],
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(color: const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(4)),
                        child: Text('Floor ${rm.floor}', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF64748B))),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  // Interactive AC / Non-AC Pill Toggle
                  InkWell(
                    onTap: () async {
                      final newIsAc = !isAc;
                      await _api.saveRoom({
                        'id': rm.id,
                        'propertyId': _config.property.id,
                        'roomNumber': rm.roomNumber,
                        'floor': rm.floor,
                        'status': rm.status,
                        'roomTypeId': newIsAc ? 'cat_ac' : 'cat_non_ac',
                        'roomTypeCode': newIsAc ? 'DELUXE_AC' : 'DELUXE_NON_AC',
                        'roomTypeName': newIsAc ? 'Deluxe AC Room' : 'Deluxe Non-AC Room',
                        'basePrice': newIsAc ? 2000.0 : 1700.0,
                      });
                      await _config.refresh();
                      if (mounted) {
                        setState(() {});
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('Room ${rm.roomNumber} switched to ${newIsAc ? 'Deluxe AC Room (₹2,000)' : 'Deluxe Non-AC Room (₹1,700)'}.'),
                            duration: const Duration(seconds: 2),
                            backgroundColor: newIsAc ? const Color(0xFF2563EB) : const Color(0xFF16A34A),
                          ),
                        );
                      }
                    },
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                      decoration: BoxDecoration(
                        color: isAc ? const Color(0xFFEFF6FF) : const Color(0xFFF0FDF4),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: isAc ? const Color(0xFFBFDBFE) : const Color(0xFFBBF7D0)),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Icon(isAc ? Icons.ac_unit : Icons.air, size: 14, color: isAc ? const Color(0xFF2563EB) : const Color(0xFF16A34A)),
                              const SizedBox(width: 6),
                              Text(
                                isAc ? 'AC Room' : 'Non-AC Room',
                                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: isAc ? const Color(0xFF1D4ED8) : const Color(0xFF15803D)),
                              ),
                            ],
                          ),
                          Text(
                            rm.basePrice > 0 ? '₹${rm.basePrice.toStringAsFixed(0)}' : (isAc ? '₹2,000' : '₹1,700'),
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: isAc ? const Color(0xFF1D4ED8) : const Color(0xFF15803D)),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        isMaint ? 'CLOSED (MAINT)' : rm.status,
                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: statusColor),
                      ),
                      InkWell(
                        onTap: () => _openRoomDialog(existing: rm),
                        child: const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                          child: Row(
                            children: [
                              Icon(Icons.edit, size: 13, color: Color(0xFF2563EB)),
                              SizedBox(width: 2),
                              Text('Edit', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF2563EB))),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  Widget _buildChannelsTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text('OTA Platforms & Channel Commissions', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            ElevatedButton.icon(
              onPressed: () => _openChannelDialog(),
              icon: const Icon(Icons.add, size: 16),
              label: const Text('Add Platform'),
              style: ElevatedButton.styleFrom(backgroundColor: AppTheme.primaryContainer, foregroundColor: Colors.white),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 14,
          runSpacing: 14,
          children: _config.channels.map((ch) {
            return Container(
              width: 260,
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
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(ch.name, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: !ch.isActive
                              ? AppTheme.surfaceLow
                              : (ch.syncStatus == 'CONNECTED'
                                  ? AppTheme.cleanGreenLight
                                  : AppTheme.dirtyAmberLight),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          !ch.isActive
                              ? 'OFF'
                              : (ch.syncStatus == 'CONNECTED'
                                  ? 'ACTIVE • SYNCED'
                                  : 'SETUP REQUIRED'),
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                            color: !ch.isActive
                                ? AppTheme.textMuted
                                : (ch.syncStatus == 'CONNECTED'
                                    ? AppTheme.cleanGreen
                                    : AppTheme.dirtyAmber),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text('Code: ${ch.code}', style: const TextStyle(fontSize: 10.5, fontFamily: 'monospace', color: AppTheme.textMuted)),
                  const SizedBox(height: 6),
                  Text('Commission: ${(ch.commissionRate * 100).toStringAsFixed(1)}%', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppTheme.primary)),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () => _openChannelDialog(existing: ch),
                      icon: const Icon(Icons.edit, size: 14),
                      label: const Text('Edit Platform'),
                    ),
                  ),
                ],
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  Widget _buildPosSettingsTab(BuildContext context) {
    final store = context.watch<POSStore>();
    final profile = store.storeProfile;
    final bool isAdminOnly = _auth.isAuthenticated &&
        (_auth.currentUser.role == UserRole.managerAdmin ||
            _auth.currentUser.role == UserRole.superAdmin);
    final headerCtrl = TextEditingController(text: profile.hotelName);
    final taglineCtrl = TextEditingController(text: profile.tagline);
    final footerCtrl = TextEditingController(text: profile.receiptFooter);
    final gstinCtrl = TextEditingController(text: profile.gstin);
    final fl3Ctrl = TextEditingController(text: profile.licenseNo);
    final upiCtrl = TextEditingController(text: profile.upiId);
    final foodGstCtrl =
        TextEditingController(text: profile.foodGstPercent.toStringAsFixed(1));
    final liquorTaxCtrl = TextEditingController(
        text: profile.liquorTaxPercent.toStringAsFixed(1));
    final liquorLabelCtrl = TextEditingController(text: profile.liquorTaxLabel);
    final svcCtrl = TextEditingController(
        text: profile.serviceChargePercent.toStringAsFixed(1));
    final barPrinterCtrl =
        TextEditingController(text: profile.barPrinterName);
    final kitchenPrinterCtrl =
        TextEditingController(text: profile.kitchenPrinterName);
    final hhStartCtrl =
        TextEditingController(text: profile.happyHourStartHour.toString());
    final hhEndCtrl =
        TextEditingController(text: profile.happyHourEndHour.toString());
    final hhDiscCtrl = TextEditingController(
        text: profile.happyHourDiscountPercent.toStringAsFixed(0));

    bool autoSvc = profile.autoApplyServiceCharge;
    bool hhEnabled = profile.happyHourScheduleEnabled;

    return StatefulBuilder(
      builder: (ctx, setTabState) => Container(
        padding: const EdgeInsets.all(22),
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
              runSpacing: 10,
              children: [
                const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Bar & Restaurant POS Taxes, Receipt Header/Footer, Printers & Happy Hour',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'All settings sync live with Bar & Kitchen POS terminals and thermal receipts.',
                      style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () {
                        showDialog(
                          context: context,
                          builder: (_) => Dialog(
                            insetPadding: const EdgeInsets.all(24),
                            backgroundColor: const Color(0xFFF5F6F8),
                            child: SizedBox(
                              width: 1120,
                              height: 740,
                              child: Theme(
                                data: PosTheme.theme,
                                child: Scaffold(
                                  appBar: AppBar(
                                    title: const Text('Menu, Catalog & Combos'),
                                    actions: [
                                      IconButton(
                                        icon: const Icon(Icons.close),
                                        onPressed: () => Navigator.pop(context),
                                      ),
                                    ],
                                  ),
                                  body: const MenuManagerPanel(),
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.menu_book, size: 16),
                      label: const Text('Open Menu & Catalog CRUD'),
                    ),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primaryContainer,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () async {
                        await store.updateStoreProfile(
                          profile.copyWith(
                            hotelName: headerCtrl.text.trim(),
                            tagline: taglineCtrl.text.trim(),
                            receiptFooter: footerCtrl.text.trim(),
                            address: profile.address,
                            phone: profile.phone,
                            gstin: gstinCtrl.text.trim(),
                            licenseNo: fl3Ctrl.text.trim(),
                            upiId: upiCtrl.text.trim(),
                            foodGstPercent:
                                (double.tryParse(foodGstCtrl.text.trim()) ?? 5.0)
                                    .clamp(0.0, 28.0),
                            liquorTaxPercent:
                                (double.tryParse(liquorTaxCtrl.text.trim()) ?? 0.0)
                                    .clamp(0.0, 100.0),
                            liquorTaxLabel: liquorLabelCtrl.text.trim().isEmpty
                                ? 'Liquor VAT / Excise'
                                : liquorLabelCtrl.text.trim(),
                            serviceChargePercent:
                                (double.tryParse(svcCtrl.text.trim()) ?? 5.0)
                                    .clamp(0.0, 25.0),
                            autoApplyServiceCharge: autoSvc,
                            barPrinterName: barPrinterCtrl.text.trim(),
                            kitchenPrinterName: kitchenPrinterCtrl.text.trim(),
                            happyHourScheduleEnabled: hhEnabled,
                            happyHourStartHour:
                                (int.tryParse(hhStartCtrl.text.trim()) ?? 17)
                                    .clamp(0, 23),
                            happyHourEndHour:
                                (int.tryParse(hhEndCtrl.text.trim()) ?? 20)
                                    .clamp(0, 23),
                            happyHourDiscountPercent:
                                (double.tryParse(hhDiscCtrl.text.trim()) ?? 20.0)
                                    .clamp(0.0, 90.0),
                          ),
                        );
                        await AuditService().logEvent(
                          actor:
                              '${_auth.currentUser.name} (${_auth.currentUser.roleCode})',
                          action: 'POS_SETTINGS_UPDATED',
                          entity: 'Hotel Setup -> POS Config',
                          desc:
                              'Updated Food GST ${foodGstCtrl.text}%, Liquor VAT ${liquorTaxCtrl.text}%, FL3 ${fl3Ctrl.text}, Svc ${svcCtrl.text}%.',
                          category: 'RATE',
                        );
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              backgroundColor: Color(0xFF16A34A),
                              content: Text('Bar & Restaurant POS settings saved live!'),
                            ),
                          );
                        }
                      },
                      icon: const Icon(Icons.save, size: 16),
                      label: const Text('Save POS Settings'),
                    ),
                  ],
                ),
              ],
            ),
            const Divider(height: 24, color: AppTheme.border),
            if (isAdminOnly)
              Container(
                margin: const EdgeInsets.only(bottom: 18),
                height: 560,
                child: const AdminFeatureControlPanel(),
              )
            else
              Container(
                padding: const EdgeInsets.all(14),
                margin: const EdgeInsets.only(bottom: 18),
                decoration: BoxDecoration(
                  color: AppTheme.surfaceLow,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppTheme.borderStrong),
                ),
                child: Row(
                  children: [
                    Icon(Icons.lock_outline, size: 18, color: Colors.amber.shade900),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Admin Only: Only Hotel Admin can toggle POS features, PMS modules, categories, or individual dishes ON / OFF.',
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ),
            Wrap(
              spacing: 14,
              runSpacing: 14,
              children: [
                SizedBox(
                  width: 300,
                  child: TextField(
                    controller: headerCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Receipt Header Title'),
                  ),
                ),
                SizedBox(
                  width: 300,
                  child: TextField(
                    controller: taglineCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Receipt Subheader / Tagline'),
                  ),
                ),
                SizedBox(
                  width: 300,
                  child: TextField(
                    controller: footerCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Receipt Footer Message'),
                  ),
                ),
                SizedBox(
                  width: 220,
                  child: TextField(
                    controller: gstinCtrl,
                    decoration: const InputDecoration(labelText: 'POS GSTIN'),
                  ),
                ),
                SizedBox(
                  width: 240,
                  child: TextField(
                    controller: fl3Ctrl,
                    decoration:
                        const InputDecoration(labelText: 'FL3 Bar License No.'),
                  ),
                ),
                SizedBox(
                  width: 220,
                  child: TextField(
                    controller: upiCtrl,
                    decoration:
                        const InputDecoration(labelText: 'Merchant UPI ID'),
                  ),
                ),
                SizedBox(
                  width: 180,
                  child: TextField(
                    controller: foodGstCtrl,
                    keyboardType: TextInputType.number,
                    decoration:
                        const InputDecoration(labelText: 'Food GST Total %'),
                  ),
                ),
                SizedBox(
                  width: 220,
                  child: TextField(
                    controller: liquorLabelCtrl,
                    decoration:
                        const InputDecoration(labelText: 'Liquor Tax Label'),
                  ),
                ),
                SizedBox(
                  width: 180,
                  child: TextField(
                    controller: liquorTaxCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                        labelText: 'Liquor VAT / Excise %'),
                  ),
                ),
                SizedBox(
                  width: 180,
                  child: TextField(
                    controller: svcCtrl,
                    keyboardType: TextInputType.number,
                    decoration:
                        const InputDecoration(labelText: 'Service Charge %'),
                  ),
                ),
                SizedBox(
                  width: 260,
                  child: TextField(
                    controller: barPrinterCtrl,
                    decoration: const InputDecoration(
                        labelText: 'BOT / Bar Counter Printer'),
                  ),
                ),
                SizedBox(
                  width: 260,
                  child: TextField(
                    controller: kitchenPrinterCtrl,
                    decoration: const InputDecoration(
                        labelText: 'KOT / Kitchen Printer'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Auto-Apply Service Charge on New POS Bills',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
              ),
              value: autoSvc,
              onChanged: (v) => setTabState(() => autoSvc = v),
            ),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF3C7).withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFFCD34D)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Enable Scheduled Happy Hour Pricing',
                      style:
                          TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                    ),
                    value: hhEnabled,
                    onChanged: (v) => setTabState(() => hhEnabled = v),
                  ),
                  Wrap(
                    spacing: 12,
                    runSpacing: 10,
                    children: [
                      SizedBox(
                        width: 160,
                        child: TextField(
                          controller: hhStartCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Start Hour (0-23)',
                            isDense: true,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 160,
                        child: TextField(
                          controller: hhEndCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'End Hour (0-23)',
                            isDense: true,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 160,
                        child: TextField(
                          controller: hhDiscCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Discount %',
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
