import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/models.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart';
import '../services/config_service.dart';
import '../services/pdf_service.dart';
import '../services/realtime_service.dart';
import '../theme/app_theme.dart';
import '../utils/camera_helper.dart';
import '../utils/csv_exporter.dart';
import '../utils/url_launcher_helper.dart';
import '../widgets/edit_bill_guest_name_dialog.dart';
import '../widgets/guest_photo_viewer.dart';
import '../widgets/new_reservation_dialog.dart';
import '../widgets/record_room_payment_dialog.dart';

class GuestDirectoryScreen extends StatefulWidget {
  const GuestDirectoryScreen({super.key});

  @override
  State<GuestDirectoryScreen> createState() => _GuestDirectoryScreenState();
}

class _GuestDirectoryScreenState extends State<GuestDirectoryScreen> {
  final ApiService _api = ApiService();
  final AuthService _auth = AuthService();
  final RealtimeService _realtime = RealtimeService();
  int _lastSyncPulse = 0;
  List<GuestProfile> _guests = [];
  List<Reservation> _reservations = [];
  bool _loading = true;

  String _searchQuery = '';
  String _filterCategory = 'ALL'; // 'ALL', 'PAST', 'IN_HOUSE', 'UPCOMING', 'VIP'
  String _sortBy = 'RECENT'; // 'RECENT', 'SPEND', 'STAYS', 'NAME'

  @override
  void initState() {
    super.initState();
    _lastSyncPulse = _realtime.syncPulseCount;
    _realtime.addListener(_onRealtimeSync);
    _loadGuests();
  }

  @override
  void dispose() {
    _realtime.removeListener(_onRealtimeSync);
    super.dispose();
  }

  void _onRealtimeSync() {
    if (_realtime.syncPulseCount != _lastSyncPulse) {
      _lastSyncPulse = _realtime.syncPulseCount;
      _loadGuests(silent: true);
    }
  }

  Future<void> _loadGuests({bool silent = false}) async {
    if (!silent) setState(() => _loading = true);
    final data = await _api.getGuests();
    final reservations = await _api.getReservations();
    _reservations = reservations;

    // Reconcile: If all reservation records in the PMS are deleted, delete all demo customer records as well!
    if (reservations.isEmpty && data.isNotEmpty) {
      await _api.purgeAllGuests();
      if (!mounted) return;
      setState(() {
        _guests = [];
        _reservations = [];
        _loading = false;
      });
      return;
    }

    // If reservations exist, purge orphaned profiles and sync live status, nights, and folio GST math
    if (reservations.isNotEmpty && data.isNotEmpty) {
      final validGuests = <GuestProfile>[];
      final cfg = ConfigService();
      for (final g in data) {
        final guestBookings = _reservationsForGuest(g);
        if (guestBookings.isNotEmpty) {
          final derivedStatus = ApiService.deriveGuestStatusFromBookings(guestBookings);
          final realNights = guestBookings
              .where((r) => r.status != 'CANCELLED')
              .fold<int>(0, (sum, r) {
            final inDt = DateTime.tryParse(r.checkInDate.trim());
            final outDt = DateTime.tryParse(r.checkOutDate.trim());
            final diff = (inDt != null && outDt != null) ? outDt.difference(inDt).inDays : 1;
            return sum + (diff > 0 ? diff : 1);
          });
          final realSpend = guestBookings
              .where((r) => r.status != 'CANCELLED')
              .fold<double>(0.0, (sum, r) => sum + r.grandTotal);
          final realHistory = guestBookings.map((r) {
            final roomGross = r.totalAmount;
            final net = cfg.extractNetPortion(roomGross);
            final gst = cfg.extractTaxPortion(roomGross);
            return PastStay(
              reservationNumber: r.reservationNumber,
              checkInDate: r.checkInDate,
              checkOutDate: r.checkOutDate,
              roomNumber: r.roomNumber,
              roomTypeName: r.roomTypeName,
              channel: r.channelName,
              roomTariff: net,
              miscCharges: r.extraChargesTotal,
              gstAmount: gst,
              totalAmount: r.grandTotal,
              paymentStatus: r.paymentStatus,
              status: r.status,
              staffNotes: r.specialRequests,
            );
          }).toList();
          if (g.currentStatus != derivedStatus) {
            await _api.patchGuestStatus(g.id, derivedStatus);
          }
          validGuests.add(
            g.copyWith(
              currentStatus: derivedStatus,
              totalStays: guestBookings.length,
              totalNights: realNights > 0 ? realNights : 1,
              lifetimeSpend: realSpend,
              stayHistory: realHistory,
            ),
          );
        } else {
          // All bookings for this customer were deleted; purge customer profile
          await _api.deleteGuest(g.id);
        }
      }
      if (!mounted) return;
      setState(() {
        _guests = validGuests;
        _reservations = reservations;
        _loading = false;
      });
      return;
    }

    if (!mounted) return;
    setState(() {
      _guests = data;
      _reservations = reservations;
      _loading = false;
    });
  }

