import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/models.dart';
import '../services/api_service.dart';
import '../services/audit_service.dart';
import '../services/auth_service.dart';
import '../services/config_service.dart';
import '../services/pdf_service.dart';
import '../services/realtime_service.dart';
import '../theme/app_theme.dart';
import '../utils/camera_helper.dart';
import '../widgets/edit_bill_guest_name_dialog.dart';
import '../widgets/guest_photo_viewer.dart';
import '../widgets/new_reservation_dialog.dart';
import '../widgets/record_room_payment_dialog.dart';
import '../widgets/reservation_detail_dialog.dart';

class FrontDeskScreen extends StatefulWidget {
  const FrontDeskScreen({super.key});

  @override
  State<FrontDeskScreen> createState() => _FrontDeskScreenState();
}

class _FrontDeskScreenState extends State<FrontDeskScreen> {
  final ApiService _api = ApiService();
  final AuthService _auth = AuthService();
  final RealtimeService _realtime = RealtimeService();
  int _lastSyncPulse = 0;
  List<Room> _rooms = [];
  List<Reservation> _reservations = [];
  bool _loading = true;
  String _searchQuery = '';
  String _activeTab = 'ARRIVALS'; // ARRIVALS, DEPARTURES, IN_HOUSE, ROOMS
  String _frontDeskSort = 'DATE_ASC'; // DATE_ASC, DATE_DESC, NAME_ASC, ROOM_ASC, FOLIO_DESC

  @override
  void initState() {
    super.initState();
    _lastSyncPulse = _realtime.syncPulseCount;
    _realtime.addListener(_onRealtimeSync);
    _loadData();
  }

  @override
  void dispose() {
    _realtime.removeListener(_onRealtimeSync);
    super.dispose();
  }

  void _onRealtimeSync() {
    if (_realtime.syncPulseCount != _lastSyncPulse) {
      _lastSyncPulse = _realtime.syncPulseCount;
      _loadData(silent: true);
    }
  }

  Future<void> _loadData({bool silent = false}) async {
    if (!silent) setState(() => _loading = true);
    final rooms = await _api.getRooms();
    final res = await _api.getReservations();
    if (!mounted) return;
    setState(() {
      _rooms = rooms;
      _reservations = res;
      _loading = false;
    });
  }

  void _openReservationDetail(Reservation res) {
    showDialog(
      context: context,
      builder: (_) => ReservationDetailDialog(
        reservation: res,
        onRefresh: () => _loadData(silent: true),
      ),
    );
  }

  Future<void> _pickAndUploadIdScan(Reservation res) async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['jpg', 'jpeg', 'png', 'pdf'],
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();

      final resp = await _api.uploadIdScan(
        bytes: bytes,
        fileName: file.name,
        guestName: res.guestName,
        reservationId: res.id,
        guestEmail: res.guestEmail,
      );
      if (!mounted) return;
      if (resp['success'] == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('ID scan uploaded for ${res.guestName} (${resp['scan']?['provider'] ?? 'OK'}).'),
            backgroundColor: AppTheme.cleanGreen,
          ),
        );
        _loadData(silent: true);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Upload failed: ${resp['error'] ?? 'Unknown error'}'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('ID upload error: $e'), backgroundColor: Colors.redAccent),
      );
    }
  }

  Future<void> _openFreshCheckOutDialog(Reservation initialRes) async {
    final fresh = await _api.getFreshReservation(initialRes);
    if (!mounted) return;
    setState(() {
      final idx = _reservations.indexWhere((r) => r.id == fresh.id);
      if (idx != -1) _reservations[idx] = fresh;
    });
    _showCheckOutDialog(fresh);
  }

  Future<void> _openFreshPdfInvoice(Reservation initialRes) async {
    final fresh = await _api.getFreshReservation(initialRes);
    if (!mounted) return;
    setState(() {
      final idx = _reservations.indexWhere((r) => r.id == fresh.id);
      if (idx != -1) _reservations[idx] = fresh;
    });
    await PdfService.generateAndPrintInvoice(
      reservation: fresh,
      property: ConfigService().property,
      context: context,
      onInvoiceGuestNameChanged: (updatedName) {
        if (!mounted) return;
        setState(() {
          final idx = _reservations.indexWhere((r) => r.id == fresh.id);
          if (idx != -1) {
            _reservations[idx] = _reservations[idx].copyWith(
              invoiceGuestName: updatedName,
              clearInvoiceGuestName:
                  updatedName == null || updatedName.trim().isEmpty,
            );
          }
        });
      },
      onInvoiceNumberChanged: (updatedNumber) {
        if (!mounted) return;
        setState(() {
          final idx = _reservations.indexWhere((r) => r.id == fresh.id);
          if (idx != -1) {
            _reservations[idx] = _reservations[idx].copyWith(
              invoiceNumber: updatedNumber,
              clearInvoiceNumber:
                  updatedNumber == null || updatedNumber.trim().isEmpty,
            );
          }
        });
      },
    );
  }

  Future<void> _openEditBillGuestNameDialog(Reservation initialRes) async {
    final updated = await editAndSaveBillGuestName(
      context,
      initialRes,
      fetchFresh: true,
      apiService: _api,
    );
    if (updated == null || !mounted) return;
    setState(() {
      final idx = _reservations.indexWhere((r) => r.id == updated.id);
      if (idx != -1) _reservations[idx] = updated;
    });
  }

  Future<void> _openEditBillNumberDialog(Reservation initialRes) async {
    final prop = ConfigService().property;
    final updated = await editAndSaveBillNumber(
      context,
      initialRes,
      fetchFresh: true,
      apiService: _api,
      fallbackAutoInvoiceNumber: prop.formatInvoiceNumber(prop.nextInvoiceSequence),
    );
    if (updated == null || !mounted) return;
    setState(() {
      final idx = _reservations.indexWhere((r) => r.id == updated.id);
      if (idx != -1) _reservations[idx] = updated;
    });
  }

  Future<void> _openRecordPaymentDialog(Reservation initialRes) async {
    final updated = await recordRoomPaymentDialog(
      context,
      initialRes,
      fetchFresh: true,
      apiService: _api,
    );
    if (updated == null || !mounted) return;
    setState(() {
      final idx = _reservations.indexWhere((r) => r.id == updated.id);
      if (idx != -1) _reservations[idx] = updated;
    });
  }

  void _toggleCheckIn(Reservation res) {
    if (res.status == 'CHECKED_IN') {
      _openFreshCheckOutDialog(res);
      return;
    }

    final hasExistingId = res.idVerified ||
        (res.idProofNumber != null && res.idProofNumber!.trim().isNotEmpty) ||
        (res.idScanUrl != null && res.idScanUrl!.trim().isNotEmpty);

    if (hasExistingId) {
      _executeCheckIn(
        res,
        idScanType: res.idScanType ?? 'Aadhaar Card',
        idProofNumber: res.idProofNumber ?? 'ID_ON_FILE',
        idScanUrl: res.idScanUrl,
        idScanBackUrl: res.idScanBackUrl,
      );
    } else {
      _showMandatoryKycCheckInDialog(res);
    }
  }

  Future<void> _showMandatoryKycCheckInDialog(Reservation res) async {
    String idType = res.idScanType ?? 'Aadhaar Card';
    final idNumberCtrl = TextEditingController(text: res.idProofNumber ?? '');
    String? localScanUrl = res.idScanUrl;
    String? localScanBackUrl = res.idScanBackUrl;
    String? guestPhotoUrl = res.photoUrl;
    bool physicalVerified = false;
    String? validationError;
    bool submitting = false;

    try {
      await showDialog(
        context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          backgroundColor: Colors.white,
          title: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: Colors.amber.shade100,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.shield_outlined, color: Colors.amber, size: 20),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Mandatory ID Proof Check-In', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                    Text('Government photo ID required before issuing keys', style: TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
                  ],
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Guest Info Card
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceLow,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppTheme.border),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: AppTheme.primaryContainer,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          'Room ${res.roomNumber}',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white),
                        ),
                      ),
                      const SizedBox(width: 10),
                      GuestAvatar(
                        photoUrl: guestPhotoUrl,
                        guestName: res.guestName,
                        size: 34,
                        canEnlarge: true,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(res.guestName, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppTheme.textPrimary)),
                            Text('#${res.reservationNumber} • ${res.roomTypeName}', style: const TextStyle(fontSize: 10.5, color: AppTheme.textSecondary)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // Alert Note
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFFCD34D)),
                  ),
                  child: const Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.info_outline, size: 14, color: Color(0xFF92400E)),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Optional during advance booking, but strictly mandatory at check-in as per resort regulations. Staff must record and verify government ID details.',
                          style: TextStyle(fontSize: 11, color: Color(0xFF92400E), height: 1.3),
                        ),
                      ),
                    ],
                  ),
                ),
                if (validationError != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppTheme.errorRedLight,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(validationError!, style: const TextStyle(fontSize: 11, color: AppTheme.errorRed, fontWeight: FontWeight.w600)),
                  ),
                ],
                const SizedBox(height: 14),

                // ID Type Dropdown
                const Text('Government ID Type *', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                DropdownButtonFormField<String>(
                  value: idType,
                  decoration: InputDecoration(
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'Aadhaar Card', child: Text('Aadhaar Card (UIDAI)')),
                    DropdownMenuItem(value: 'Passport', child: Text('Passport (International / Indian)')),
                    DropdownMenuItem(value: 'Driving License', child: Text('Driving License')),
                    DropdownMenuItem(value: 'Voter ID', child: Text('Voter ID (Election Card)')),
                    DropdownMenuItem(value: 'Government ID', child: Text('Other Government Photo ID')),
                  ],
                  onChanged: (v) {
                    if (v != null) setDialogState(() => idType = v);
                  },
                ),
                const SizedBox(height: 10),

                // ID Number
                const Text('ID Proof Number *', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                TextField(
                  controller: idNumberCtrl,
                  style: const TextStyle(fontSize: 12.5, fontFamily: 'monospace'),
                  decoration: InputDecoration(
                    hintText: 'e.g. 12-digit Aadhaar / Passport No.',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  ),
                  onChanged: (_) {
                    if (validationError != null) setDialogState(() => validationError = null);
                  },
                ),
                const SizedBox(height: 10),

                // Upload Scan Buttons (Front & Back)
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final file = await FilePicker.pickFile(
                            type: FileType.custom,
                            allowedExtensions: ['jpg', 'jpeg', 'png', 'pdf'],
                          );
                          if (file != null) {
                            final bytes = await file.readAsBytes();
                            final resp = await _api.uploadIdScan(
                              bytes: bytes,
                              fileName: file.name,
                              guestName: res.guestName,
                              reservationId: res.id,
                              guestEmail: res.guestEmail,
                              docType: '$idType (Front)',
                            );
                            if (resp['success'] == true) {
                              setDialogState(() {
                                localScanUrl = resp['scan']?['url']?.toString() ?? 'uploaded';
                                validationError = null;
                              });
                            }
                          }
                        },
                        icon: Icon(localScanUrl != null ? Icons.verified : Icons.upload_file, size: 14, color: localScanUrl != null ? AppTheme.cleanGreen : AppTheme.primary),
                        label: Text(
                          localScanUrl != null ? 'Front Attached' : 'Upload Front ID',
                          style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: localScanUrl != null ? AppTheme.cleanGreen : AppTheme.primary),
                        ),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 8),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final file = await FilePicker.pickFile(
                            type: FileType.custom,
                            allowedExtensions: ['jpg', 'jpeg', 'png', 'pdf'],
                          );
                          if (file != null) {
                            final bytes = await file.readAsBytes();
                            final resp = await _api.uploadIdScan(
                              bytes: bytes,
                              fileName: file.name,
                              guestName: res.guestName,
                              reservationId: res.id,
                              guestEmail: res.guestEmail,
                              docType: '$idType (Back)',
                            );
                            if (resp['success'] == true) {
                              setDialogState(() {
                                localScanBackUrl = resp['scan']?['url']?.toString() ?? 'uploaded';
                                validationError = null;
                              });
                            }
                          }
                        },
                        icon: Icon(localScanBackUrl != null ? Icons.verified : Icons.upload_file, size: 14, color: localScanBackUrl != null ? AppTheme.cleanGreen : AppTheme.textSecondary),
                        label: Text(
                          localScanBackUrl != null ? 'Back Attached' : 'Upload Back ID',
                          style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: localScanBackUrl != null ? AppTheme.cleanGreen : AppTheme.textSecondary),
                        ),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 8),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),

                // Client Headshot Photo (Optional) - BOTH BUTTONS VISIBLE
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Row(
                            children: [
                              Icon(Icons.account_box_outlined, size: 14, color: Color(0xFF2563EB)),
                              SizedBox(width: 6),
                              Text('Client Portrait Photo', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF1E293B))),
                            ],
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                            decoration: BoxDecoration(
                              color: guestPhotoUrl != null ? const Color(0xFFDCFCE7) : const Color(0xFFF1F5F9),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              guestPhotoUrl != null ? 'PHOTO ATTACHED' : 'OPTIONAL',
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.bold,
                                color: guestPhotoUrl != null ? const Color(0xFF15803D) : const Color(0xFF64748B),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: ElevatedButton.icon(
                              onPressed: () async {
                                final capture = await CameraHelper.captureWithCamera(ctx);
                                if (capture != null) {
                                  final resp = await _api.uploadGuestPhoto(
                                    bytes: capture.bytes,
                                    fileName: capture.fileName,
                                    reservationId: res.id,
                                    guestName: res.guestName,
                                  );
                                  setDialogState(() {
                                    guestPhotoUrl = resp;
                                  });
                                }
                              },
                              icon: const Icon(Icons.photo_camera, size: 13, color: Colors.white),
                              label: const Text('Take with Camera', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF2563EB),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () async {
                                final file = await FilePicker.pickFile(
                                  type: FileType.custom,
                                  allowedExtensions: ['jpg', 'jpeg', 'png', 'webp'],
                                );
                                if (file != null) {
                                  final bytes = await file.readAsBytes();
                                  final resp = await _api.uploadGuestPhoto(
                                    bytes: bytes,
                                    fileName: file.name,
                                    reservationId: res.id,
                                    guestName: res.guestName,
                                  );
                                  setDialogState(() {
                                    guestPhotoUrl = resp;
                                  });
                                }
                              },
                              icon: const Icon(Icons.file_upload_outlined, size: 14, color: Color(0xFF1D4ED8)),
                              label: const Text('Upload from Device', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: Color(0xFF1D4ED8))),
                              style: OutlinedButton.styleFrom(
                                side: const BorderSide(color: Color(0xFF93C5FD)),
                                backgroundColor: const Color(0xFFEFF6FF),
                                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),

                // Verification confirmation checkbox
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: physicalVerified,
                  onChanged: (v) => setDialogState(() => physicalVerified = v ?? false),
                  title: const Text(
                    'Physical photo ID inspected & verified at front desk counter',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppTheme.textPrimary),
                  ),
                  controlAffinity: ListTileControlAffinity.leading,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton.icon(
              onPressed: submitting
                  ? null
                  : () async {
                      final idNum = idNumberCtrl.text.trim();
                      if (idNum.isEmpty && localScanUrl == null && !physicalVerified) {
                        setDialogState(() => validationError = 'Mandatory ID requirement: Enter ID number or confirm physical inspection.');
                        return;
                      }
                      setDialogState(() => submitting = true);
                      Navigator.pop(ctx);
                      await _executeCheckIn(
                        res,
                        idScanType: idType,
                        idProofNumber: idNum.isNotEmpty ? idNum : 'PHYSICAL_INSPECTED',
                        idScanUrl: localScanUrl,
                        idScanBackUrl: localScanBackUrl,
                        photoUrl: guestPhotoUrl,
                      );
                    },
              icon: const Icon(Icons.check_circle, size: 15, color: Colors.white),
              label: Text(submitting ? 'Verifying...' : 'Verify ID & Complete Check-In'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.cleanGreen,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
            ),
          ],
        ),
      ),
    );
    } finally {
      idNumberCtrl.dispose();
    }
  }

  Future<void> _executeCheckIn(
    Reservation res, {
    required String idScanType,
    required String idProofNumber,
    String? idScanUrl,
    String? idScanBackUrl,
    String? photoUrl,
  }) async {
    final effectivePhoto = (photoUrl != null && photoUrl.isNotEmpty) ? photoUrl : res.photoUrl;
    setState(() {
      final index = _reservations.indexWhere((r) => r.id == res.id);
      if (index != -1) {
        _reservations[index] = _reservations[index].copyWith(
          status: 'CHECKED_IN',
          idScanType: idScanType,
          idProofNumber: idProofNumber,
          idScanUrl: idScanUrl ?? res.idScanUrl,
          idScanBackUrl: idScanBackUrl ?? res.idScanBackUrl,
          photoUrl: effectivePhoto,
          idVerified: true,
        );
      }
    });

    await _api.checkInGuest(
      reservationId: res.id,
      idScanType: idScanType,
      idProofNumber: idProofNumber,
      idScanUrl: idScanUrl,
      idScanBackUrl: idScanBackUrl,
      photoUrl: effectivePhoto,
    );
    final actor = _auth.currentUser;
    await AuditService().logEvent(
      actor: '${actor.name} (${actor.roleCode})',
      action: 'GUEST_CHECK_IN',
      category: 'CHECKIN',
      entity: 'Room ${res.roomNumber} • #${res.reservationNumber}',
      desc: 'Checked in ${res.guestName} into Room ${res.roomNumber} (${res.roomTypeName}).',
    );

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('${res.guestName} verified with $idScanType ($idProofNumber) & checked into Room ${res.roomNumber}!'),
        backgroundColor: AppTheme.cleanGreen,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  Future<void> _handleChangePhoto(Reservation res) async {
    showGuestPhotoChoiceDialog(
      context,
      onCamera: () async {
        final capture = await CameraHelper.captureWithCamera(context);
        if (capture == null) return;
        final photoUrl = await _api.uploadGuestPhoto(
          bytes: capture.bytes,
          fileName: capture.fileName,
          reservationId: res.id,
          guestName: res.guestName,
        );
        if (!mounted) return;
        setState(() {
          final idx = _reservations.indexWhere((r) => r.id == res.id);
          if (idx != -1) {
            _reservations[idx] = _reservations[idx].copyWith(photoUrl: photoUrl);
          }
        });
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Client photo captured & updated for ${res.guestName}!'),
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
          reservationId: res.id,
          guestName: res.guestName,
        );
        if (!mounted) return;
        setState(() {
          final idx = _reservations.indexWhere((r) => r.id == res.id);
          if (idx != -1) {
            _reservations[idx] = _reservations[idx].copyWith(photoUrl: photoUrl);
          }
        });
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Client photo updated for ${res.guestName}!'),
              backgroundColor: AppTheme.cleanGreen,
              duration: const Duration(seconds: 2),
            ),
          );
      },
    );
  }

  Future<void> _handleRemovePhoto(Reservation res) async {
    await _api.updateReservationPhoto(res.id, '', guestName: res.guestName);
    if (!mounted) return;
    setState(() {
      final idx = _reservations.indexWhere((r) => r.id == res.id);
      if (idx != -1) {
        _reservations[idx] = _reservations[idx].copyWith(photoUrl: '');
      }
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Client photo removed for ${res.guestName}.'),
        backgroundColor: const Color(0xFF64748B),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Widget _presetChip(
    String label,
    double amount,
    String desc,
    StateSetter setDialogState,
    List<Map<String, dynamic>> addedCharges,
    Function(double) onAdd,
  ) {
    return InkWell(
      onTap: () {
        setDialogState(() {
          addedCharges.add({'desc': desc, 'amount': amount});
          onAdd(amount);
        });
      },
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: AppTheme.surfaceLow,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppTheme.borderStrong),
        ),
        child: Text(label, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: AppTheme.textPrimary)),
      ),
    );
  }

  Future<void> _showCheckOutDialog(Reservation res) async {
    final List<Map<String, dynamic>> addedCharges = res.extraCharges
        .map((c) => Map<String, dynamic>.from(c)
          ..['desc'] = (c['description'] ?? c['desc'] ?? 'Room / POS Charge').toString()
          ..['amount'] = (c['amount'] as num?)?.toDouble() ?? 0.0)
        .toList();
    if (addedCharges.isEmpty && res.additionalCharges > 0) {
      addedCharges.add({
        'description': 'Bar / Restaurant / Miscellaneous Charges',
        'desc': 'Bar / Restaurant / Miscellaneous Charges',
        'amount': res.additionalCharges,
        'category': 'FOLIO_EXTRA',
        'targetFolio': 'GUEST_EXTRAS',
      });
    }
    double extraCharges = addedCharges.fold<double>(
      0.0,
      (sum, c) => sum + ((c['amount'] as num?)?.toDouble() ?? 0.0),
    );
    final descController = TextEditingController();
    final amountController = TextEditingController();
    final billGuestController =
        TextEditingController(text: res.effectiveInvoiceGuestName);
    final billNumberController = TextEditingController(
      text: (res.invoiceNumber ?? '').trim(),
    );
    String collectMethod = (res.checkoutPaymentMethod != null &&
            res.checkoutPaymentMethod!.trim().isNotEmpty)
        ? res.checkoutPaymentMethod!.trim()
        : ((res.isPaid && !res.hasUnpaidExtras)
            ? 'Pre-Paid'
            : 'UPI');
    bool collectionConfirmed = res.unpaidBalanceTotal <= 0.01;

    String fmtMoney(double v) => v % 1 == 0
        ? NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0).format(v)
        : NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2).format(v);

    try {
      await showDialog(
        context: context,
        builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final total = res.totalAmount + extraCharges;
            final double unpaidRoom = res.unpaidRoomAmount;
            final double unpaidExtras = addedCharges.fold<double>(
              0.0,
              (sum, c) =>
                  sum +
                  (c['settled'] == true
                      ? 0.0
                      : ((c['amount'] as num?)?.toDouble() ?? 0.0)),
            );
            final double partialExtrasCredit = res.paidAmount > res.totalAmount
                ? (res.paidAmount - res.totalAmount).clamp(0.0, unpaidExtras)
                : 0.0;
            final double dueNow =
                (unpaidRoom + unpaidExtras - partialExtrasCredit).clamp(0.0, total);

            return AlertDialog(
              backgroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              title: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: AppTheme.primaryContainer,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.logout, color: Colors.white, size: 18),
                  ),
                  const SizedBox(width: 10),
                  // Guest Profile Picture Avatar
                  GuestAvatar(
                    photoUrl: res.photoUrl,
                    guestName: res.guestName,
                    size: 38,
                    canEnlarge: true,
                    canEdit: true,
                    onEdit: () => _handleChangePhoto(res),
                    onRemove: () => _handleRemovePhoto(res),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Check-Out & Folio Settlement', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppTheme.textPrimary)),
                        Text('${res.guestName} • Room ${res.roomNumber}', style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
                      ],
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 480,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppTheme.surfaceLow,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppTheme.border),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('Base Room Tariff:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppTheme.textPrimary)),
                            Text(fmtMoney(res.totalAmount), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppTheme.textPrimary)),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),

                      const Text('Quick Miscellaneous & Incidental Presets:', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppTheme.textSecondary)),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          _presetChip('+ ₹350 Misc', 350, 'Miscellaneous Charge', setDialogState, addedCharges, (v) => extraCharges += v),
                          _presetChip('+ ₹500 Misc', 500, 'Miscellaneous Charge', setDialogState, addedCharges, (v) => extraCharges += v),
                          _presetChip('+ ₹1,000 Misc', 1000, 'Miscellaneous Charge', setDialogState, addedCharges, (v) => extraCharges += v),
                          _presetChip('+ ₹1,500 Misc', 1500, 'Miscellaneous Charge', setDialogState, addedCharges, (v) => extraCharges += v),
                          _presetChip('+ ₹2,500 Misc', 2500, 'Miscellaneous Charge', setDialogState, addedCharges, (v) => extraCharges += v),
                        ],
                      ),
                      const SizedBox(height: 14),

                      const Text('Add Miscellaneous Charge with Optional Detailing:', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppTheme.textSecondary)),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: SizedBox(
                              height: 38,
                              child: TextField(
                                controller: descController,
                                style: const TextStyle(fontSize: 11.5),
                                decoration: const InputDecoration(
                                  hintText: 'Detail / memo (optional)',
                                  contentPadding: EdgeInsets.symmetric(horizontal: 10),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            flex: 2,
                            child: SizedBox(
                              height: 38,
                              child: TextField(
                                controller: amountController,
                                keyboardType: TextInputType.number,
                                style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold),
                                decoration: const InputDecoration(
                                  hintText: '₹ Amount',
                                  contentPadding: EdgeInsets.symmetric(horizontal: 10),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          ElevatedButton(
                            onPressed: () {
                              final amt = double.tryParse(amountController.text) ?? 0;
                              if (amt > 0) {
                                final label = descController.text.trim().isNotEmpty
                                    ? 'Miscellaneous (${descController.text.trim()})'
                                    : 'Miscellaneous Charge';
                                setDialogState(() {
                                  addedCharges.add({
                                    'description': label,
                                    'desc': label,
                                    'amount': amt,
                                    'category': 'Miscellaneous',
                                    'targetFolio': 'GUEST_EXTRAS',
                                    'date': DateTime.now().toIso8601String().split('T').first,
                                  });
                                  extraCharges += amt;
                                  descController.clear();
                                  amountController.clear();
                                });
                              }
                            },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppTheme.primaryContainer,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                              elevation: 0,
                            ),
                            child: const Icon(Icons.add, size: 16),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      if (addedCharges.isNotEmpty) ...[
                        const Text('Bar, Restaurant & Miscellaneous Items:', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppTheme.textPrimary)),
                        const SizedBox(height: 4),
                        ...addedCharges.map((c) => Padding(
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(child: Text('• ${c['desc'] ?? c['description']}', style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary), overflow: TextOverflow.ellipsis)),
                                  const SizedBox(width: 8),
                                  Text(fmtMoney((c['amount'] as num?)?.toDouble() ?? 0.0), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                                ],
                              ),
                            )),
                        const SizedBox(height: 12),
                      ],

                      const Text(
                        'Guest Name on Checkout Bill (Optional):',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppTheme.textSecondary),
                      ),
                      const SizedBox(height: 4),
                      TextField(
                        controller: billGuestController,
                        keyboardType: TextInputType.multiline,
                        textInputAction: TextInputAction.newline,
                        minLines: 2,
                        maxLines: 4,
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                        decoration: InputDecoration(
                          hintText: 'Guest Name\nCompany Name / GSTIN (press Enter for next line)',
                          helperText: 'Press Enter for a second line (company name). Applies only to this checkout bill.',
                          helperStyle: const TextStyle(fontSize: 10.5, color: AppTheme.textMuted),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          suffixIcon: billGuestController.text.trim() != res.guestName.trim()
                              ? IconButton(
                                  tooltip: 'Reset to booking guest name',
                                  icon: const Icon(Icons.refresh, size: 16),
                                  onPressed: () => setDialogState(
                                    () => billGuestController.text = res.guestName,
                                  ),
                                )
                              : null,
                        ),
                        onChanged: (_) => setDialogState(() {}),
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'Hotel Room Bill / Invoice Number (Optional):',
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: AppTheme.textSecondary),
                      ),
                      const SizedBox(height: 4),
                      TextField(
                        controller: billNumberController,
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, fontFamily: 'monospace'),
                        decoration: InputDecoration(
                          hintText: ConfigService().property.formatInvoiceNumber(ConfigService().property.nextInvoiceSequence),
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                        ),
                      ),
                      const SizedBox(height: 12),

                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: dueNow > 0.01 ? const Color(0xFFB45309) : AppTheme.primaryContainer,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  dueNow > 0.01 ? 'Balance Due at Check-Out:' : 'Final Folio Total (All Paid):',
                                  style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold),
                                ),
                                Text(
                                  fmtMoney(dueNow > 0.01 ? dueNow : total),
                                  style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800),
                                ),
                              ],
                            ),
                            if (dueNow > 0.01) ...[
                              const SizedBox(height: 4),
                              Text(
                                'Grand Folio: ${fmtMoney(total)}${res.effectivePaidTotal > 0.01 ? ' • Paid So Far: ${fmtMoney(res.effectivePaidTotal)}' : ''} (Room ${res.isPaid ? 'Paid' : fmtMoney(unpaidRoom)} • POS/Extras ${fmtMoney(unpaidExtras)})',
                                style: const TextStyle(color: Colors.white70, fontSize: 11),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        dueNow > 0.01
                            ? 'Collect Unpaid Folio Balance (Checkout Mode of Payment):'
                            : 'Mode of Payment During Room Check-Out:',
                        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: AppTheme.textPrimary),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: (dueNow > 0.01
                                ? const ['UPI', 'Cash', 'Card', 'Bank Transfer']
                                : const ['Pre-Paid', 'UPI', 'Cash', 'Card', 'Bank Transfer'])
                            .map((m) {
                          final activeMethod = (dueNow > 0.01 && collectMethod == 'Pre-Paid')
                              ? 'UPI'
                              : collectMethod;
                          final selected = activeMethod == m;
                          return ChoiceChip(
                            label: Text(m, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: selected ? Colors.white : AppTheme.textPrimary)),
                            selected: selected,
                            selectedColor: AppTheme.primaryContainer,
                            onSelected: (_) => setDialogState(() => collectMethod = m),
                          );
                        }).toList(),
                      ),
                      if (dueNow > 0.01) ...[
                        const SizedBox(height: 8),
                        CheckboxListTile(
                          value: collectionConfirmed,
                          onChanged: (v) => setDialogState(() => collectionConfirmed = v == true),
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          activeColor: AppTheme.primaryContainer,
                          title: Text(
                            'Confirmed payment of ${fmtMoney(dueNow)} received via ${(dueNow > 0.01 && collectMethod == 'Pre-Paid') ? 'UPI' : collectMethod}',
                            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel', style: TextStyle(color: AppTheme.textMuted, fontSize: 12)),
                ),
                OutlinedButton.icon(
                  onPressed: () async {
                    final rawBillName = billGuestController.text.trim();
                    final normalizedBillName =
                        (rawBillName.isEmpty || rawBillName == res.guestName.trim())
                            ? null
                            : rawBillName;
                    final rawBillNumber = billNumberController.text.trim();
                    final previewCharges = addedCharges.map((c) {
                      final copy = Map<String, dynamic>.from(c);
                      copy['description'] =
                          (copy['description'] ?? copy['desc'] ?? 'Room / POS Charge').toString();
                      copy.remove('desc');
                      return copy;
                    }).toList();
                    final previewRes = res.copyWith(
                      additionalCharges: extraCharges,
                      extraCharges: previewCharges,
                      invoiceGuestName: normalizedBillName,
                      clearInvoiceGuestName: normalizedBillName == null,
                      invoiceNumber: rawBillNumber.isNotEmpty ? rawBillNumber : res.invoiceNumber,
                      clearInvoiceNumber: rawBillNumber.isEmpty && (res.invoiceNumber ?? '').isNotEmpty,
                    );
                    await PdfService.generateAndPrintInvoice(
                      reservation: previewRes,
                      property: ConfigService().property,
                      context: context,
                      allowEditInvoiceGuestName: true,
                      onInvoiceGuestNameChanged: (updatedName) {
                        final resolved = (updatedName != null && updatedName.trim().isNotEmpty)
                            ? updatedName.trim()
                            : res.guestName;
                        billGuestController.text = resolved;
                        if (ctx.mounted) {
                          setDialogState(() {});
                        }
                        if (mounted) {
                          setState(() {
                            final idx = _reservations.indexWhere((r) => r.id == res.id);
                            if (idx != -1) {
                              _reservations[idx] = _reservations[idx].copyWith(
                                invoiceGuestName: updatedName,
                                clearInvoiceGuestName:
                                    updatedName == null || updatedName.trim().isEmpty,
                              );
                            }
                          });
                        }
                      },
                      onInvoiceNumberChanged: (updatedNumber) {
                        billNumberController.text = (updatedNumber ?? '').trim();
                        if (ctx.mounted) {
                          setDialogState(() {});
                        }
                        if (mounted) {
                          setState(() {
                            final idx = _reservations.indexWhere((r) => r.id == res.id);
                            if (idx != -1) {
                              _reservations[idx] = _reservations[idx].copyWith(
                                invoiceNumber: updatedNumber,
                                clearInvoiceNumber:
                                    updatedNumber == null || updatedNumber.trim().isEmpty,
                              );
                            }
                          });
                        }
                      },
                    );
                  },
                  icon: const Icon(Icons.picture_as_pdf_outlined, size: 15),
                  label: const Text('Preview Bill', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.textPrimary,
                    side: const BorderSide(color: AppTheme.borderStrong),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                ),
                ElevatedButton(
                  onPressed: (dueNow > 0.01 && !collectionConfirmed)
                      ? null
                      : () async {
                    final effectivePayMethod =
                        (dueNow > 0.01 && collectMethod == 'Pre-Paid')
                            ? 'UPI'
                            : collectMethod;
                    final rawBillName = billGuestController.text.trim();
                    final normalizedBillName =
                        (rawBillName.isEmpty || rawBillName == res.guestName.trim())
                            ? ''
                            : rawBillName;
                    final rawBillNumber = billNumberController.text.trim();
                    Navigator.pop(ctx);
                    final finalChargesList = addedCharges.map((c) {
                      final copy = Map<String, dynamic>.from(c);
                      copy['description'] = (copy['description'] ?? copy['desc'] ?? 'Room / POS Charge').toString();
                      copy['settled'] = true;
                      if (c['settled'] != true) {
                        copy['collectedMethod'] = effectivePayMethod;
                      }
                      copy.remove('desc');
                      return copy;
                    }).toList();
                    final checkoutNotesStr = dueNow > 0.01
                        ? 'Collected ${fmtMoney(dueNow)} via $effectivePayMethod at Check-Out'
                        : 'Settled via $effectivePayMethod at Check-Out';
                    setState(() {
                      final index = _reservations.indexWhere((r) => r.id == res.id);
                      if (index != -1) {
                        _reservations[index] = _reservations[index].copyWith(
                          status: 'CHECKED_OUT',
                          paymentStatus: 'PAID',
                          paidAmount: _reservations[index].totalAmount,
                          additionalCharges: extraCharges,
                          extraCharges: finalChargesList,
                          invoiceGuestName: normalizedBillName.isNotEmpty ? normalizedBillName : null,
                          clearInvoiceGuestName: normalizedBillName.isEmpty,
                          invoiceNumber: rawBillNumber.isNotEmpty ? rawBillNumber : null,
                          clearInvoiceNumber: rawBillNumber.isEmpty,
                          checkoutPaymentMethod: effectivePayMethod,
                          checkoutNotes: checkoutNotesStr,
                        );
                      }
                    });
                    await _api.checkOutGuest(
                      reservationId: res.id,
                      paymentStatus: 'PAID',
                      additionalCharges: extraCharges,
                      extraCharges: finalChargesList,
                      checkoutNotes: checkoutNotesStr,
                      invoiceGuestName: normalizedBillName,
                      invoiceNumber: rawBillNumber,
                      checkoutPaymentMethod: effectivePayMethod,
                    );
                    final actor = _auth.currentUser;
                    await AuditService().logEvent(
                      actor: '${actor.name} (${actor.roleCode})',
                      action: 'GUEST_CHECK_OUT',
                      category: 'CHECKIN',
                      entity: 'Room ${res.roomNumber} • #${res.reservationNumber}',
                      desc: 'Checked out ${res.guestName} from Room ${res.roomNumber} ($effectivePayMethod • Total: ${fmtMoney(total)}).',
                    );
                    if (!ctx.mounted) return;
                    if (mounted) {
                      ScaffoldMessenger.of(ctx).showSnackBar(
                        SnackBar(
                          content: Text('${res.guestName} checked out! Room ${res.roomNumber} marked Dirty • ${dueNow > 0.01 ? 'Collected ${fmtMoney(dueNow)} ($effectivePayMethod)' : 'Total settled: ${fmtMoney(total)} ($effectivePayMethod)'}'),
                          backgroundColor: AppTheme.primaryContainer,
                        ),
                      );
                      _loadData(silent: true);
                    }
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primaryContainer,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    elevation: 0,
                  ),
                  child: Text(
                    dueNow > 0.01
                        ? 'Collect ${fmtMoney(dueNow)} & Check-Out'
                        : 'Confirm Check-Out (${fmtMoney(total)})',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
    } finally {
      descController.dispose();
      amountController.dispose();
      billGuestController.dispose();
      billNumberController.dispose();
    }
  }

  Future<void> _showCancelConfirmationDialog(Reservation res) async {
    final currency = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (cCtx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: Color(0xFFDC2626), size: 22),
            SizedBox(width: 10),
            Text('Cancel Reservation?', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFF0F172A))),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Are you sure you want to cancel this booking for ${res.guestName}?',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF1E293B)),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Booking Ref: #${res.reservationNumber}', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Color(0xFF004AC6))),
                  const SizedBox(height: 4),
                  Text('Room: ${res.roomNumber} • ${res.roomTypeName}', style: const TextStyle(fontSize: 11.5, color: Color(0xFF334155))),
                  Text('Dates: ${res.checkInDate} → ${res.checkOutDate}', style: const TextStyle(fontSize: 11.5, color: Color(0xFF334155))),
                  Text('Total Value: ${currency.format(res.grandTotal)}', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Color(0xFF0F172A))),
                ],
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'If cancelled accidentally, you can revert and restore it anytime from the Cancelled bookings tab.',
              style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(cCtx, false),
            child: const Text('Keep Booking', style: TextStyle(fontWeight: FontWeight.w600, color: Color(0xFF475569))),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(cCtx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            child: const Text('Yes, Cancel Booking', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await _api.cancelReservation(reservationId: res.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Booking #${res.reservationNumber} for ${res.guestName} cancelled. Moved to Cancelled tab.'),
          backgroundColor: const Color(0xFFDC2626),
        ),
      );
      _loadData(silent: true);
    }
  }

  Future<void> _showRevertCancellationDialog(Reservation res) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (rCtx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.restore, color: Color(0xFF004AC6), size: 22),
            SizedBox(width: 10),
            Text('Revert Cancellation?', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFF0F172A))),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Restore booking #${res.reservationNumber} for ${res.guestName} back to active confirmed status?',
              style: const TextStyle(fontSize: 13, color: Color(0xFF334155)),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFF0FDF4),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFBBF7D0)),
              ),
              child: Text(
                'This will move the reservation back to Arrivals for Room ${res.roomNumber} (${res.roomTypeName}).',
                style: const TextStyle(fontSize: 11, color: Color(0xFF166534)),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(rCtx, false),
            child: const Text('Back', style: TextStyle(color: Color(0xFF475569))),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(rCtx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF004AC6),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            child: const Text('Yes, Revert & Restore', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await _api.revertCancellation(reservationId: res.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Booking #${res.reservationNumber} restored! Moved back to Arrivals.'),
          backgroundColor: AppTheme.cleanGreen,
        ),
      );
      _loadData(silent: true);
    }
  }

  Future<void> _showPermanentDeleteDialog(Reservation res) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dCtx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.delete_forever, color: Color(0xFFDC2626), size: 22),
            SizedBox(width: 10),
            Text('Delete Duplicate / Booking?', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFF0F172A))),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Are you sure you want to permanently delete booking #${res.reservationNumber} for ${res.guestName} (Room ${res.roomNumber})?',
              style: const TextStyle(fontSize: 13, color: Color(0xFF334155)),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFFECACA)),
              ),
              child: const Text(
                'This will permanently remove this reservation record from the cloud database. Use this to delete duplicate entries created during network lag or offline sync.',
                style: TextStyle(fontSize: 11.5, color: Color(0xFF991B1B)),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dCtx, false),
            child: const Text('Cancel', style: TextStyle(color: Color(0xFF475569))),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dCtx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            child: const Text('Delete Booking', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await _api.deleteReservation(res.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Booking #${res.reservationNumber} for ${res.guestName} deleted successfully.'),
          backgroundColor: const Color(0xFFDC2626),
        ),
      );
      _loadData(silent: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator(color: AppTheme.primaryContainer));
    }

    final maintenanceCount = _rooms.where((r) => r.status == 'MAINTENANCE').length;
    final occupiedCount = _rooms.where((r) => r.status == 'OCCUPIED').length;
    final totalRooms = _rooms.isNotEmpty ? _rooms.length : 12;
    final assignableRoomsCount = (totalRooms - maintenanceCount).clamp(0, totalRooms);
    final freeRoomsCount = (assignableRoomsCount - occupiedCount).clamp(0, assignableRoomsCount);

    final filtered = _reservations.where((r) {
      final q = _searchQuery.toLowerCase();
      return r.guestName.toLowerCase().contains(q) ||
          r.reservationNumber.toLowerCase().contains(q) ||
          r.roomNumber.toLowerCase().contains(q) ||
          (r.guestPhone ?? '').toLowerCase().contains(q);
    }).toList();

    final arrivals = filtered.where((r) => r.status == 'CONFIRMED').toList();
    final inHouse = filtered.where((r) => r.status == 'CHECKED_IN').toList();
    final departures = filtered.where((r) => r.status == 'CHECKED_OUT').toList();
    final cancelled = filtered.where((r) => r.status == 'CANCELLED').toList();

    final currentList = _activeTab == 'ARRIVALS'
        ? arrivals
        : _activeTab == 'DEPARTURES'
            ? departures
            : _activeTab == 'CANCELLED'
                ? cancelled
                : inHouse;

    // Apply front desk sorting by date/field
    currentList.sort((a, b) {
      switch (_frontDeskSort) {
        case 'DATE_ASC':
          return a.checkInDate.compareTo(b.checkInDate);
        case 'DATE_DESC':
          return b.checkInDate.compareTo(a.checkInDate);
        case 'NAME_ASC':
          return a.guestName.toLowerCase().compareTo(b.guestName.toLowerCase());
        case 'ROOM_ASC':
          final rA = int.tryParse(a.roomNumber) ?? 0;
          final rB = int.tryParse(b.roomNumber) ?? 0;
          return rA.compareTo(rB);
        case 'FOLIO_DESC':
          return b.grandTotal.compareTo(a.grandTotal);
        default:
          return a.checkInDate.compareTo(b.checkInDate);
      }
    });

    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 768;
        return SingleChildScrollView(
          padding: EdgeInsets.symmetric(
            horizontal: isMobile ? 12 : 28,
            vertical: isMobile ? 14 : 24,
          ),
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1280),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 1. Stitch Module Header + Room Availability Pill Card
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.end,
                    spacing: 16,
                    runSpacing: 12,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Row(
                            children: [
                              Text('FRONT DESK MODULE', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppTheme.primary, letterSpacing: 0.7)),
                              Padding(
                                padding: EdgeInsets.symmetric(horizontal: 6),
                                child: Text('/', style: TextStyle(color: AppTheme.outlineVariant, fontWeight: FontWeight.bold)),
                              ),
                              Text('Shift A (Morning)', style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary, fontWeight: FontWeight.w600)),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text('Front Desk Operations', style: TextStyle(fontSize: isMobile ? 21 : 26, fontWeight: FontWeight.w600, color: AppTheme.textPrimary, letterSpacing: -0.5)),
                          const Text('Rapid guest check-in, key issuing, and departure management', style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
                        ],
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        decoration: BoxDecoration(
                          color: AppTheme.surface,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppTheme.border),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.meeting_room, color: AppTheme.primary, size: 20),
                            const SizedBox(width: 8),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('Available Rooms', style: TextStyle(fontSize: 10.5, color: AppTheme.textSecondary)),
                                Text(
                                  '$freeRoomsCount / $assignableRoomsCount Free${maintenanceCount > 0 ? ' ($maintenanceCount Maint.)' : ''}',
                                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppTheme.textPrimary),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),

                  // 2. Prominent Clean Search Bar
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: AppTheme.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppTheme.border),
                    ),
                    child: TextField(
                      onChanged: (v) => setState(() => _searchQuery = v),
                      style: const TextStyle(fontSize: 13, color: AppTheme.textPrimary),
                      decoration: const InputDecoration(
                        fillColor: AppTheme.surface,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        prefixIcon: Icon(Icons.search, color: AppTheme.secondary, size: 20),
                        hintText: 'Search by guest name, phone number, or reservation ID...',
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // 3. Segmented Filter Tabs + Walk-In Button
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: AppTheme.surfaceLow,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          children: [
                            _segmentTab('ARRIVALS', Icons.flight_land, 'Arrivals', arrivals.length),
                            _segmentTab('DEPARTURES', Icons.flight_takeoff, 'Departures', departures.length),
                            _segmentTab('IN_HOUSE', Icons.hotel, 'In-House', inHouse.length),
                            _segmentTab('CANCELLED', Icons.cancel_outlined, 'Cancelled', cancelled.length),
                            _segmentTab('ROOMS', Icons.grid_view, 'All Rooms', _rooms.length),
                          ],
                        ),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (!isMobile) ...[
                            const Text('Active reservations for Today', style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
                            const SizedBox(width: 12),
                          ],
                          PopupMenuButton<String>(
                            tooltip: 'Sort list by Date or Field',
                            onSelected: (val) => setState(() => _frontDeskSort = val),
                            itemBuilder: (_) => [
                              const PopupMenuItem(value: 'DATE_ASC', child: Text('Sort by Check-in Date (Earliest First)')),
                              const PopupMenuItem(value: 'DATE_DESC', child: Text('Sort by Check-in Date (Latest First)')),
                              const PopupMenuItem(value: 'NAME_ASC', child: Text('Sort by Guest Name (A-Z)')),
                              const PopupMenuItem(value: 'ROOM_ASC', child: Text('Sort by Room Number (Ascending)')),
                              const PopupMenuItem(value: 'FOLIO_DESC', child: Text('Sort by Folio Value (High to Low)')),
                            ],
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              margin: const EdgeInsets.only(right: 8),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: AppTheme.borderStrong),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.sort, size: 14, color: AppTheme.primary),
                                  const SizedBox(width: 4),
                                  Text(
                                    _frontDeskSort == 'DATE_ASC'
                                        ? 'Date (Earliest)'
                                        : _frontDeskSort == 'DATE_DESC'
                                            ? 'Date (Latest)'
                                            : _frontDeskSort == 'NAME_ASC'
                                                ? 'Name (A-Z)'
                                                : _frontDeskSort == 'ROOM_ASC'
                                                    ? 'Room #'
                                                    : 'Folio (High-Low)',
                                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppTheme.textPrimary),
                                  ),
                                  const SizedBox(width: 2),
                                  const Icon(Icons.arrow_drop_down, size: 14, color: AppTheme.textSecondary),
                                ],
                              ),
                            ),
                          ),
                          ElevatedButton.icon(
                            onPressed: () {
                              showDialog(
                                context: context,
                                builder: (_) => NewReservationDialog(
                                  onBookingCreated: _loadData,
                                  isWalkIn: true,
                                ),
                              );
                            },
                            icon: const Icon(Icons.add, size: 16, color: Colors.white),
                            label: const Text('Walk-In', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.white)),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppTheme.primary,
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),

                  // 4. Content Area
                  if (_activeTab == 'ROOMS')
                    _buildRoomGrid()
                  else
                    _buildReservationCards(currentList, isMobile: isMobile),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _segmentTab(String id, IconData icon, String label, int count) {
    final active = _activeTab == id;
    return InkWell(
      onTap: () => setState(() => _activeTab = id),
      borderRadius: BorderRadius.circular(9),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: active ? AppTheme.surface : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
          boxShadow: active ? const [BoxShadow(color: Color(0x0D000000), blurRadius: 3, offset: Offset(0, 1))] : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: active ? AppTheme.primary : AppTheme.secondary),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: active ? AppTheme.primary : AppTheme.secondary),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
              decoration: BoxDecoration(
                color: active ? AppTheme.primary.withValues(alpha: 0.1) : AppTheme.surfaceContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                '$count',
                style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: active ? AppTheme.primary : AppTheme.secondary),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReservationCards(List<Reservation> list, {bool isMobile = false}) {
    if (list.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(36),
        width: double.infinity,
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppTheme.border),
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                _activeTab == 'CANCELLED' ? Icons.cancel_outlined : Icons.inbox_outlined,
                size: 28,
                color: AppTheme.textSecondary,
              ),
              const SizedBox(height: 8),
              Text(
                _activeTab == 'CANCELLED'
                    ? 'No Cancelled Bookings.\nAny bookings cancelled will appear here with an option to revert and restore.'
                    : 'No reservations found in this section.',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13, color: AppTheme.textSecondary, height: 1.4),
              ),
            ],
          ),
        ),
      );
    }

    final currency = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);

    return LayoutBuilder(
      builder: (context, constraints) {
        final cardW = constraints.maxWidth;
        final isCompactPhone = cardW < 520 || isMobile;
        final isNarrowOrSplit = cardW < 1020;

        return Column(
          children: list.map((res) {
            final isPaid = res.paymentStatus == 'PAID';
            final isCheckedIn = res.status == 'CHECKED_IN';
            final isCheckedOut = res.status == 'CHECKED_OUT';
            final isCancelled = res.status == 'CANCELLED';

            int nights = 1;
            try {
              final d1 = DateTime.parse(res.checkInDate);
              final d2 = DateTime.parse(res.checkOutDate);
              final d = d2.difference(d1).inDays;
              nights = d > 0 ? d : 1;
            } catch (_) {}

            if (isCompactPhone) {
              return _buildMobileReservationCard(
                res: res,
                isPaid: isPaid,
                isCheckedIn: isCheckedIn,
                isCheckedOut: isCheckedOut,
                isCancelled: isCancelled,
                nights: nights,
                currency: currency,
              );
            }

            final floorText = res.roomNumber.startsWith('2') ? 'FLOOR 2' : 'FLOOR 1';

            if (isNarrowOrSplit) {
              return _buildStackedReservationCard(
                res: res,
                isPaid: isPaid,
                isCheckedIn: isCheckedIn,
                isCheckedOut: isCheckedOut,
                isCancelled: isCancelled,
                nights: nights,
                currency: currency,
                floorText: floorText,
              );
            }

            return _buildWideDesktopReservationCard(
              res: res,
              isPaid: isPaid,
              isCheckedIn: isCheckedIn,
              isCheckedOut: isCheckedOut,
              isCancelled: isCancelled,
              nights: nights,
              currency: currency,
              floorText: floorText,
            );
          }).toList(),
        );
      },
    );
  }

  Widget _buildPaymentStatusBadge(Reservation res, NumberFormat currency, {bool compact = false}) {
    final bool fullyPaid = res.unpaidBalanceTotal <= 0.01;
    final bool isPartialPaid = !fullyPaid && res.effectivePaidTotal > 0.01;
    final bool roomPaidExtrasDue = !fullyPaid && res.isPaid && res.hasUnpaidExtras;

    final Color bgColor = fullyPaid
        ? AppTheme.secondaryContainer.withValues(alpha: 0.65)
        : (isPartialPaid ? const Color(0xFFDBEAFE) : AppTheme.dirtyAmberLight);
    final Color fgColor = fullyPaid
        ? AppTheme.primaryContainer
        : (isPartialPaid ? const Color(0xFF1D4ED8) : AppTheme.tertiary);
    final IconData iconData = fullyPaid
        ? Icons.check_circle
        : (isPartialPaid ? Icons.pie_chart_outline : Icons.pending);

    final String label = fullyPaid
        ? 'Paid (${currency.format(res.grandTotal)})'
        : (roomPaidExtrasDue
            ? 'Room Paid (${currency.format(res.totalAmount)}) • POS Due (${currency.format(res.unpaidBalanceTotal)})'
            : (isPartialPaid
                ? (compact
                    ? 'Partial: Paid ${currency.format(res.effectivePaidTotal)} • Due ${currency.format(res.unpaidBalanceTotal)}'
                    : 'Partial: Paid ${currency.format(res.effectivePaidTotal)} • Due ${currency.format(res.unpaidBalanceTotal)}')
                : (compact
                    ? 'Due (${currency.format(res.unpaidBalanceTotal)})'
                    : 'Due at Desk (${currency.format(res.unpaidBalanceTotal)})')));

    return Container(
      padding: EdgeInsets.symmetric(horizontal: compact ? 7 : 8, vertical: compact ? 2 : 2.5),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(iconData, size: compact ? 11 : 11.5, color: fgColor),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: compact ? 10 : 10.5,
              fontWeight: FontWeight.w700,
              color: fgColor,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStackedReservationCard({
    required Reservation res,
    required bool isPaid,
    required bool isCheckedIn,
    required bool isCheckedOut,
    required bool isCancelled,
    required int nights,
    required NumberFormat currency,
    required String floorText,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _openReservationDetail(res),
        borderRadius: BorderRadius.circular(14),
        child: Container(
          margin: const EdgeInsets.only(bottom: 14),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppTheme.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Top Tier: Room Badge + Guest Details + Status Badges
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: AppTheme.surfaceHigh,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          res.roomNumber,
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.primary),
                        ),
                        Text(
                          floorText,
                          style: const TextStyle(fontSize: 8.5, fontWeight: FontWeight.w600, color: AppTheme.textSecondary, letterSpacing: 0.5),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 14),
                  // Guest Profile Picture Avatar
                  GuestAvatar(
                    photoUrl: res.photoUrl,
                    guestName: res.guestName,
                    size: 42,
                    canEnlarge: true,
                    canEdit: true,
                    onEdit: () => _handleChangePhoto(res),
                    onRemove: () => _handleRemovePhoto(res),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            Text(
                              res.guestName,
                              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.textPrimary),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                              decoration: BoxDecoration(
                                color: AppTheme.secondaryContainer,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.travel_explore, size: 11, color: AppTheme.onSecondaryFixed),
                                  const SizedBox(width: 4),
                                  Text(res.channelName, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: AppTheme.onSecondaryFixed)),
                                ],
                              ),
                            ),
                            if (isCancelled)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFEE2E2),
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(color: const Color(0xFFFCA5A5)),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.cancel_outlined, size: 11, color: Color(0xFFDC2626)),
                                    SizedBox(width: 4),
                                    Text('Cancelled', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Color(0xFFDC2626))),
                                  ],
                                ),
                              )
                            else
                              _buildPaymentStatusBadge(res, currency),
                            if (!isCancelled && res.extraChargesTotal > 0)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: res.hasUnpaidExtras ? const Color(0xFFFFF7ED) : const Color(0xFFECFDF5),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: res.hasUnpaidExtras ? const Color(0xFFFED7AA) : const Color(0xFFA7F3D0),
                                  ),
                                ),
                                child: Text(
                                  '+ ${currency.format(res.extraChargesTotal)} POS${res.hasUnpaidExtras ? ' Due' : ' Paid'}',
                                  style: TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w700,
                                    color: res.hasUnpaidExtras ? const Color(0xFFC2410C) : const Color(0xFF047857),
                                  ),
                                ),
                              ),
                            Text(
                              isCancelled
                                  ? 'Cancelled'
                                  : (isCheckedIn
                                      ? 'Resident In-House'
                                      : (isCheckedOut
                                          ? (res.unpaidBalanceTotal > 0.01
                                              ? 'Checked Out • Balance Due'
                                              : 'Settled & Checked Out')
                                          : 'ETA: Today, ~2:30 PM')),
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: isCancelled ? const Color(0xFFDC2626) : AppTheme.secondary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        Text(
                          [
                            if ((res.guestPhone ?? '').trim().isNotEmpty) res.guestPhone!.trim(),
                            if (res.guestEmail.trim().isNotEmpty) res.guestEmail.trim(),
                            '#${res.reservationNumber}',
                          ].join('  •  '),
                          style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Room ${res.roomNumber} — ${res.roomTypeName}  •  ${res.checkInDate} → ${res.checkOutDate} ($nights ${nights == 1 ? 'Night' : 'Nights'})  •  ${res.adults} ${res.adults == 1 ? 'Adult' : 'Adults'}${res.children > 0 ? ", ${res.children} Child" : ""}',
                          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500, color: AppTheme.textPrimary),
                        ),
                        if (res.invoiceNumber != null &&
                            res.invoiceNumber!.trim().isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text(
                              'Bill No: ${res.invoiceNumber!.trim()}',
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, fontFamily: 'monospace', color: Color(0xFF0369A1)),
                            ),
                          ),
                        if (res.invoiceGuestName != null &&
                            res.invoiceGuestName!.trim().isNotEmpty &&
                            res.invoiceGuestName!.trim() != res.guestName.trim())
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text(
                              'Bill Holder Name: ${res.effectiveInvoiceGuestName}',
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF4F46E5)),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Divider(height: 1, color: AppTheme.border.withValues(alpha: 0.6)),
              const SizedBox(height: 10),

              // Bottom Tier: Responsive Full-Width Actions Bar
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (isCancelled) ...[
                    ElevatedButton.icon(
                      onPressed: () => _showRevertCancellationDialog(res),
                      icon: const Icon(Icons.restore, size: 14, color: Colors.white),
                      label: const Text('Revert Cancellation', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Colors.white)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF004AC6),
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                    if (_auth.canDeleteDuplicate)
                      OutlinedButton.icon(
                        onPressed: () => _showPermanentDeleteDialog(res),
                        icon: const Icon(Icons.delete_forever, size: 14, color: Color(0xFFDC2626)),
                        label: const Text('Delete Permanently', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Color(0xFFDC2626))),
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: Color(0xFFFECACA)),
                          backgroundColor: const Color(0xFFFEF2F2),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                  ]
                  else if (!isCheckedOut)
                    ElevatedButton.icon(
                      onPressed: () => isCheckedIn ? _openFreshCheckOutDialog(res) : _toggleCheckIn(res),
                      icon: Icon(isCheckedIn ? Icons.logout : Icons.key, size: 14, color: Colors.white),
                      label: Text(
                        isCheckedIn ? 'Check Out & Folio' : 'Check In & Issue Key',
                        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Colors.white),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: isCheckedIn ? AppTheme.cleanGreen : AppTheme.primary,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                  OutlinedButton.icon(
                    onPressed: () => _openReservationDetail(res),
                    icon: const Icon(Icons.receipt_long, size: 13, color: AppTheme.primary),
                    label: const Text('View Folio & Details', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppTheme.primary)),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.primary,
                      side: const BorderSide(color: AppTheme.primaryContainer),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _openFreshPdfInvoice(res),
                    icon: const Icon(Icons.picture_as_pdf, size: 13),
                    label: const Text('PDF Tax Invoice', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.textPrimary,
                      side: const BorderSide(color: AppTheme.border),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                  if (!isCancelled && res.unpaidBalanceTotal > 0.01)
                    OutlinedButton.icon(
                      onPressed: () => _openRecordPaymentDialog(res),
                      icon: const Icon(Icons.payments_outlined, size: 13, color: Color(0xFF059669)),
                      label: const Text('Mark Paid / Partial', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF059669))),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF059669),
                        backgroundColor: const Color(0xFFECFDF5),
                        side: const BorderSide(color: Color(0xFFA7F3D0)),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                  if (!isCancelled)
                    OutlinedButton.icon(
                      onPressed: () => _openEditBillGuestNameDialog(res),
                      icon: const Icon(Icons.badge_outlined, size: 13, color: Color(0xFF4F46E5)),
                      label: const Text('Edit Bill Name', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF4F46E5))),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF4F46E5),
                        backgroundColor: const Color(0xFFEEF2FF),
                        side: const BorderSide(color: Color(0xFFC7D2FE)),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                  if (!isCancelled)
                    OutlinedButton.icon(
                      onPressed: () => _openEditBillNumberDialog(res),
                      icon: const Icon(Icons.tag, size: 13, color: Color(0xFF0369A1)),
                      label: const Text('Edit Bill No.', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF0369A1))),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF0369A1),
                        backgroundColor: const Color(0xFFF0F9FF),
                        side: const BorderSide(color: Color(0xFFBAE6FD)),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                  OutlinedButton.icon(
                    onPressed: () => _pickAndUploadIdScan(res),
                    icon: Icon(
                      res.idScanUrl != null ? Icons.verified_user : Icons.upload_file,
                      size: 13,
                      color: res.idScanUrl != null ? AppTheme.cleanGreen : AppTheme.primary,
                    ),
                    label: Text(
                      res.idScanUrl != null ? 'ID Verified' : 'Upload ID Scan',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: res.idScanUrl != null ? AppTheme.cleanGreen : AppTheme.primary,
                      side: BorderSide(color: res.idScanUrl != null ? AppTheme.cleanGreen : AppTheme.border),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                  if (!isCancelled && !isCheckedOut)
                    OutlinedButton.icon(
                      onPressed: () => _showCancelConfirmationDialog(res),
                      icon: const Icon(Icons.cancel_outlined, size: 13, color: Color(0xFFDC2626)),
                      label: const Text('Cancel Booking', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFFDC2626))),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFDC2626),
                        side: const BorderSide(color: Color(0xFFFCA5A5)),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                  if (!isCancelled && _auth.canDeleteDuplicate)
                    OutlinedButton.icon(
                      onPressed: () => _showPermanentDeleteDialog(res),
                      icon: const Icon(Icons.delete_outline, size: 13, color: Color(0xFFDC2626)),
                      label: const Text('Delete Duplicate', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFFDC2626))),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFDC2626),
                        side: const BorderSide(color: Color(0xFFFECACA)),
                        backgroundColor: const Color(0xFFFEF2F2),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWideDesktopReservationCard({
    required Reservation res,
    required bool isPaid,
    required bool isCheckedIn,
    required bool isCheckedOut,
    required bool isCancelled,
    required int nights,
    required NumberFormat currency,
    required String floorText,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _openReservationDetail(res),
        borderRadius: BorderRadius.circular(14),
        child: Container(
          margin: const EdgeInsets.only(bottom: 14),
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppTheme.border),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Stitch Room Badge Box
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: AppTheme.surfaceHigh,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(res.roomNumber, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: AppTheme.primary)),
                    Text(floorText, style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w600, color: AppTheme.textSecondary, letterSpacing: 0.5)),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              // Guest Profile Picture Avatar
              GuestAvatar(
                photoUrl: res.photoUrl,
                guestName: res.guestName,
                size: 46,
                canEnlarge: true,
                canEdit: true,
                onEdit: () => _handleChangePhoto(res),
                onRemove: () => _handleRemovePhoto(res),
              ),
              const SizedBox(width: 14),
              // Guest & Stay Metadata
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        Text(res.guestName, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: AppTheme.textPrimary)),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                          decoration: BoxDecoration(
                            color: AppTheme.secondaryContainer,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.travel_explore, size: 12, color: AppTheme.onSecondaryFixed),
                              const SizedBox(width: 4),
                              Text(res.channelName, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppTheme.onSecondaryFixed)),
                            ],
                          ),
                        ),
                        if (isCancelled)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEE2E2),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: const Color(0xFFFCA5A5)),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.cancel_outlined, size: 12, color: Color(0xFFDC2626)),
                                SizedBox(width: 4),
                                Text(
                                  'Cancelled',
                                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFFDC2626)),
                                ),
                              ],
                            ),
                          )
                        else
                          _buildPaymentStatusBadge(res, currency),
                        if (!isCancelled && res.extraChargesTotal > 0)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFF7ED),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: const Color(0xFFFED7AA)),
                            ),
                            child: Text(
                              '+ ${currency.format(res.extraChargesTotal)} POS${res.hasUnpaidExtras ? ' Due' : ' Paid'}',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: res.hasUnpaidExtras ? const Color(0xFFC2410C) : const Color(0xFF047857),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      [
                        if ((res.guestPhone ?? '').trim().isNotEmpty) res.guestPhone!.trim(),
                        if (res.guestEmail.trim().isNotEmpty) res.guestEmail.trim(),
                        '#${res.reservationNumber}',
                      ].join('  •  '),
                      style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      'Room ${res.roomNumber} — ${res.roomTypeName}  •  ${res.checkInDate} → ${res.checkOutDate} ($nights ${nights == 1 ? 'Night' : 'Nights'})  •  ${res.adults} ${res.adults == 1 ? 'Adult' : 'Adults'}${res.children > 0 ? ", ${res.children} Child" : ""}',
                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500, color: AppTheme.textPrimary),
                    ),
                    if (res.invoiceNumber != null &&
                        res.invoiceNumber!.trim().isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text(
                          'Bill No: ${res.invoiceNumber!.trim()}',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, fontFamily: 'monospace', color: Color(0xFF0369A1)),
                        ),
                      ),
                    if (res.invoiceGuestName != null &&
                        res.invoiceGuestName!.trim().isNotEmpty &&
                        res.invoiceGuestName!.trim() != res.guestName.trim())
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text(
                          'Bill Holder Name: ${res.effectiveInvoiceGuestName}',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF4F46E5)),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 16),

              // Right Action Area (Constrained width so left column is never squished)
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      isCancelled
                          ? 'Cancelled Booking (Can Revert)'
                          : (isCheckedIn ? 'Resident In-House' : (isCheckedOut ? 'Settled & Checked Out' : 'ETA: Today, ~2:30 PM')),
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: isCancelled ? const Color(0xFFDC2626) : AppTheme.secondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (isCancelled) ...[
                      ElevatedButton.icon(
                        onPressed: () => _showRevertCancellationDialog(res),
                        icon: const Icon(Icons.restore, size: 15, color: Colors.white),
                        label: const Text(
                          'Revert Cancellation',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.white),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF004AC6),
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                      if (_auth.canDeleteDuplicate) ...[
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: () => _showPermanentDeleteDialog(res),
                          icon: const Icon(Icons.delete_forever, size: 15, color: Color(0xFFDC2626)),
                          label: const Text(
                            'Delete Permanently',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFFDC2626)),
                          ),
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: Color(0xFFFECACA)),
                            backgroundColor: const Color(0xFFFEF2F2),
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                    ] else if (!isCheckedOut) ...[
                      ElevatedButton.icon(
                        onPressed: () => isCheckedIn ? _openFreshCheckOutDialog(res) : _toggleCheckIn(res),
                        icon: Icon(isCheckedIn ? Icons.logout : Icons.key, size: 15, color: Colors.white),
                        label: Text(
                          isCheckedIn ? 'Check Out & Folio' : 'Check In & Issue Key',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.white),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: isCheckedIn ? AppTheme.cleanGreen : AppTheme.primary,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      alignment: WrapAlignment.end,
                      children: [
                        if (!isCancelled && !isCheckedOut)
                          OutlinedButton.icon(
                            onPressed: () => _showCancelConfirmationDialog(res),
                            icon: const Icon(Icons.cancel_outlined, size: 14, color: Color(0xFFDC2626)),
                            label: const Text('Cancel Booking', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFFDC2626))),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xFFDC2626),
                              side: const BorderSide(color: Color(0xFFFCA5A5)),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            ),
                          ),
                        if (!isCancelled && _auth.canDeleteDuplicate)
                          OutlinedButton.icon(
                            onPressed: () => _showPermanentDeleteDialog(res),
                            icon: const Icon(Icons.delete_outline, size: 14, color: Color(0xFFDC2626)),
                            label: const Text('Delete Duplicate', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFFDC2626))),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xFFDC2626),
                              side: const BorderSide(color: Color(0xFFFECACA)),
                              backgroundColor: const Color(0xFFFEF2F2),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            ),
                          ),
                        OutlinedButton.icon(
                          onPressed: () => _openReservationDetail(res),
                          icon: const Icon(Icons.receipt_long, size: 14, color: AppTheme.primary),
                          label: const Text('View Folio & Details', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppTheme.primary)),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppTheme.primary,
                            side: const BorderSide(color: AppTheme.primaryContainer),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => _openFreshPdfInvoice(res),
                          icon: const Icon(Icons.picture_as_pdf, size: 14),
                          label: const Text('PDF Tax Invoice', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppTheme.textPrimary,
                            side: const BorderSide(color: AppTheme.border),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                        ),
                        if (!isCancelled && res.unpaidBalanceTotal > 0.01)
                          OutlinedButton.icon(
                            onPressed: () => _openRecordPaymentDialog(res),
                            icon: const Icon(Icons.payments_outlined, size: 14, color: Color(0xFF059669)),
                            label: const Text('Mark Paid / Partial', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF059669))),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xFF059669),
                              backgroundColor: const Color(0xFFECFDF5),
                              side: const BorderSide(color: Color(0xFFA7F3D0)),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            ),
                          ),
                        if (!isCancelled)
                          OutlinedButton.icon(
                            onPressed: () => _openEditBillGuestNameDialog(res),
                            icon: const Icon(Icons.badge_outlined, size: 14, color: Color(0xFF4F46E5)),
                            label: const Text('Edit Bill Name', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF4F46E5))),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xFF4F46E5),
                              backgroundColor: const Color(0xFFEEF2FF),
                              side: const BorderSide(color: Color(0xFFC7D2FE)),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            ),
                          ),
                        if (!isCancelled)
                          OutlinedButton.icon(
                            onPressed: () => _openEditBillNumberDialog(res),
                            icon: const Icon(Icons.tag, size: 14, color: Color(0xFF0369A1)),
                            label: const Text('Edit Bill No.', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF0369A1))),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xFF0369A1),
                              backgroundColor: const Color(0xFFF0F9FF),
                              side: const BorderSide(color: Color(0xFFBAE6FD)),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            ),
                          ),
                        OutlinedButton.icon(
                          onPressed: () => _pickAndUploadIdScan(res),
                          icon: Icon(
                            res.idScanUrl != null ? Icons.verified_user : Icons.upload_file,
                            size: 14,
                            color: res.idScanUrl != null ? AppTheme.cleanGreen : AppTheme.primary,
                          ),
                          label: Text(
                            res.idScanUrl != null ? 'ID Verified' : 'Upload ID Scan',
                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: res.idScanUrl != null ? AppTheme.cleanGreen : AppTheme.primary,
                            side: BorderSide(color: res.idScanUrl != null ? AppTheme.cleanGreen : AppTheme.border),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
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
      ),
    );
  }

  Widget _buildMobileReservationCard({
    required Reservation res,
    required bool isPaid,
    required bool isCheckedIn,
    required bool isCheckedOut,
    required bool isCancelled,
    required int nights,
    required NumberFormat currency,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _openReservationDetail(res),
        borderRadius: BorderRadius.circular(14),
        child: Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppTheme.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Top Row: Room Badge + Guest Name + Status Badges
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: AppTheme.surfaceHigh,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          res.roomNumber,
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppTheme.primary),
                        ),
                        Text(
                          res.roomNumber.startsWith('2') ? 'FLR 2' : 'FLR 1',
                          style: const TextStyle(fontSize: 8.5, fontWeight: FontWeight.bold, color: AppTheme.textSecondary, letterSpacing: 0.5),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  // Guest Profile Picture Avatar
                  GuestAvatar(
                    photoUrl: res.photoUrl,
                    guestName: res.guestName,
                    size: 38,
                    canEnlarge: true,
                    canEdit: true,
                    onEdit: () => _handleChangePhoto(res),
                    onRemove: () => _handleRemovePhoto(res),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          res.guestName,
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppTheme.textPrimary),
                        ),
                        const SizedBox(height: 3),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: AppTheme.secondaryContainer,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.travel_explore, size: 11, color: AppTheme.onSecondaryFixed),
                                  const SizedBox(width: 3),
                                  Text(res.channelName, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: AppTheme.onSecondaryFixed)),
                                ],
                              ),
                            ),
                            if (isCancelled)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFEE2E2),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: const Color(0xFFFCA5A5)),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.cancel_outlined, size: 11, color: Color(0xFFDC2626)),
                                    SizedBox(width: 3),
                                    Text(
                                      'Cancelled',
                                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFFDC2626)),
                                    ),
                                  ],
                                ),
                              )
                            else
                              _buildPaymentStatusBadge(res, currency, compact: true),
                            if (!isCancelled && res.extraChargesTotal > 0)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFFF7ED),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  '+ ${currency.format(res.extraChargesTotal)} POS',
                                  style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: Color(0xFFC2410C)),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Stay details info block
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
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
                        Text(
                          '${res.checkInDate} → ${res.checkOutDate}',
                          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: AppTheme.textPrimary),
                        ),
                        Text(
                          '$nights ${nights == 1 ? 'Night' : 'Nights'}',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppTheme.primary),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${res.roomTypeName} • ${res.adults} ${res.adults == 1 ? 'Adult' : 'Adults'}${res.children > 0 ? ", ${res.children} Child" : ""}',
                      style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Ref: #${res.reservationNumber} • ${res.guestPhone ?? "+91 98471 22340"}',
                      style: const TextStyle(fontSize: 10.5, color: AppTheme.textMuted),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // Primary Actions
              if (isCancelled) ...[
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () => _showRevertCancellationDialog(res),
                    icon: const Icon(Icons.restore, size: 15, color: Colors.white),
                    label: const Text('Revert Cancellation & Restore', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF004AC6),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                ),
                if (_auth.canDeleteDuplicate) ...[
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () => _showPermanentDeleteDialog(res),
                      icon: const Icon(Icons.delete_forever, size: 15, color: Color(0xFFDC2626)),
                      label: const Text('Delete Permanently', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFFDC2626))),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: Color(0xFFFECACA)),
                        backgroundColor: const Color(0xFFFEF2F2),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                  ),
                ],
              ]
              else ...[
                if (!isCheckedOut) ...[
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: () => isCheckedIn ? _openFreshCheckOutDialog(res) : _toggleCheckIn(res),
                      icon: Icon(isCheckedIn ? Icons.logout : Icons.key, size: 15, color: Colors.white),
                      label: Text(
                        isCheckedIn ? 'Check Out & Settle Folio' : 'Check In & Issue Key',
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: isCheckedIn ? AppTheme.cleanGreen : AppTheme.primary,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                // Secondary row of actions
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => _openReservationDetail(res),
                      icon: const Icon(Icons.receipt_long, size: 13, color: AppTheme.primary),
                      label: const Text('View Folio', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppTheme.primary)),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.primary,
                        side: const BorderSide(color: AppTheme.primaryContainer),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _openFreshPdfInvoice(res),
                      icon: const Icon(Icons.picture_as_pdf, size: 13),
                      label: const Text('PDF Invoice', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.textPrimary,
                        side: const BorderSide(color: AppTheme.border),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                    if (!isCancelled && res.unpaidBalanceTotal > 0.01)
                      OutlinedButton.icon(
                        onPressed: () => _openRecordPaymentDialog(res),
                        icon: const Icon(Icons.payments_outlined, size: 13, color: Color(0xFF059669)),
                        label: const Text('Mark Paid / Partial', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF059669))),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF059669),
                          backgroundColor: const Color(0xFFECFDF5),
                          side: const BorderSide(color: Color(0xFFA7F3D0)),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                    if (!isCancelled)
                      OutlinedButton.icon(
                        onPressed: () => _openEditBillGuestNameDialog(res),
                        icon: const Icon(Icons.badge_outlined, size: 13, color: Color(0xFF4F46E5)),
                        label: const Text('Edit Bill Name', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF4F46E5))),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF4F46E5),
                          backgroundColor: const Color(0xFFEEF2FF),
                          side: const BorderSide(color: Color(0xFFC7D2FE)),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                    if (!isCancelled)
                      OutlinedButton.icon(
                        onPressed: () => _openEditBillNumberDialog(res),
                        icon: const Icon(Icons.tag, size: 13, color: Color(0xFF0369A1)),
                        label: const Text('Edit Bill No.', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF0369A1))),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF0369A1),
                          backgroundColor: const Color(0xFFF0F9FF),
                          side: const BorderSide(color: Color(0xFFBAE6FD)),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                    OutlinedButton.icon(
                      onPressed: () => _pickAndUploadIdScan(res),
                      icon: Icon(
                        res.idScanUrl != null ? Icons.verified_user : Icons.upload_file,
                        size: 13,
                        color: res.idScanUrl != null ? AppTheme.cleanGreen : AppTheme.primary,
                      ),
                      label: Text(
                        res.idScanUrl != null ? 'ID OK' : 'ID Scan',
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: res.idScanUrl != null ? AppTheme.cleanGreen : AppTheme.primary,
                        side: BorderSide(color: res.idScanUrl != null ? AppTheme.cleanGreen : AppTheme.border),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                    if (!isCancelled && !isCheckedOut)
                      OutlinedButton.icon(
                        onPressed: () => _showCancelConfirmationDialog(res),
                        icon: const Icon(Icons.cancel_outlined, size: 13, color: Color(0xFFDC2626)),
                        label: const Text('Cancel', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFFDC2626))),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFDC2626),
                          side: const BorderSide(color: Color(0xFFFCA5A5)),
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                    if (!isCancelled && _auth.canDeleteDuplicate)
                      OutlinedButton.icon(
                        onPressed: () => _showPermanentDeleteDialog(res),
                        icon: const Icon(Icons.delete_outline, size: 13, color: Color(0xFFDC2626)),
                        label: const Text('Delete Duplicate', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFFDC2626))),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFDC2626),
                          side: const BorderSide(color: Color(0xFFFECACA)),
                          backgroundColor: const Color(0xFFFEF2F2),
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRoomGrid() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth > 1000 ? 4 : (constraints.maxWidth > 680 ? 2 : 1);
        final cardW = (constraints.maxWidth - (16 * (cols - 1))) / cols;
        return Wrap(
          spacing: 16,
          runSpacing: 16,
          children: _rooms.map((room) {
            final isOccupied = room.status == 'OCCUPIED';
            final isClean = room.status == 'CLEAN';
            final isDirty = room.status == 'DIRTY';
            final isMaint = room.status == 'MAINTENANCE' || room.status == 'DISABLED';
            Reservation? activeRoomRes;
            if (isOccupied) {
              activeRoomRes = _reservations.cast<Reservation?>().firstWhere(
                    (r) =>
                        r != null &&
                        r.roomNumber == room.roomNumber &&
                        (r.status == 'CHECKED_IN' || r.status == 'IN_HOUSE'),
                    orElse: () => _reservations.cast<Reservation?>().firstWhere(
                          (r) =>
                              r != null &&
                              r.roomNumber == room.roomNumber &&
                              r.status != 'CANCELLED' &&
                              r.status != 'CHECKED_OUT',
                          orElse: () => null,
                        ),
                  );
            }
            return SizedBox(
              width: cardW,
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppTheme.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: isMaint ? const Color(0xFFFCD34D) : AppTheme.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: AppTheme.surfaceHigh,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(room.roomNumber, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppTheme.primary)),
                              Text('F${room.floor}', style: const TextStyle(fontSize: 9, color: AppTheme.textSecondary)),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: isMaint
                                ? const Color(0xFFFEF3C7)
                                : (isOccupied
                                    ? AppTheme.secondaryContainer
                                    : (isClean ? AppTheme.cleanGreenLight : AppTheme.dirtyAmberLight)),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            isMaint ? 'DISABLED' : room.status,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: isMaint
                                  ? const Color(0xFFB45309)
                                  : (isOccupied
                                      ? AppTheme.onSecondaryContainer
                                      : (isClean ? const Color(0xFF15803D) : AppTheme.tertiary)),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(room.roomTypeName, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppTheme.textPrimary)),
                    Text('₹${room.basePrice.toInt()} / night', style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary)),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: (isMaint || isDirty)
                            ? null
                            : () {
                                if (isOccupied) {
                                  if (activeRoomRes != null) {
                                    _openReservationDetail(activeRoomRes);
                                  } else {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text('No active in-house booking found for Room ${room.roomNumber}. You can update its status in Housekeeping Hub.'),
                                        backgroundColor: AppTheme.dirtyAmber,
                                      ),
                                    );
                                  }
                                  return;
                                }
                                showDialog(
                                  context: context,
                                  builder: (_) => NewReservationDialog(
                                    onBookingCreated: _loadData,
                                    initialRoomNumber: room.roomNumber,
                                    initialRoomType: room.roomTypeName,
                                    isWalkIn: true,
                                  ),
                                );
                              },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: isMaint
                              ? const Color(0xFFF1F5F9)
                              : (isDirty
                                  ? AppTheme.dirtyAmberLight
                                  : (isOccupied ? AppTheme.surfaceContainer : AppTheme.primary)),
                          foregroundColor: isMaint
                              ? const Color(0xFF94A3B8)
                              : (isDirty
                                  ? AppTheme.tertiary
                                  : (isOccupied ? AppTheme.textPrimary : Colors.white)),
                          elevation: 0,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                        child: Text(
                          isMaint
                              ? 'Disabled Room'
                              : (isDirty
                                  ? 'Clean Room First (Dirty)'
                                  : (isOccupied ? 'View Guest Folio' : 'Assign Walk-In')),
                          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }).toList(),
        );
      },
    );
  }
}