  Future<void> _confirmDeleteGuest(GuestProfile guest) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFFFEE2E2),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.delete_forever, color: Color(0xFFDC2626), size: 24),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Text(
                'Delete Customer Profile?',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Are you sure you want to permanently delete customer ${guest.name} and all their records?',
              style: const TextStyle(fontSize: 13, color: Color(0xFF475569)),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Customer: ${guest.name}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                  if (guest.phone.isNotEmpty) Text('Phone: ${guest.phone}', style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                  Text('Stays / Spend: ${guest.totalStays} Stays • ₹${guest.lifetimeSpend.toInt()}', style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                ],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel', style: TextStyle(color: Color(0xFF64748B))),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            child: const Text('Permanently Delete', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await _api.deleteGuest(guest.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Customer ${guest.name} permanently deleted.'),
          backgroundColor: const Color(0xFFDC2626),
        ),
      );
      _loadGuests(silent: true);
    }
  }

  List<GuestProfile> get _filteredGuests {
    return _guests.where((g) {
      // Category filter
      if (_filterCategory == 'PAST' && g.currentStatus != 'PAST_GUEST') return false;
      if (_filterCategory == 'IN_HOUSE' && g.currentStatus != 'IN_HOUSE') return false;
      if (_filterCategory == 'UPCOMING' && g.currentStatus != 'CONFIRMED') return false;
      if (_filterCategory == 'VIP' && (g.vipTier == 'Standard' || g.totalStays < 2)) return false;

      // Search query filter
      if (_searchQuery.trim().isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        final matchName = g.name.toLowerCase().contains(q);
        final matchPhone = g.phone.toLowerCase().contains(q);
        final matchEmail = g.email.toLowerCase().contains(q);
        final matchCity = g.city.toLowerCase().contains(q);
        final matchRoom = g.lastRoom.toLowerCase().contains(q);
        return matchName || matchPhone || matchEmail || matchCity || matchRoom;
      }
      return true;
    }).toList()
      ..sort((a, b) {
        if (_auth.canViewRevenue && _sortBy == 'SPEND') return b.lifetimeSpend.compareTo(a.lifetimeSpend);
        if (_sortBy == 'STAYS') return b.totalStays.compareTo(a.totalStays);
        if (_sortBy == 'NAME') return a.name.compareTo(b.name);
        return 0; // Default recent
      });
  }

  void _exportGuestDirectoryCsv() {
    final showRevenue = _auth.canViewRevenue;
    final buffer = StringBuffer();
    // Headers
    buffer.writeln(
      showRevenue
          ? 'Customer ID,Full Name,Phone,Email,City,Country,ID Proof Type,ID Document Number,VIP Tier,Total Stays,Total Nights,Lifetime Spend (INR),Current Status,Last Stay Dates,Last Room,Preferences'
          : 'Customer ID,Full Name,Phone,Email,City,Country,ID Proof Type,ID Document Number,VIP Tier,Total Stays,Total Nights,Current Status,Last Stay Dates,Last Room,Preferences',
    );
    for (final g in _filteredGuests) {
      buffer.writeln(
        showRevenue
            ? '"${g.id}","${g.name.replaceAll('"', '""')}","${g.phone}","${g.email}","${g.city}","${g.country}","${g.idProofType}","${g.idProofNumber}","${g.vipTier}","${g.totalStays}","${g.totalNights}","${g.lifetimeSpend}","${g.currentStatus}","${g.lastStayDates}","${g.lastRoom.replaceAll('"', '""')}","${g.preferences.replaceAll('"', '""')}"'
            : '"${g.id}","${g.name.replaceAll('"', '""')}","${g.phone}","${g.email}","${g.city}","${g.country}","${g.idProofType}","${g.idProofNumber}","${g.vipTier}","${g.totalStays}","${g.totalNights}","${g.currentStatus}","${g.lastStayDates}","${g.lastRoom.replaceAll('"', '""')}","${g.preferences.replaceAll('"', '""')}"',
      );
    }
    final dateStr = DateTime.now().toIso8601String().split('T').first;
    final fileName = 'Varkala_Park_Guest_Directory_$dateStr.csv';
    CsvExporter.exportCsv(content: buffer.toString(), fileName: fileName);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.check_circle, color: Colors.white, size: 16),
            const SizedBox(width: 8),
            Expanded(child: Text('Downloaded $fileName successfully!')),
          ],
        ),
        backgroundColor: const Color(0xFF166534),
        duration: const Duration(seconds: 4),
      ),
    );
  }

  Future<void> _showAddGuestDialog() async {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final cityCtrl = TextEditingController();
    final idProofCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    String vipTier = 'Standard';
    String idProofType = 'Aadhaar Card';

    try {
      await showDialog(
        context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              backgroundColor: Colors.white,
              insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              title: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF2563EB).withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.person_add, color: Color(0xFF2563EB), size: 20),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text('Add Guest Record', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFF131B2E))),
                  ),
                ],
              ),
              content: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 500),
                child: SizedBox(
                  width: double.maxFinite,
                  child: SingleChildScrollView(
                    child: LayoutBuilder(
                      builder: (ctx, box) {
                        final stackCols = box.maxWidth < 360;
                        Widget pair(Widget first, Widget second) {
                          if (stackCols) {
                            return Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [first, const SizedBox(height: 12), second],
                            );
                          }
                          return Row(
                            children: [
                              Expanded(child: first),
                              const SizedBox(width: 12),
                              Expanded(child: second),
                            ],
                          );
                        }

                        return Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TextField(
                              controller: nameCtrl,
                              decoration: const InputDecoration(labelText: 'Guest Full Name *', hintText: 'e.g. Shaji Mathew'),
                            ),
                            const SizedBox(height: 12),
                            pair(
                              TextField(
                                controller: phoneCtrl,
                                decoration: const InputDecoration(labelText: 'Mobile Phone *', hintText: '+91 98470 11223'),
                              ),
                              TextField(
                                controller: emailCtrl,
                                decoration: const InputDecoration(labelText: 'Email Address', hintText: 'guest@example.com'),
                              ),
                            ),
                            const SizedBox(height: 12),
                            pair(
                              TextField(
                                controller: cityCtrl,
                                decoration: const InputDecoration(labelText: 'City / Country', hintText: 'Kochi, Kerala'),
                              ),
                              DropdownButtonFormField<String>(
                                value: vipTier,
                                isExpanded: true,
                                decoration: const InputDecoration(labelText: 'VIP Tier'),
                                items: const [
                                  DropdownMenuItem(value: 'Standard', child: Text('Standard')),
                                  DropdownMenuItem(value: 'Silver Returnee', child: Text('Silver Returnee')),
                                  DropdownMenuItem(value: 'Gold VIP', child: Text('Gold VIP')),
                                ],
                                onChanged: (val) {
                                  if (val != null) setDialogState(() => vipTier = val);
                                },
                              ),
                            ),
                            const SizedBox(height: 12),
                            pair(
                              DropdownButtonFormField<String>(
                                value: idProofType,
                                isExpanded: true,
                                decoration: const InputDecoration(labelText: 'ID Proof Type'),
                                items: const [
                                  DropdownMenuItem(value: 'Aadhaar Card', child: Text('Aadhaar Card')),
                                  DropdownMenuItem(value: 'Passport', child: Text('Passport')),
                                  DropdownMenuItem(value: 'Driver License', child: Text('Driver License')),
                                  DropdownMenuItem(value: 'Voter ID', child: Text('Voter ID')),
                                ],
                                onChanged: (val) {
                                  if (val != null) setDialogState(() => idProofType = val);
                                },
                              ),
                              TextField(
                                controller: idProofCtrl,
                                decoration: const InputDecoration(labelText: 'ID Document Number', hintText: 'e.g. 5482 9102 8821 or 75N8291021'),
                              ),
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              controller: notesCtrl,
                              maxLines: 2,
                              decoration: const InputDecoration(labelText: 'Preferences / Staff Notes', hintText: 'Room preference, dietary notes, etc.'),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel', style: TextStyle(color: Color(0xFF727875))),
                ),
                ElevatedButton(
                  onPressed: () async {
                    if (nameCtrl.text.trim().isEmpty || phoneCtrl.text.trim().isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Please fill Name and Phone number')),
                      );
                      return;
                    }
                    final newG = GuestProfile(
                      id: 'GUEST-${DateTime.now().millisecondsSinceEpoch % 1000}',
                      name: nameCtrl.text.trim(),
                      phone: phoneCtrl.text.trim(),
                      email: emailCtrl.text.trim().isEmpty ? 'guest@example.com' : emailCtrl.text.trim(),
                      city: cityCtrl.text.trim().isEmpty ? 'Varkala, India' : cityCtrl.text.trim(),
                      country: 'India',
                      idProofType: idProofType,
                      idProofNumber: idProofCtrl.text.trim().isEmpty ? 'Verified' : idProofCtrl.text.trim(),
                      vipTier: vipTier,
                      totalStays: 0,
                      totalNights: 0,
                      lifetimeSpend: 0,
                      currentStatus: 'CONFIRMED',
                      lastStayDates: 'Upcoming / New Guest',
                      lastRoom: 'Unassigned',
                      preferredChannel: 'Direct Walk-In',
                      preferences: notesCtrl.text.trim().isEmpty ? 'New customer record.' : notesCtrl.text.trim(),
                      stayHistory: [],
                    );
                    final navigator = Navigator.of(ctx);
                    final messenger = ScaffoldMessenger.of(context);
                    await _api.addGuest(newG);
                    navigator.pop();
                    _loadGuests();
                    messenger.showSnackBar(
                      SnackBar(
                        content: Text('Guest record for ${newG.name} created successfully!'),
                        backgroundColor: const Color(0xFF2563EB),
                      ),
                    );
                  },
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2563EB), foregroundColor: Colors.white),
                  child: const Text('Save Guest'),
                ),
              ],
            );
          },
        );
      },
    );
    } finally {
      nameCtrl.dispose();
      phoneCtrl.dispose();
      emailCtrl.dispose();
      cityCtrl.dispose();
      idProofCtrl.dispose();
      notesCtrl.dispose();
    }
  }

  String _resolveFileUrl(String url) {
    if (url.startsWith('data:') || url.startsWith('http://') || url.startsWith('https://')) return url;
    if (kIsWeb) return '${Uri.base.origin}$url';
    return 'https://hotel-varkala-park-pms.web.app$url';
  }

  void _showImagePreviewDialog(GuestKycDocument doc) {
    final fullUrl = _resolveFileUrl(doc.url);
    Widget previewWidget;
    if (fullUrl.startsWith('data:')) {
      try {
        final bytes = base64Decode(fullUrl.split(',').last);
        previewWidget = Image.memory(bytes, fit: BoxFit.contain);
      } catch (_) {
        previewWidget = const Padding(
          padding: EdgeInsets.all(24),
          child: Text('Unable to decode document image data.', style: TextStyle(fontSize: 12)),
        );
      }
    } else {
      previewWidget = Image.network(
        fullUrl,
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => Padding(
          padding: const EdgeInsets.all(24),
          child: Text('Preview unavailable. File URL: $fullUrl', style: const TextStyle(fontSize: 12)),
        ),
      );
    }

    showDialog(
      context: context,
      builder: (previewCtx) => Dialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: Container(
          width: 640,
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      '${doc.docType} • ${doc.fileName}',
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(previewCtx),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 460),
                child: Center(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: previewWidget,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _handleChangeGuestPhoto(GuestProfile guest) async {
    showGuestPhotoChoiceDialog(
      context,
      onCamera: () async {
        final capture = await CameraHelper.captureWithCamera(context);
        if (capture == null) return;
        final photoUrl = await _api.uploadGuestPhoto(
          bytes: capture.bytes,
          fileName: capture.fileName,
          guestId: guest.id,
          guestName: guest.name,
        );
        if (!mounted) return;
        setState(() {
          final idx = _guests.indexWhere((g) => g.id == guest.id);
          if (idx != -1) {
            _guests[idx] = _guests[idx].copyWith(photoUrl: photoUrl);
          }
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Profile photo captured & updated for ${guest.name}!'),
            backgroundColor: AppTheme.cleanGreen,
            duration: const Duration(seconds: 2),
          ),
        );
      },
      onUpload: () async {
        final file = await FilePicker.pickFile(
          type: FileType.custom,
          allowedExtensions: ['jpg', 'jpeg', 'png', 'webp'],
        );
        if (file == null) return;
        final bytes = await file.readAsBytes();
        final photoUrl = await _api.uploadGuestPhoto(
          bytes: bytes,
          fileName: file.name,
          guestId: guest.id,
          guestName: guest.name,
        );
        if (!mounted) return;
        setState(() {
          final idx = _guests.indexWhere((g) => g.id == guest.id);
          if (idx != -1) {
            _guests[idx] = _guests[idx].copyWith(photoUrl: photoUrl);
          }
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Profile photo updated for ${guest.name}!'),
            backgroundColor: AppTheme.cleanGreen,
            duration: const Duration(seconds: 2),
          ),
        );
      },
    );
  }

  Future<void> _handleRemoveGuestPhoto(GuestProfile guest) async {
    await _api.updateGuestPhoto(guest.id, '');
    if (!mounted) return;
    setState(() {
      final idx = _guests.indexWhere((g) => g.id == guest.id);
      if (idx != -1) {
        _guests[idx] = _guests[idx].copyWith(photoUrl: '');
      }
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Profile photo removed for ${guest.name}.'),
        backgroundColor: const Color(0xFF64748B),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  List<Reservation> _reservationsForGuest(GuestProfile guest) {
    final normGuest = guest.name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    final normPhone = guest.phone.trim();
    return _reservations.where((r) {
      final rName = r.guestName.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
      final rPhone = (r.guestPhone ?? '').trim();
      return (normGuest.isNotEmpty && rName == normGuest) ||
          (normPhone.isNotEmpty && rPhone.isNotEmpty && rPhone == normPhone);
    }).toList();
  }

  List<GuestKycDocument> _collectFallbackDocsForGuest(
    GuestProfile guest,
    List<Reservation> guestReservations,
  ) {
    final docs = <GuestKycDocument>[...guest.kycDocuments];
    for (final r in guestReservations) {
      final docType = r.idScanType ?? 'ID_SCAN';
      if (r.idScanUrl != null && r.idScanUrl!.trim().isNotEmpty) {
        final url = r.idScanUrl!.trim();
        docs.add(GuestKycDocument(
          id: 'res_front_${r.id}',
          reservationId: r.id,
          guestName: r.guestName,
          guestEmail: r.guestEmail,
          docType: '$docType (Front)',
          fileName: url.startsWith('data:') ? 'Front_ID.jpg' : url.split('/').last,
          provider: url.contains('storage.googleapis.com') ? 'GOOGLE_CLOUD_STORAGE' : 'FIREBASE_CLOUD',
          url: url,
          createdAt: r.checkInDate,
        ));
      }
      if (r.idScanBackUrl != null && r.idScanBackUrl!.trim().isNotEmpty) {
        final url = r.idScanBackUrl!.trim();
        docs.add(GuestKycDocument(
          id: 'res_back_${r.id}',
          reservationId: r.id,
          guestName: r.guestName,
          guestEmail: r.guestEmail,
          docType: '$docType (Back)',
          fileName: url.startsWith('data:') ? 'Back_ID.jpg' : url.split('/').last,
          provider: url.contains('storage.googleapis.com') ? 'GOOGLE_CLOUD_STORAGE' : 'FIREBASE_CLOUD',
          url: url,
          createdAt: r.checkInDate,
        ));
      }
      for (final add in r.additionalGuests) {
        if (add.frontUrl != null && add.frontUrl!.trim().isNotEmpty) {
          final url = add.frontUrl!.trim();
          docs.add(GuestKycDocument(
            id: 'add_front_${r.id}_${add.id}',
            reservationId: r.id,
            guestName: add.guestName,
            docType: '${add.idType} (${add.guestName} - Front)',
            fileName: url.startsWith('data:') ? '${add.guestName}_Front.jpg' : url.split('/').last,
            provider: url.contains('storage.googleapis.com') ? 'GOOGLE_CLOUD_STORAGE' : 'FIREBASE_CLOUD',
            url: url,
            createdAt: r.checkInDate,
          ));
        }
        if (add.backUrl != null && add.backUrl!.trim().isNotEmpty) {
          final url = add.backUrl!.trim();
          docs.add(GuestKycDocument(
            id: 'add_back_${r.id}_${add.id}',
            reservationId: r.id,
            guestName: add.guestName,
            docType: '${add.idType} (${add.guestName} - Back)',
            fileName: url.startsWith('data:') ? '${add.guestName}_Back.jpg' : url.split('/').last,
            provider: url.contains('storage.googleapis.com') ? 'GOOGLE_CLOUD_STORAGE' : 'FIREBASE_CLOUD',
            url: url,
            createdAt: r.checkInDate,
          ));
        }
      }
    }
    return docs;
  }

  List<GuestKycDocument> _mergeAndDedupeDocs(
    List<GuestKycDocument> primary,
    List<GuestKycDocument> fallback,
  ) {
    final seenKeys = <String>{};
    final merged = <GuestKycDocument>[];
    for (final doc in [...primary, ...fallback]) {
      final urlKey = doc.url.trim();
      final key = urlKey.isNotEmpty ? urlKey : doc.id;
      if (key.isEmpty || seenKeys.add(key)) {
        merged.add(doc);
      }
    }
    return merged;
  }

  void _showGuestDetailModal(GuestProfile guest) {
    String? currentPhotoUrl = guest.photoUrl;
    final guestReservations = _reservationsForGuest(guest);
    final guestResIds = guestReservations
        .expand((r) => [r.id, r.reservationNumber])
        .where((id) => id.trim().isNotEmpty)
        .toSet()
        .toList();
    final fallbackDocs = _collectFallbackDocsForGuest(guest, guestReservations);
    List<GuestKycDocument> docs = _mergeAndDedupeDocs(const [], fallbackDocs);
    bool startedFetch = false;
    bool uploadingDoc = false;
    String selectedDocType = 'AADHAAR';

    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            if (!startedFetch) {
              startedFetch = true;
              _api.getIdScans(
                reservationIds: guestResIds,
                guestEmail: guest.email,
                guestName: guest.name,
              ).then((fetched) {
                if (ctx.mounted) {
                  setModalState(() => docs = _mergeAndDedupeDocs(fetched, fallbackDocs));
                }
              });
            }

            Future<void> captureFromCamera() async {
              final capture = await CameraHelper.captureWithCamera(ctx);
              if (capture == null) return;
              final pUrl = await _api.uploadGuestPhoto(
                bytes: capture.bytes,
                fileName: capture.fileName,
                guestId: guest.id,
                guestName: guest.name,
              );
              setModalState(() {
                currentPhotoUrl = pUrl;
              });
              _loadGuests(silent: true);
            }

            Future<void> uploadFromDevice() async {
              final f = await FilePicker.pickFile(
                type: FileType.custom,
                allowedExtensions: ['jpg', 'jpeg', 'png', 'webp'],
              );
              if (f == null) return;
              final bytes = await f.readAsBytes();
              final pUrl = await _api.uploadGuestPhoto(
                bytes: bytes,
                fileName: f.name,
                guestId: guest.id,
                guestName: guest.name,
              );
              setModalState(() {
                currentPhotoUrl = pUrl;
              });
              _loadGuests(silent: true);
            }

            void choosePhoto() {
              showGuestPhotoChoiceDialog(
                ctx,
                onCamera: captureFromCamera,
                onUpload: uploadFromDevice,
              );
            }

            Future<void> pickAndUpload() async {
              final f = await FilePicker.pickFile(
                type: FileType.custom,
                allowedExtensions: ['jpg', 'jpeg', 'png', 'pdf'],
              );
              if (f == null) return;
              if (ctx.mounted) setModalState(() => uploadingDoc = true);
              final bytes = await f.readAsBytes();
              final resp = await _api.uploadIdScan(
                bytes: bytes,
                fileName: f.name,
                guestName: guest.name,
                guestEmail: guest.email,
                docType: selectedDocType,
              );
              if (resp['success'] == true) {
                final fresh = await _api.getIdScans(
                  reservationIds: guestResIds,
                  guestEmail: guest.email,
                  guestName: guest.name,
                );
                if (ctx.mounted) {
                  setModalState(() {
                    docs = _mergeAndDedupeDocs(fresh, fallbackDocs);
                    uploadingDoc = false;
                  });
                }
                _loadGuests(silent: true);
              } else if (ctx.mounted) {
                setModalState(() => uploadingDoc = false);
              }
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(resp['success'] == true
                        ? 'KYC ID scan uploaded for ${guest.name}!'
                        : 'Upload failed: ${resp['error'] ?? 'Error'}'),
                    backgroundColor: resp['success'] == true ? AppTheme.cleanGreen : Colors.redAccent,
                  ),
                );
              }
            }

            final isNarrowScreen = MediaQuery.of(ctx).size.width < 600;
            return Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: EdgeInsets.symmetric(horizontal: isNarrowScreen ? 10 : 20, vertical: 20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 780, maxHeight: 820),
            child: Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 24, offset: Offset(0, 8))],
            ),
            child: Column(
              children: [
                // Modal Header
                Container(
                  padding: EdgeInsets.symmetric(horizontal: isNarrowScreen ? 16 : 24, vertical: isNarrowScreen ? 14 : 18),
                  decoration: const BoxDecoration(
                    color: Color(0xFFFAF8FF),
                    border: Border(bottom: BorderSide(color: Color(0x33C2C8C4))),
                    borderRadius: BorderRadius.only(topLeft: Radius.circular(20), topRight: Radius.circular(20)),
                  ),
                  child: LayoutBuilder(
                    builder: (headerCtx, headerBox) {
                      final stackHeader = headerBox.maxWidth < 560;
                      final identityBlock = Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          GuestAvatar(
                            photoUrl: currentPhotoUrl,
                            guestName: guest.name,
                            size: stackHeader ? 42 : 48,
                            shape: BoxShape.rectangle,
                            borderRadius: BorderRadius.circular(12),
                            canEnlarge: true,
                            canEdit: true,
                            onEdit: choosePhoto,
                            onRemove: () async {
                              await _api.updateGuestPhoto(guest.id, '');
                              setModalState(() {
                                currentPhotoUrl = null;
                              });
                              _loadGuests(silent: true);
                            },
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      guest.name,
                                      style: TextStyle(fontSize: stackHeader ? 15 : 17, fontWeight: FontWeight.bold, color: const Color(0xFF131B2E)),
                                    ),
                                    _buildVipBadge(guest.vipTier),
                                    _buildStatusBadge(guest.currentStatus),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${guest.city}, ${guest.country} • Customer ID: ${guest.id}',
                                  style: const TextStyle(fontSize: 11, color: Color(0xFF727875)),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                        ],
                      );
                      final actionsBlock = Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          OutlinedButton.icon(
                            onPressed: () {
                              Navigator.pop(ctx);
                              _confirmDeleteGuest(guest);
                            },
                            icon: const Icon(Icons.delete_outline, size: 14, color: Color(0xFFDC2626)),
                            label: Text(
                              stackHeader ? 'Delete' : 'Delete Profile',
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFFDC2626)),
                            ),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xFFDC2626),
                              side: const BorderSide(color: Color(0x4DDC2626)),
                              backgroundColor: const Color(0xFFFEF2F2),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            ),
                          ),
                          const SizedBox(width: 6),
                          IconButton(
                            tooltip: 'Close',
                            icon: const Icon(Icons.close, size: 20, color: Color(0xFF727875)),
                            onPressed: () => Navigator.pop(ctx),
                            constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                            padding: EdgeInsets.zero,
                          ),
                        ],
                      );

                      if (stackHeader) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [actionsBlock],
                            ),
                            const SizedBox(height: 8),
                            identityBlock,
                          ],
                        );
                      }
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(child: identityBlock),
                          const SizedBox(width: 12),
                          actionsBlock,
                        ],
                      );
                    },
                  ),
                ),

                // Modal Content
                Expanded(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.all(isNarrowScreen ? 14 : 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Contact & Profile Information Card
                        Container(
                          padding: EdgeInsets.all(isNarrowScreen ? 14 : 18),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF2F3FF),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: const Color(0x4DC3C6D7)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('GUEST CONTACT & IDENTITY VERIFICATION', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF727875), letterSpacing: 0.6)),
                              const SizedBox(height: 12),
                              LayoutBuilder(
                                builder: (cCtx, cBox) {
                                  final phoneItem = _buildContactItem(
                                    Icons.phone,
                                    'Mobile Phone',
                                    guest.phone,
                                    isBold: true,
                                  );
                                  final emailItem = _buildContactItem(
                                    Icons.email,
                                    'Email Address',
                                    guest.email,
                                  );
                                  final idItem = _buildContactItem(
                                    Icons.badge,
                                    'ID Proof (${guest.idProofType})',
                                    guest.idProofNumber,
                                  );
                                  if (cBox.maxWidth < 500) {
                                    return Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        phoneItem,
                                        const SizedBox(height: 10),
                                        emailItem,
                                        const SizedBox(height: 10),
                                        idItem,
                                      ],
                                    );
                                  }
                                  return Row(
                                    children: [
                                      Expanded(child: phoneItem),
                                      Expanded(child: emailItem),
                                      Expanded(child: idItem),
                                    ],
                                  );
                                },
                              ),
                              const SizedBox(height: 14),
                              // Fast Action Button: Call
                              Wrap(
                                spacing: 10,
                                runSpacing: 8,
                                children: [
                                  OutlinedButton.icon(
                                    onPressed: () {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(content: Text('Initiating direct call to ${guest.phone}...'), duration: const Duration(seconds: 2)),
                                      );
                                    },
                                    icon: const Icon(Icons.call, size: 14, color: Color(0xFF0284C7)),
                                    label: const Text('Call Guest', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF0284C7))),
                                    style: OutlinedButton.styleFrom(
                                      side: const BorderSide(color: Color(0xFF0284C7)),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                    ),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: () {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(content: Text('Copied email: ${guest.email}'), duration: const Duration(seconds: 2)),
                                      );
                                    },
                                    icon: const Icon(Icons.copy, size: 14, color: Color(0xFF727875)),
                                    label: const Text('Copy Email', style: TextStyle(fontSize: 11, color: Color(0xFF1B1C19))),
                                    style: OutlinedButton.styleFrom(
                                      side: const BorderSide(color: Color(0x4DC3C6D7)),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 20),

                        // Lifetime Metrics Ribbon
                        LayoutBuilder(
                          builder: (mCtx, mBox) {
                            final showRevenue = _auth.canViewRevenue;
                            final m1 = _buildStatMetric('TOTAL STAYS', '${guest.totalStays}', Icons.hotel);
                            final m2 = _buildStatMetric('TOTAL NIGHTS', '${guest.totalNights} ${guest.totalNights == 1 ? 'Night' : 'Nights'}', Icons.nights_stay);
                            final m3 = showRevenue
                                ? _buildStatMetric('LIFETIME SPEND', '₹${guest.lifetimeSpend.toInt()}', Icons.currency_rupee, color: const Color(0xFF004AC6))
                                : null;
                            final m4 = _buildStatMetric('PREFERRED CHANNEL', guest.preferredChannel, Icons.hub);
                            if (mBox.maxWidth < 520) {
                              return Column(
                                children: [
                                  Row(children: [m1, const SizedBox(width: 10), m2]),
                                  const SizedBox(height: 10),
                                  if (m3 != null)
                                    Row(children: [m3, const SizedBox(width: 10), m4])
                                  else
                                    Row(children: [m4]),
                                ],
                              );
                            }
                            return Row(
                              children: [
                                m1,
                                const SizedBox(width: 10),
                                m2,
                                if (m3 != null) ...[
                                  const SizedBox(width: 10),
                                  m3,
                                ],
                                const SizedBox(width: 10),
                                m4,
                              ],
                            );
                          },
                        ),

                        const SizedBox(height: 20),

                        // Staff Notes / Preferences
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: Colors.amber.shade50.withValues(alpha: 0.5),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.amber.shade200),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(Icons.notes, color: Colors.amber.shade800, size: 18),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('STAFF PREFERENCES & SPECIAL REQUESTS', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.amber.shade900)),
                                    const SizedBox(height: 4),
                                    Text(
                                      guest.preferences.isNotEmpty ? guest.preferences : 'No specific preferences recorded.',
                                      style: const TextStyle(fontSize: 12, color: Color(0xFF1B1C19), height: 1.4),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 20),

                        // Client Portrait Profile Photo Card
                        Container(
                          padding: EdgeInsets.all(isNarrowScreen ? 12 : 16),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0x4DC3C6D7)),
                          ),
                          child: LayoutBuilder(
                            builder: (photoCtx, photoBox) {
                              final stackPhoto = photoBox.maxWidth < 580;
                              final portraitInfo = Row(
                                children: [
                                  GuestAvatar(
                                    photoUrl: currentPhotoUrl,
                                    guestName: guest.name,
                                    size: 52,
                                    shape: BoxShape.rectangle,
                                    borderRadius: BorderRadius.circular(10),
                                    canEnlarge: true,
                                    canEdit: true,
                                    onEdit: () async {
                                      final f = await FilePicker.pickFile(
                                        type: FileType.custom,
                                        allowedExtensions: ['jpg', 'jpeg', 'png', 'webp'],
                                      );
                                      if (f == null) return;
                                      final bytes = await f.readAsBytes();
                                      final pUrl = await _api.uploadGuestPhoto(
                                        bytes: bytes,
                                        fileName: f.name,
                                        guestId: guest.id,
                                        guestName: guest.name,
                                      );
                                      setModalState(() {
                                        currentPhotoUrl = pUrl;
                                      });
                                      _loadGuests(silent: true);
                                    },
                                    onRemove: () async {
                                      await _api.updateGuestPhoto(guest.id, '');
                                      setModalState(() {
                                        currentPhotoUrl = null;
                                      });
                                      _loadGuests(silent: true);
                                    },
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Wrap(
                                          spacing: 8,
                                          runSpacing: 4,
                                          crossAxisAlignment: WrapCrossAlignment.center,
                                          children: [
                                            const Text(
                                              'Client Portrait Photo',
                                              style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF131B2E)),
                                            ),
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                              decoration: BoxDecoration(
                                                color: currentPhotoUrl != null && currentPhotoUrl!.isNotEmpty
                                                    ? const Color(0xFFDCFCE7)
                                                    : const Color(0xFFF1F5F9),
                                                borderRadius: BorderRadius.circular(4),
                                              ),
                                              child: Text(
                                                currentPhotoUrl != null && currentPhotoUrl!.isNotEmpty ? 'PHOTO ATTACHED' : 'OPTIONAL',
                                                style: TextStyle(
                                                  fontSize: 9.5,
                                                  fontWeight: FontWeight.bold,
                                                  color: currentPhotoUrl != null && currentPhotoUrl!.isNotEmpty
                                                      ? const Color(0xFF15803D)
                                                      : const Color(0xFF64748B),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 2),
                                        const Text(
                                          'Official profile picture • Click to enlarge and inspect clearly',
                                          style: TextStyle(fontSize: 11, color: Color(0xFF727875)),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              );
                              final portraitActions = Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  if (currentPhotoUrl != null && currentPhotoUrl!.isNotEmpty)
                                    OutlinedButton.icon(
                                      onPressed: () => showGuestPhotoLightbox(
                                        ctx,
                                        photoUrl: currentPhotoUrl!,
                                        guestName: guest.name,
                                        onEdit: () async {
                                          final f = await FilePicker.pickFile(
                                            type: FileType.custom,
                                            allowedExtensions: ['jpg', 'jpeg', 'png', 'webp'],
                                          );
                                          if (f == null) return;
                                          final bytes = await f.readAsBytes();
                                          final pUrl = await _api.uploadGuestPhoto(
                                            bytes: bytes,
                                            fileName: f.name,
                                            guestId: guest.id,
                                            guestName: guest.name,
                                          );
                                          setModalState(() {
                                            currentPhotoUrl = pUrl;
                                          });
                                          _loadGuests(silent: true);
                                        },
                                        onRemove: () async {
                                          await _api.updateGuestPhoto(guest.id, '');
                                          setModalState(() {
                                            currentPhotoUrl = null;
                                          });
                                          _loadGuests(silent: true);
                                        },
                                      ),
                                      icon: const Icon(Icons.zoom_in, size: 14, color: Color(0xFF2563EB)),
                                      label: const Text('Enlarge Photo', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Color(0xFF2563EB))),
                                      style: OutlinedButton.styleFrom(
                                        side: const BorderSide(color: Color(0xFF2563EB)),
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                      ),
                                    ),
                                  ElevatedButton.icon(
                                    onPressed: captureFromCamera,
                                    icon: const Icon(Icons.photo_camera, size: 14, color: Colors.white),
                                    label: Text(
                                      currentPhotoUrl != null && currentPhotoUrl!.isNotEmpty ? 'Retake (Camera)' : 'Take with Camera',
                                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold),
                                    ),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFF2563EB),
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                    ),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: uploadFromDevice,
                                    icon: const Icon(Icons.file_upload_outlined, size: 14, color: Color(0xFF1E3A8A)),
                                    label: Text(
                                      currentPhotoUrl != null && currentPhotoUrl!.isNotEmpty ? 'Upload File' : 'Upload from Device',
                                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Color(0xFF1E3A8A)),
                                    ),
                                    style: OutlinedButton.styleFrom(
                                      side: const BorderSide(color: Color(0xFF93C5FD)),
                                      backgroundColor: const Color(0xFFEFF6FF),
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                    ),
                                  ),
                                  if (currentPhotoUrl != null && currentPhotoUrl!.isNotEmpty)
                                    IconButton(
                                      icon: const Icon(Icons.delete_outline, size: 18, color: Color(0xFFDC2626)),
                                      onPressed: () async {
                                        await _api.updateGuestPhoto(guest.id, '');
                                        setModalState(() {
                                          currentPhotoUrl = null;
                                        });
                                        _loadGuests(silent: true);
                                      },
                                      tooltip: 'Remove Photo',
                                    ),
                                ],
                              );

                              if (stackPhoto) {
                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    portraitInfo,
                                    const SizedBox(height: 12),
                                    portraitActions,
                                  ],
                                );
                              }
                              return Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  Expanded(child: portraitInfo),
                                  const SizedBox(width: 12),
                                  portraitActions,
                                ],
                              );
                            },
                          ),
                        ),

                        const SizedBox(height: 20),

                        // Uploaded KYC & ID Documents
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0x4DC3C6D7)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 10,
                                runSpacing: 8,
                                children: [
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.verified_user, size: 17, color: AppTheme.cleanGreen),
                                      const SizedBox(width: 6),
                                      Flexible(
                                        child: Text(
                                          'UPLOADED KYC & ID DOCUMENTS (${docs.length})',
                                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF131B2E), letterSpacing: 0.5),
                                        ),
                                      ),
                                    ],
                                  ),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    children: [
                                      SizedBox(
                                        width: 140,
                                        child: DropdownButtonFormField<String>(
                                          initialValue: selectedDocType,
                                          isDense: true,
                                          decoration: const InputDecoration(contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 6)),
                                          items: const [
                                            DropdownMenuItem(value: 'AADHAAR', child: Text('Aadhaar', style: TextStyle(fontSize: 11.5))),
                                            DropdownMenuItem(value: 'PASSPORT', child: Text('Passport', style: TextStyle(fontSize: 11.5))),
                                            DropdownMenuItem(value: 'DRIVING_LICENSE', child: Text('License', style: TextStyle(fontSize: 11.5))),
                                            DropdownMenuItem(value: 'VOTER_ID', child: Text('Voter ID', style: TextStyle(fontSize: 11.5))),
                                          ],
                                          onChanged: (v) {
                                            if (v != null) setModalState(() => selectedDocType = v);
                                          },
                                        ),
                                      ),
                                      ElevatedButton.icon(
                                        onPressed: uploadingDoc ? null : pickAndUpload,
                                        icon: const Icon(Icons.upload_file, size: 14, color: Colors.white),
                                        label: Text(uploadingDoc ? 'Uploading...' : 'Upload ID', style: const TextStyle(fontSize: 11.5)),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: AppTheme.primaryContainer,
                                          foregroundColor: Colors.white,
                                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              if (docs.isEmpty)
                                const Text(
                                  'No KYC documents uploaded yet for this customer.',
                                  style: TextStyle(fontSize: 11.5, color: Color(0xFF727875)),
                                )
                              else
                                LayoutBuilder(
                                  builder: (dCtx, dBox) {
                                    final docCardWidth = dBox.maxWidth < 360 ? dBox.maxWidth : 330.0;
                                    return Wrap(
                                      spacing: 10,
                                      runSpacing: 10,
                                      children: docs.map((doc) {
                                        final fullUrl = _resolveFileUrl(doc.url);
                                        final isPdf = doc.fileName.toLowerCase().endsWith('.pdf') || doc.url.toLowerCase().endsWith('.pdf');
                                        return Container(
                                          width: docCardWidth,
                                          padding: const EdgeInsets.all(10),
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(color: const Color(0x4DC3C6D7)),
                                      ),
                                      child: Row(
                                        children: [
                                          InkWell(
                                            onTap: () => UrlLauncherHelper.openUrl(fullUrl),
                                            child: Container(
                                              width: 46,
                                              height: 46,
                                              decoration: BoxDecoration(
                                                color: isPdf ? Colors.red.shade50 : const Color(0xFFF2F3FF),
                                                borderRadius: BorderRadius.circular(8),
                                              ),
                                              child: isPdf
                                                  ? Icon(Icons.picture_as_pdf, color: Colors.red.shade700, size: 22)
                                                  : ClipRRect(
                                                      borderRadius: BorderRadius.circular(8),
                                                      child: Image.network(
                                                        fullUrl,
                                                        fit: BoxFit.cover,
                                                        errorBuilder: (_, __, ___) => const Icon(Icons.image, size: 22, color: AppTheme.primary),
                                                      ),
                                                    ),
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  '${doc.docType} • ${doc.fileName}',
                                                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                                                  overflow: TextOverflow.ellipsis,
                                                ),
                                                Text(
                                                  doc.provider == 'GOOGLE_CLOUD_STORAGE'
                                                      ? 'Cloud Storage (Verified Scan)'
                                                      : (doc.provider == 'FIREBASE_CLOUD_DATA_URI'
                                                          ? 'Cloud Archive'
                                                          : 'Verified KYC Upload'),
                                                  style: const TextStyle(fontSize: 10, color: Color(0xFF727875)),
                                                ),
                                                const SizedBox(height: 4),
                                                Wrap(
                                                  spacing: 12,
                                                  runSpacing: 4,
                                                  crossAxisAlignment: WrapCrossAlignment.center,
                                                  children: [
                                                    InkWell(
                                                      onTap: () => UrlLauncherHelper.openUrl(fullUrl),
                                                      child: Row(
                                                        mainAxisSize: MainAxisSize.min,
                                                        children: [
                                                          const Icon(Icons.open_in_new, size: 12, color: AppTheme.primary),
                                                          const SizedBox(width: 3),
                                                          Text(
                                                            isPdf ? 'Open PDF File' : 'Open Document',
                                                            style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: AppTheme.primary),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                    if (!isPdf)
                                                      InkWell(
                                                        onTap: () => _showImagePreviewDialog(doc),
                                                        child: const Text(
                                                          'Preview',
                                                          style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: AppTheme.textPrimary),
                                                        ),
                                                      ),
                                                    InkWell(
                                                      onTap: () {
                                                        Clipboard.setData(ClipboardData(text: fullUrl));
                                                        ScaffoldMessenger.of(ctx).showSnackBar(
                                                          SnackBar(content: Text('Copied file link: $fullUrl')),
                                                        );
                                                      },
                                                      child: const Text(
                                                        'Copy URL',
                                                        style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: AppTheme.cleanGreen),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    );
                                  }).toList(),
                                    );
                                  },
                                ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 24),

                        // Chronological Past Stay History & Folios
                        SizedBox(
                          width: double.infinity,
                          child: Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              Text(
                                'CHRONOLOGICAL STAY HISTORY & FOLIOS (${guest.stayHistory.length} Past Visits)',
                                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF727875), letterSpacing: 0.6),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFDCFCE7),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: const Text('GST Tax Invoices Settled', style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: Color(0xFF166534))),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),

                        if (guest.stayHistory.isEmpty)
                          Container(
                            padding: const EdgeInsets.all(24),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              border: Border.all(color: const Color(0x4DC2C8C4)),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Text('No past completed stays recorded yet for this guest.', style: TextStyle(fontSize: 12, color: Color(0xFF727875))),
                          )
                        else
                          Column(
                            children: guest.stayHistory.map((stay) {
                              return Container(
                                margin: const EdgeInsets.only(bottom: 12),
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: const Color(0x4DC3C6D7)),
                                  boxShadow: const [BoxShadow(color: Color(0x0A000000), blurRadius: 6, offset: Offset(0, 2))],
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    // Row 1: Res number, Room, Status
                                    SizedBox(
                                      width: double.infinity,
                                      child: Wrap(
                                        alignment: WrapAlignment.spaceBetween,
                                        crossAxisAlignment: WrapCrossAlignment.center,
                                        spacing: 8,
                                        runSpacing: 6,
                                        children: [
                                          Wrap(
                                            spacing: 8,
                                            runSpacing: 4,
                                            crossAxisAlignment: WrapCrossAlignment.center,
                                            children: [
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFF2563EB),
                                                  borderRadius: BorderRadius.circular(4),
                                                ),
                                                child: Text(
                                                  stay.reservationNumber,
                                                  style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.white),
                                                ),
                                              ),
                                              Text(
                                                'Room ${stay.roomNumber} • ${stay.roomTypeName}',
                                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF131B2E)),
                                              ),
                                            ],
                                          ),
                                          _buildStayStatusBadge(stay.status),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: 8),

                                    // Row 2: Stay Dates & Channel
                                    Wrap(
                                      spacing: 14,
                                      runSpacing: 6,
                                      crossAxisAlignment: WrapCrossAlignment.center,
                                      children: [
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Icon(Icons.date_range, size: 14, color: Color(0xFF727875)),
                                            const SizedBox(width: 6),
                                            Text(
                                              'Stay: ${stay.checkInDate} to ${stay.checkOutDate}',
                                              style: const TextStyle(fontSize: 11, color: Color(0xFF1B1C19)),
                                            ),
                                          ],
                                        ),
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Icon(Icons.hub, size: 14, color: Color(0xFF727875)),
                                            const SizedBox(width: 6),
                                            Text(
                                              'Channel: ${stay.channel}',
                                              style: const TextStyle(fontSize: 11, color: Color(0xFF727875)),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 10),

                                    // Row 3: Folio Financial Breakdown
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFF2F3FF),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Wrap(
                                        spacing: 12,
                                        runSpacing: 6,
                                        alignment: WrapAlignment.spaceBetween,
                                        children: [
                                          Text('Base Tariff: ₹${stay.roomTariff.toInt()}', style: const TextStyle(fontSize: 10, color: Color(0xFF727875))),
                                          if (stay.miscCharges > 0)
                                            Text('Miscellaneous: +₹${stay.miscCharges.toInt()}', style: const TextStyle(fontSize: 10, color: Color(0xFFB45309), fontWeight: FontWeight.w600)),
                                          Text('GST (5%): ₹${stay.gstAmount.toInt()}', style: const TextStyle(fontSize: 10, color: Color(0xFF727875))),
                                          Text(
                                            'Total Folio: ₹${stay.totalAmount.toInt()}',
                                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF2563EB)),
                                          ),
                                        ],
                                      ),
                                    ),

                                    if (stay.staffNotes != null && stay.staffNotes!.isNotEmpty) ...[
                                      const SizedBox(height: 6),
                                      Text(
                                        'Folio Memo: ${stay.staffNotes}',
                                        style: const TextStyle(fontSize: 10, fontStyle: FontStyle.italic, color: Color(0xFF727875)),
                                      ),
                                    ],
                                    Builder(
                                      builder: (_) {
                                        final matchIdx = guestReservations.indexWhere(
                                          (r) => r.reservationNumber == stay.reservationNumber,
                                        );
                                        if (matchIdx == -1) return const SizedBox.shrink();
                                        final matchedRes = guestReservations[matchIdx];
                                        if (matchedRes.status.trim().toUpperCase() == 'CANCELLED') {
                                          return const SizedBox.shrink();
                                        }
                                        final hasOverride = matchedRes.invoiceGuestName != null &&
                                            matchedRes.invoiceGuestName!.trim().isNotEmpty &&
                                            matchedRes.invoiceGuestName!.trim() != matchedRes.guestName.trim();
                                        return Padding(
                                          padding: const EdgeInsets.only(top: 10),
                                          child: Wrap(
                                            spacing: 8,
                                            runSpacing: 6,
                                            crossAxisAlignment: WrapCrossAlignment.center,
                                            children: [
                                              if (matchedRes.invoiceNumber != null &&
                                                  matchedRes.invoiceNumber!.trim().isNotEmpty)
                                                Container(
                                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                                  decoration: BoxDecoration(
                                                    color: const Color(0xFFF0F9FF),
                                                    borderRadius: BorderRadius.circular(6),
                                                    border: Border.all(color: const Color(0xFFBAE6FD)),
                                                  ),
                                                  child: Text(
                                                    'Bill No: ${matchedRes.invoiceNumber!.trim()}',
                                                    style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, fontFamily: 'monospace', color: Color(0xFF0369A1)),
                                                  ),
                                                ),
                                              if (hasOverride)
                                                Container(
                                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                                  decoration: BoxDecoration(
                                                    color: const Color(0xFFEEF2FF),
                                                    borderRadius: BorderRadius.circular(6),
                                                    border: Border.all(color: const Color(0xFFC7D2FE)),
                                                  ),
                                                  child: Text(
                                                    'Bill Holder: ${matchedRes.effectiveInvoiceGuestName}',
                                                    style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Color(0xFF4F46E5)),
                                                  ),
                                                ),
                                              if (matchedRes.unpaidBalanceTotal > 0.01)
                                                OutlinedButton.icon(
                                                  onPressed: () async {
                                                    final updated = await recordRoomPaymentDialog(
                                                      ctx,
                                                      matchedRes,
                                                      fetchFresh: true,
                                                      apiService: _api,
                                                    );
                                                    if (updated == null) return;
                                                    if (ctx.mounted) {
                                                      setModalState(() {
                                                        guestReservations[matchIdx] = updated;
                                                      });
                                                    }
                                                    if (mounted) {
                                                      setState(() {
                                                        final idx = _reservations.indexWhere((r) => r.id == updated.id);
                                                        if (idx != -1) _reservations[idx] = updated;
                                                      });
                                                    }
                                                  },
                                                  icon: const Icon(Icons.payments_outlined, size: 13, color: Color(0xFF059669)),
                                                  label: Text(
                                                    matchedRes.effectivePaidTotal > 0.01 ? 'Pay Balance / Partial' : 'Mark Paid / Partial',
                                                    style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Color(0xFF059669)),
                                                  ),
                                                  style: OutlinedButton.styleFrom(
                                                    backgroundColor: const Color(0xFFECFDF5),
                                                    side: const BorderSide(color: Color(0xFFA7F3D0)),
                                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
                                                  ),
                                                ),
                                              OutlinedButton.icon(
                                                onPressed: () async {
                                                  final updated = await editAndSaveBillGuestName(
                                                    ctx,
                                                    matchedRes,
                                                    fetchFresh: true,
                                                    apiService: _api,
                                                  );
                                                  if (updated == null) return;
                                                  if (ctx.mounted) {
                                                    setModalState(() {
                                                      guestReservations[matchIdx] = updated;
                                                    });
                                                  }
                                                  if (mounted) {
                                                    setState(() {
                                                      final idx = _reservations.indexWhere((r) => r.id == updated.id);
                                                      if (idx != -1) _reservations[idx] = updated;
                                                    });
                                                  }
                                                },
                                                icon: const Icon(Icons.badge_outlined, size: 13, color: Color(0xFF4F46E5)),
                                                label: const Text('Edit Bill Name', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Color(0xFF4F46E5))),
                                                style: OutlinedButton.styleFrom(
                                                  backgroundColor: const Color(0xFFEEF2FF),
                                                  side: const BorderSide(color: Color(0xFFC7D2FE)),
                                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
                                                ),
                                              ),
                                              OutlinedButton.icon(
                                                onPressed: () async {
                                                  final prop = ConfigService().property;
                                                  final updated = await editAndSaveBillNumber(
                                                    ctx,
                                                    matchedRes,
                                                    fetchFresh: true,
                                                    apiService: _api,
                                                    fallbackAutoInvoiceNumber: prop.formatInvoiceNumber(prop.nextInvoiceSequence),
                                                  );
                                                  if (updated == null) return;
                                                  if (ctx.mounted) {
                                                    setModalState(() {
                                                      guestReservations[matchIdx] = updated;
                                                    });
                                                  }
                                                  if (mounted) {
                                                    setState(() {
                                                      final idx = _reservations.indexWhere((r) => r.id == updated.id);
                                                      if (idx != -1) _reservations[idx] = updated;
                                                    });
                                                  }
                                                },
                                                icon: const Icon(Icons.tag, size: 13, color: Color(0xFF0369A1)),
                                                label: const Text('Edit Bill No.', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Color(0xFF0369A1))),
                                                style: OutlinedButton.styleFrom(
                                                  backgroundColor: const Color(0xFFF0F9FF),
                                                  side: const BorderSide(color: Color(0xFFBAE6FD)),
                                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
                                                ),
                                              ),
                                              OutlinedButton.icon(
                                                onPressed: () async {
                                                  final fresh = await _api.getFreshReservation(matchedRes);
                                                  if (!ctx.mounted) return;
                                                  Reservation liveRes = fresh;
                                                  await PdfService.generateAndPrintInvoice(
                                                    reservation: fresh,
                                                    property: ConfigService().property,
                                                    context: ctx,
                                                    onInvoiceGuestNameChanged: (updatedName) {
                                                      liveRes = liveRes.copyWith(
                                                        invoiceGuestName: updatedName,
                                                        clearInvoiceGuestName: updatedName == null || updatedName.trim().isEmpty,
                                                      );
                                                      if (ctx.mounted) {
                                                        setModalState(() {
                                                          guestReservations[matchIdx] = liveRes;
                                                        });
                                                      }
                                                      if (mounted) {
                                                        setState(() {
                                                          final idx = _reservations.indexWhere((r) => r.id == fresh.id);
                                                          if (idx != -1) _reservations[idx] = liveRes;
                                                        });
                                                      }
                                                    },
                                                    onInvoiceNumberChanged: (updatedNumber) {
                                                      liveRes = liveRes.copyWith(
                                                        invoiceNumber: updatedNumber,
                                                        clearInvoiceNumber: updatedNumber == null || updatedNumber.trim().isEmpty,
                                                      );
                                                      if (ctx.mounted) {
                                                        setModalState(() {
                                                          guestReservations[matchIdx] = liveRes;
                                                        });
                                                      }
                                                      if (mounted) {
                                                        setState(() {
                                                          final idx = _reservations.indexWhere((r) => r.id == fresh.id);
                                                          if (idx != -1) _reservations[idx] = liveRes;
                                                        });
                                                      }
                                                    },
                                                  );
                                                },
                                                icon: const Icon(Icons.picture_as_pdf, size: 13),
                                                label: const Text('PDF Tax Invoice', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600)),
                                                style: OutlinedButton.styleFrom(
                                                  foregroundColor: const Color(0xFF131B2E),
                                                  side: const BorderSide(color: Color(0xFFCBD5E1)),
                                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
                                                ),
                                              ),
                                            ],
                                          ),
                                        );
                                      },
                                    ),
                                  ],
                                ),
                              );
                            }).toList(),
                          ),
                      ],
                    ),
                  ),
                ),

                // Modal Footer
                Container(
                  padding: EdgeInsets.symmetric(horizontal: isNarrowScreen ? 14 : 24, vertical: 14),
                  decoration: const BoxDecoration(
                    color: Color(0xFFFAF8FF),
                    border: Border(top: BorderSide(color: Color(0x33C2C8C4))),
                    borderRadius: BorderRadius.only(bottomLeft: Radius.circular(20), bottomRight: Radius.circular(20)),
                  ),
                  child: SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        Text(
                          'Total Past Spend: ₹${guest.lifetimeSpend.toInt()} • Stays: ${guest.totalStays}',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF2563EB)),
                        ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            TextButton(
                              onPressed: () => Navigator.pop(ctx),
                              child: const Text('Close', style: TextStyle(color: Color(0xFF727875))),
                            ),
                            OutlinedButton.icon(
                              onPressed: uploadingDoc ? null : pickAndUpload,
                              icon: const Icon(Icons.badge_outlined, size: 14),
                              label: Text(uploadingDoc ? 'Uploading...' : 'Upload KYC ID Scan'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFF2563EB),
                                side: const BorderSide(color: Color(0x4D2563EB)),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                              ),
                            ),
                            ElevatedButton.icon(
                              onPressed: () {
                                Navigator.pop(ctx);
                                showDialog(
                                  context: context,
                                  builder: (_) => const NewReservationDialog(),
                                );
                              },
                              icon: const Icon(Icons.add, size: 14, color: Color(0xFFFFFFFF)),
                              label: const Text('Book New Stay for Guest'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF2563EB),
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            ),
          ),
        );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator(color: AppTheme.primary));
    }

    final displayed = _filteredGuests;
    final totalGuests = _guests.length;
    final pastGuestsCount = _guests.where((g) => g.currentStatus == 'PAST_GUEST').length;
    final inHouseCount = _guests.where((g) => g.currentStatus == 'IN_HOUSE').length;
    final vipCount = _guests.where((g) => g.vipTier != 'Standard').length;
    final totalPortfolioSpend = _guests.fold<double>(0, (sum, g) => sum + g.lifetimeSpend);

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. Header Bar with Actions
          LayoutBuilder(
            builder: (context, constraints) {
              final isCompact = constraints.maxWidth < 860;
              final titleBlock = Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: const Color(0xFF2563EB).withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.people_alt, color: Color(0xFF2563EB), size: 20),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Guest Directory & Customer Records',
                          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Color(0xFF131B2E)),
                        ),
                        Text(
                          'Search past and active guests, view full contact numbers, ID proof, and chronological stay folios.',
                          style: TextStyle(fontSize: 12, color: Color(0xFF727875)),
                        ),
                      ],
                    ),
                  ),
                ],
              );
              final actionsBlock = Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _exportGuestDirectoryCsv,
                    icon: const Icon(Icons.download, size: 14),
                    label: const Text('Export CSV', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF2563EB),
                      side: const BorderSide(color: Color(0xFFC3C6D7)),
                      backgroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    ),
                  ),
                  ElevatedButton.icon(
                    onPressed: _showAddGuestDialog,
                    icon: const Icon(Icons.person_add, size: 14, color: Color(0xFFFFFFFF)),
                    label: const Text('Add Guest', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.white)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF2563EB),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      elevation: 0,
                    ),
                  ),
                ],
              );

              if (isCompact) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(width: double.infinity, child: titleBlock),
                    const SizedBox(height: 12),
                    actionsBlock,
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: titleBlock),
                  const SizedBox(width: 16),
                  actionsBlock,
                ],
              );
            },
          ),

          const SizedBox(height: 20),

          // 2. Top KPI Cards
          LayoutBuilder(
            builder: (context, constraints) {
              final showRevenue = _auth.canViewRevenue;
              final isWide = constraints.maxWidth > 950;
              final desktopCols = showRevenue ? 5 : 4;
              final cardWidth = isWide
                  ? (constraints.maxWidth - (16 * (desktopCols - 1))) / desktopCols
                  : (constraints.maxWidth - 16) / 2;

              return Wrap(
                spacing: 16,
                runSpacing: 16,
                children: [
                  _buildKpiCard('ALL REGISTERED GUESTS', '$totalGuests Guests', 'Complete database', const Color(0xFF131B2E), cardWidth),
                  _buildKpiCard('PAST GUESTS (HISTORY)', '$pastGuestsCount Checked-out', 'Previous visits', const Color(0xFF785F30), cardWidth, isSelected: _filterCategory == 'PAST', onTap: () => setState(() => _filterCategory = _filterCategory == 'PAST' ? 'ALL' : 'PAST')),
                  _buildKpiCard('IN-HOUSE GUESTS', '$inHouseCount Resident', 'Active keys occupied', const Color(0xFF10B981), cardWidth, isSelected: _filterCategory == 'IN_HOUSE', onTap: () => setState(() => _filterCategory = _filterCategory == 'IN_HOUSE' ? 'ALL' : 'IN_HOUSE')),
                  _buildKpiCard('VIP & RETURNEES', '$vipCount Returnees', 'Multi-stay travelers', const Color(0xFF0284C7), cardWidth, isSelected: _filterCategory == 'VIP', onTap: () => setState(() => _filterCategory = _filterCategory == 'VIP' ? 'ALL' : 'VIP')),
                  if (showRevenue)
                    _buildKpiCard('LIFETIME REVENUE', '₹${totalPortfolioSpend.toInt()}', 'Total guest spend', const Color(0xFF2563EB), cardWidth),
                ],
              );
            },
          ),

          const SizedBox(height: 24),

          // 3. Search & Filter Bar
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0x4DC3C6D7)),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    // Search Field
                    Expanded(
                      child: SizedBox(
                        height: 40,
                        child: TextField(
                          onChanged: (val) => setState(() => _searchQuery = val),
                          style: const TextStyle(fontSize: 12),
                          decoration: InputDecoration(
                            hintText: 'Search guest by full name, phone number (+91), email, city, or room...',
                            hintStyle: const TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
                            prefixIcon: const Icon(Icons.search, size: 16, color: Color(0xFF64748B)),
                            filled: true,
                            fillColor: const Color(0xFFF8FAFC),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 0),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Color(0x4DC3C6D7))),
                            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Color(0x4DC3C6D7))),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),

                    // Sort Dropdown
                    Container(
                      height: 40,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0x4DC3C6D7)),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: (!_auth.canViewRevenue && _sortBy == 'SPEND') ? 'RECENT' : _sortBy,
                          icon: const Icon(Icons.sort, size: 16),
                          style: const TextStyle(fontSize: 12, color: Color(0xFF1B1C19), fontWeight: FontWeight.w600),
                          items: [
                            const DropdownMenuItem(value: 'RECENT', child: Text('Sort: Recent Stay')),
                            if (_auth.canViewRevenue)
                              const DropdownMenuItem(value: 'SPEND', child: Text('Sort: Highest Spend')),
                            const DropdownMenuItem(value: 'STAYS', child: Text('Sort: Most Stays')),
                            const DropdownMenuItem(value: 'NAME', child: Text('Sort: Name (A-Z)')),
                          ],
                          onChanged: (val) {
                            if (val != null) setState(() => _sortBy = val);
                          },
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Category Filter Chips
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _buildFilterChip('ALL', 'All Guests (${_guests.length})'),
                    _buildFilterChip('PAST', 'Past Guests Only ($pastGuestsCount)'),
                    _buildFilterChip('IN_HOUSE', 'In-House Resident ($inHouseCount)'),
                    _buildFilterChip('UPCOMING', 'Upcoming Confirmed (${_guests.where((g) => g.currentStatus == 'CONFIRMED').length})'),
                    _buildFilterChip('VIP', 'VIP Returnees ($vipCount)'),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 20),

          // 4. Guest Directory Cards Grid
          if (displayed.isEmpty)
            Container(
              padding: const EdgeInsets.all(40),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0x4DC3C6D7)),
              ),
              child: const Column(
                children: [
                  Icon(Icons.search_off, size: 40, color: Color(0xFFC3C6D7)),
                  SizedBox(height: 10),
                  Text('No guest records match your filter criteria.', style: TextStyle(fontSize: 14, color: Color(0xFF727875))),
                ],
              ),
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final crossAxisCount = constraints.maxWidth > 1150 ? 2 : 1;
                return GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: crossAxisCount,
                    crossAxisSpacing: 16,
                    mainAxisSpacing: 16,
                    childAspectRatio: crossAxisCount == 2 ? 2.3 : 2.5,
                  ),
                  itemCount: displayed.length,
                  itemBuilder: (context, idx) {
                    final guest = displayed[idx];
                    return _buildGuestCard(guest);
                  },
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _buildGuestCard(GuestProfile guest) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0x4DC3C6D7)),
        boxShadow: const [BoxShadow(color: Color(0x08000000), blurRadius: 8, offset: Offset(0, 2))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // Top Row: Avatar + Name + VIP + Status
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  GuestAvatar(
                    photoUrl: guest.photoUrl,
                    guestName: guest.name,
                    size: 42,
                    shape: BoxShape.rectangle,
                    borderRadius: BorderRadius.circular(10),
                    canEnlarge: true,
                    canEdit: true,
                    onEdit: () => _handleChangeGuestPhoto(guest),
                    onRemove: () => _handleRemoveGuestPhoto(guest),
                  ),
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            guest.name,
                            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Color(0xFF131B2E)),
                          ),
                          const SizedBox(width: 6),
                          _buildVipBadge(guest.vipTier),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        () {
                          final rawNum = guest.idProofNumber.trim();
                          final rawType = guest.idProofType.trim();
                          final baseLoc = '${guest.city}, ${guest.country}';
                          if (rawNum.isEmpty || rawNum == 'VERIFIED_FILE_UPLOAD') {
                            if (rawNum == 'VERIFIED_FILE_UPLOAD' || (rawType.isNotEmpty && rawType != 'ID Proof')) {
                              return '$baseLoc • ${rawType.isEmpty ? "KYC" : rawType} Verified';
                            }
                            return baseLoc;
                          }
                          return '$baseLoc • ${rawType.isEmpty ? "ID Proof" : rawType}: $rawNum';
                        }(),
                        style: const TextStyle(fontSize: 10, color: Color(0xFF727875)),
                      ),
                    ],
                  ),
                ],
              ),
              _buildStatusBadge(guest.currentStatus),
            ],
          ),

          // Contact Details Row (Prominent Phone & Email with actions)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0x33C2C8C4)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    const Icon(Icons.phone, size: 14, color: Color(0xFF2563EB)),
                    const SizedBox(width: 6),
                    SelectableText(
                      guest.phone,
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF131B2E)),
                    ),
                  ],
                ),
                Row(
                  children: [
                    // Call Shortcut
                    InkWell(
                      onTap: () {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Calling ${guest.phone}...'), duration: const Duration(seconds: 1)),
                        );
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFFE0F2FE),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Row(
                          children: [
                            Icon(Icons.call, size: 12, color: Color(0xFF0284C7)),
                            SizedBox(width: 4),
                            Text('Call', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF0284C7))),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // Bottom Stats & View History Button
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              runAlignment: WrapAlignment.start,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 10,
              children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _auth.canViewRevenue
                        ? '${guest.totalStays} ${guest.totalStays == 1 ? 'Stay' : 'Stays'} • ${guest.totalNights} ${guest.totalNights == 1 ? 'Night' : 'Nights'} • Total Spend: ₹${guest.lifetimeSpend.toInt()}'
                        : '${guest.totalStays} ${guest.totalStays == 1 ? 'Stay' : 'Stays'} • ${guest.totalNights} ${guest.totalNights == 1 ? 'Night' : 'Nights'}',
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF2563EB)),
                  ),
                  Text(
                    'Last Stay: ${guest.lastStayDates} (${guest.lastRoom})',
                    style: const TextStyle(fontSize: 10, color: Color(0xFF727875)),
                  ),
                  if (guest.kycDocuments.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: AppTheme.cleanGreenLight,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        '${guest.kycDocuments.length} KYC File(s) Attached',
                        style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: AppTheme.cleanGreen),
                      ),
                    ),
                  ],
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => _confirmDeleteGuest(guest),
                    icon: const Icon(Icons.delete_outline, size: 13, color: Color(0xFFDC2626)),
                    label: const Text('Delete Customer', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFFDC2626))),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFDC2626),
                      side: const BorderSide(color: Color(0x4DDC2626)),
                      backgroundColor: const Color(0xFFFEF2F2),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _showGuestDetailModal(guest),
                    icon: const Icon(Icons.history, size: 13),
                    label: const Text('View Stay History & Folio', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF2563EB),
                      side: const BorderSide(color: Color(0x4DC3C6D7)),
                      backgroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    ),
                  ),
                ],
              ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChip(String key, String label) {
    final isSel = _filterCategory == key;
    return Padding(
      padding: EdgeInsets.zero,
      child: ChoiceChip(
        label: Text(label, style: TextStyle(fontSize: 11, fontWeight: isSel ? FontWeight.bold : FontWeight.w500, color: isSel ? Colors.white : const Color(0xFF1B1C19))),
        selected: isSel,
        selectedColor: const Color(0xFF2563EB),
        backgroundColor: const Color(0xFFF2F3FF),
        onSelected: (_) => setState(() => _filterCategory = key),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: BorderSide(color: isSel ? const Color(0xFF2563EB) : const Color(0x33C2C8C4))),
        showCheckmark: false,
      ),
    );
  }

  Widget _buildVipBadge(String tier) {
    Color bg = const Color(0xFFF1F5F9);
    Color fg = const Color(0xFF475569);
    if (tier == 'Gold VIP') {
      bg = const Color(0xFFFEF3C7);
      fg = const Color(0xFFB45309);
    } else if (tier == 'Silver Returnee') {
      bg = const Color(0xFFE2E8F0);
      fg = const Color(0xFF334155);
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(4)),
      child: Text(tier, style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: fg)),
    );
  }

  Widget _buildStatusBadge(String status) {
    Color bg = const Color(0xFFF1F5F9);
    Color fg = const Color(0xFF475569);
    String label = 'Past Guest';

    if (status == 'IN_HOUSE') {
      bg = const Color(0xFFDCFCE7);
      fg = const Color(0xFF166534);
      label = 'In-House';
    } else if (status == 'CONFIRMED') {
      bg = const Color(0xFFE0F2FE);
      fg = const Color(0xFF0369A1);
      label = 'Upcoming';
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
      child: Text(label, style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: fg)),
    );
  }

  Widget _buildStayStatusBadge(String status) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        status.replaceAll('_', ' '),
        style: const TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: Color(0xFF475569)),
      ),
    );
  }

  Widget _buildKpiCard(String title, String val, String sub, Color color, double width, {bool isSelected = false, VoidCallback? onTap}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        width: width,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: isSelected ? color.withValues(alpha: 0.08) : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: isSelected ? color : const Color(0x4DC3C6D7), width: isSelected ? 2 : 1),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: color, letterSpacing: 0.5)),
            const SizedBox(height: 6),
            Text(val, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Color(0xFF131B2E))),
            const SizedBox(height: 2),
            Text(sub, style: const TextStyle(fontSize: 10, color: Color(0xFF727875))),
          ],
        ),
      ),
    );
  }

  Widget _buildContactItem(IconData icon, String title, String val, {bool isBold = false}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontSize: 10, color: Color(0xFF727875))),
        const SizedBox(height: 3),
        Row(
          children: [
            Icon(icon, size: 12, color: const Color(0xFF2563EB)),
            const SizedBox(width: 4),
            Flexible(
              child: SelectableText(
                val,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: isBold ? FontWeight.bold : FontWeight.w500,
                  color: const Color(0xFF131B2E),
                ),
                maxLines: 1,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildStatMetric(String title, String val, IconData icon, {Color? color}) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0x4DC2C8C4)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 12, color: color ?? const Color(0xFF2563EB)),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: Color(0xFF727875)),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(val, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: color ?? const Color(0xFF131B2E)), maxLines: 1, overflow: TextOverflow.ellipsis),
          ],
        ),
      ),
    );
  }
}
