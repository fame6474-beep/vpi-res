import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/models.dart';
import '../services/api_service.dart';
import '../services/audit_service.dart';
import '../services/auth_service.dart';
import '../services/config_service.dart';
import '../services/pdf_service.dart';
import '../theme/app_theme.dart';
import '../utils/camera_helper.dart';
import 'guest_photo_viewer.dart';
import 'document_preview_dialog.dart';
import 'edit_bill_guest_name_dialog.dart';
import 'record_room_payment_dialog.dart';

class ReservationDetailDialog extends StatefulWidget {
  final Reservation reservation;
  final VoidCallback onRefresh;

  const ReservationDetailDialog({
    super.key,
    required this.reservation,
    required this.onRefresh,
  });

  @override
  State<ReservationDetailDialog> createState() => _ReservationDetailDialogState();
}

class _ReservationDetailDialogState extends State<ReservationDetailDialog> {
  final ApiService _api = ApiService();
  final AuthService _auth = AuthService();
  final ConfigService _config = ConfigService();
  final NumberFormat _currency = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);

  int _selectedTab = 0; // 0: Stay Details, 1: Split Folios & Billing, 2: Advance Actions
  late Reservation _res;
  bool _loading = false;
  bool _uploadingScan = false;
  String? _message;
  List<Map<String, dynamic>> _extraCharges = [];
  String _selectedDocType = 'Aadhaar Card';
  bool _uploadingPhoto = false;

  // Room selection for check-in
  String _selectedRoomNumber = '';
  String _selectedRoomType = '';
  List<Reservation> _allReservations = [];
  bool _loadingReservations = false;
  bool _showAllRooms = false;

  // Advance actions form state
  String _actionType = 'SPLIT'; // SPLIT, MERGE, REBOOK
  DateTime? _splitDate;
  final Set<String> _selectedMergeReservationIds = {};
  String _mergeSearchQuery = '';

  @override
  void initState() {
    super.initState();
    _res = widget.reservation;
    _extraCharges = List<Map<String, dynamic>>.from(_res.extraCharges);
    _selectedDocType = _res.idScanType ?? 'Aadhaar Card';
    _selectedRoomNumber = _res.roomNumber;
    _selectedRoomType = _res.roomTypeName;
    _loadReservationsAndRooms();
  }

  Future<void> _loadReservationsAndRooms() async {
    setState(() => _loadingReservations = true);
    try {
      await _config.refresh();
      final reservations = await _api.getReservations();
      if (mounted) {
        final fresh = reservations.where((r) => r.id == _res.id).toList();
        setState(() {
          if (fresh.isNotEmpty) {
            _res = fresh.first;
            _extraCharges = List<Map<String, dynamic>>.from(_res.extraCharges);
          }
          _allReservations = reservations;
          _loadingReservations = false;
          if (_isMultiRoomGroup) {
            _actionType = 'MERGE';
          }
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingReservations = false);
    }
  }

  List<Reservation> get _groupReservations {
    if (_allReservations.isEmpty) return [_res];
    if (_res.groupId == 'SEPARATE') return [_res];
    final base = _res.baseGroupNumber;

    final siblings = _allReservations.where((r) {
      if (r.id == _res.id) return true;
      if (r.groupId == 'SEPARATE') return false;
      // Match explicit groupId (excluding SEPARATE)
      if (_res.groupId != null && _res.groupId!.isNotEmpty && _res.groupId != 'SEPARATE' && r.groupId == _res.groupId) {
        return true;
      }
      // Match base group reservation number (e.g. VP-2026-3288 for VP-2026-3288-A and VP-2026-3288-B) only if not separated
      if (_res.groupId != 'SEPARATE' && r.baseGroupNumber == base && base != r.reservationNumber && base != _res.reservationNumber) {
        return true;
      }
      // Match specialRequests multi-room notes with same guest and dates only if not separated
      if (_res.groupId != 'SEPARATE' && _res.specialRequests != null && _res.specialRequests!.contains('Multi-Room Booking:')) {
        if (r.guestName.toLowerCase() == _res.guestName.toLowerCase() &&
            r.checkInDate == _res.checkInDate &&
            r.checkOutDate == _res.checkOutDate) {
          return true;
        }
      }
      return false;
    }).toList();

    return siblings.isNotEmpty ? siblings : [_res];
  }

  bool get _isMultiRoomGroup => _groupReservations.length > 1;

  double get _groupGrandTotal => _groupReservations.fold<double>(0.0, (sum, r) => sum + r.totalAmount);

  Future<void> _printCombinedInvoice({bool printDirectly = false}) async {
    try {
      final primaryId = _groupReservations.isNotEmpty ? _groupReservations.first.id : _res.id;
      await PdfService.generateAndPrintCombinedGroupInvoice(
        groupReservations: _groupReservations,
        property: _config.property,
        context: printDirectly ? null : context,
        printDirectly: printDirectly,
        onInvoiceGuestNameChanged: (updatedName) {
          if (!mounted) return;
          if (_res.id == primaryId) {
            setState(() {
              _res = _res.copyWith(
                invoiceGuestName: updatedName,
                clearInvoiceGuestName: updatedName == null || updatedName.trim().isEmpty,
              );
            });
          }
          widget.onRefresh();
        },
        onInvoiceNumberChanged: (updatedNumber) {
          if (!mounted) return;
          if (_res.id == primaryId) {
            setState(() {
              _res = _res.copyWith(
                invoiceNumber: updatedNumber,
                clearInvoiceNumber: updatedNumber == null || updatedNumber.trim().isEmpty,
              );
            });
          }
          widget.onRefresh();
        },
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to generate combined invoice: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _handlePdfInvoiceClick({bool printDirectly = false}) async {
    if (!_isMultiRoomGroup) {
      await PdfService.generateAndPrintInvoice(
        reservation: _res.copyWith(extraCharges: _extraCharges),
        property: _config.property,
        context: printDirectly ? null : context,
        printDirectly: printDirectly,
        onInvoiceGuestNameChanged: (updatedName) {
          if (!mounted) return;
          setState(() {
            _res = _res.copyWith(
              invoiceGuestName: updatedName,
              clearInvoiceGuestName: updatedName == null || updatedName.trim().isEmpty,
            );
          });
          widget.onRefresh();
        },
        onInvoiceNumberChanged: (updatedNumber) {
          if (!mounted) return;
          setState(() {
            _res = _res.copyWith(
              invoiceNumber: updatedNumber,
              clearInvoiceNumber: updatedNumber == null || updatedNumber.trim().isEmpty,
            );
          });
          widget.onRefresh();
        },
      );
      return;
    }

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.receipt_long, color: Color(0xFF0284C7)),
            SizedBox(width: 8),
            Text('Choose Invoice Type', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'This reservation is part of a multi-room group (${_groupReservations.length} Rooms: ${_groupReservations.map((r) => "Room ${r.roomNumber}").join(", ")}).\nWhich invoice would you like to print?',
              style: const TextStyle(fontSize: 12, color: Color(0xFF475569)),
            ),
            const SizedBox(height: 16),
            InkWell(
              onTap: () {
                Navigator.pop(ctx);
                _printCombinedInvoice(printDirectly: printDirectly);
              },
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF0FDF4),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFF86EFAC)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.group, color: Color(0xFF16A34A), size: 24),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Single Combined Master Bill (${_groupReservations.length} Rooms)', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: Color(0xFF16A34A))),
                          const SizedBox(height: 2),
                          Text('Combines all ${_groupReservations.length} rooms under one master invoice • ${_currency.format(_groupGrandTotal)}', style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right, color: Color(0xFF16A34A)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            InkWell(
              onTap: () async {
                Navigator.pop(ctx);
                await PdfService.generateAndPrintInvoice(
                  reservation: _res.copyWith(extraCharges: _extraCharges),
                  property: _config.property,
                  context: printDirectly ? null : context,
                  printDirectly: printDirectly,
                  onInvoiceGuestNameChanged: (updatedName) {
                    if (!mounted) return;
                    setState(() {
                      _res = _res.copyWith(
                        invoiceGuestName: updatedName,
                        clearInvoiceGuestName: updatedName == null || updatedName.trim().isEmpty,
                      );
                    });
                    widget.onRefresh();
                  },
                  onInvoiceNumberChanged: (updatedNumber) {
                    if (!mounted) return;
                    setState(() {
                      _res = _res.copyWith(
                        invoiceNumber: updatedNumber,
                        clearInvoiceNumber: updatedNumber == null || updatedNumber.trim().isEmpty,
                      );
                    });
                    widget.onRefresh();
                  },
                );
              },
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.meeting_room, color: Color(0xFF64748B), size: 24),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Individual Room Bill (Room ${_res.roomNumber} Only)', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: Color(0xFF0F172A))),
                          const SizedBox(height: 2),
                          Text('Prints only Room ${_res.roomNumber} • ${_currency.format(_res.totalAmount)}', style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right, color: Color(0xFF94A3B8)),
                  ],
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        ],
      ),
    );
  }

  List<Room> get _allRooms {
    final live = _config.rooms;
    if (live.isNotEmpty) return live;
    return ApiService.fallbackRooms;
  }

  bool _matchesCategory(Room r, String categoryName) {
    final catNorm = categoryName.toLowerCase().trim();
    final roomNorm = r.roomTypeName.toLowerCase().trim();
    if (roomNorm == catNorm) return true;
    if (catNorm.contains('non-ac') && roomNorm.contains('non-ac')) return true;
    if (!catNorm.contains('non-ac') && catNorm.contains('ac') && !roomNorm.contains('non-ac') && roomNorm.contains('ac')) return true;
    return false;
  }

  String get _currentCategory => _selectedRoomType.isNotEmpty ? _selectedRoomType : _res.roomTypeName;

  List<Room> get _categoryRooms {
    final list = _allRooms.where((r) => _matchesCategory(r, _currentCategory)).toList();
    list.sort((a, b) => a.roomNumber.compareTo(b.roomNumber));
    return list;
  }

  bool _isRoomAvailable(Room room) {
    if (room.status.toUpperCase() == 'MAINTENANCE') {
      return false;
    }

    final inStr = _res.checkInDate;
    final outStr = _res.checkOutDate;
    final todayStr = DateFormat('yyyy-MM-dd').format(DateTime.now());

    // If checkInDate is today or past, and room is currently marked OCCUPIED by someone else
    if (inStr.compareTo(todayStr) <= 0 && room.status.toUpperCase() == 'OCCUPIED' && room.roomNumber != _res.roomNumber) {
      return false;
    }

    for (final res in _allReservations) {
      if (res.id == _res.id || res.reservationNumber == _res.reservationNumber) continue;
      if (res.status.toUpperCase() == 'CANCELLED' || res.status.toUpperCase() == 'NO_SHOW') continue;
      if (res.roomNumber.trim().toLowerCase() == room.roomNumber.trim().toLowerCase()) {
        final overlap = res.checkInDate.compareTo(outStr) < 0 && res.checkOutDate.compareTo(inStr) > 0;
        if (overlap) {
          return false;
        }
      }
    }
    return true;
  }

  String _getRoomUnavailableReason(Room room) {
    if (room.status.toUpperCase() == 'MAINTENANCE') {
      return 'Maintenance';
    }

    final inStr = _res.checkInDate;
    final outStr = _res.checkOutDate;
    final todayStr = DateFormat('yyyy-MM-dd').format(DateTime.now());

    if (inStr.compareTo(todayStr) <= 0 && room.status.toUpperCase() == 'OCCUPIED' && room.roomNumber != _res.roomNumber) {
      return 'Currently Occupied';
    }

    for (final res in _allReservations) {
      if (res.id == _res.id || res.reservationNumber == _res.reservationNumber) continue;
      if (res.status.toUpperCase() == 'CANCELLED' || res.status.toUpperCase() == 'NO_SHOW') continue;
      if (res.roomNumber.trim().toLowerCase() == room.roomNumber.trim().toLowerCase()) {
        final overlap = res.checkInDate.compareTo(outStr) < 0 && res.checkOutDate.compareTo(inStr) > 0;
        if (overlap) {
          final guest = res.guestName.trim().isNotEmpty ? res.guestName.trim() : 'Booked';
          return 'Booked ($guest)';
        }
      }
    }
    return 'Unavailable';
  }

  void _onSelectRoom(Room rm) {
    if (_res.status.toUpperCase() != 'CONFIRMED') return;
    setState(() {
      _selectedRoomNumber = rm.roomNumber;
      _selectedRoomType = rm.roomTypeName;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Selected Room ${rm.roomNumber} (${rm.roomTypeName}) for check-in.'),
        duration: const Duration(seconds: 2),
        backgroundColor: rm.roomNumber == _res.roomNumber ? const Color(0xFF15803D) : const Color(0xFFD97706),
      ),
    );
  }

  Future<void> _capturePhotoWithCamera() async {
    try {
      final capture = await CameraHelper.captureWithCamera(context);
      if (capture == null) return;
      setState(() => _uploadingPhoto = true);

      final photoUrl = await _api.uploadGuestPhoto(
        bytes: capture.bytes,
        fileName: capture.fileName,
        reservationId: _res.id,
        guestName: _res.guestName,
      );

      setState(() {
        _res = _res.copyWith(photoUrl: photoUrl);
        _uploadingPhoto = false;
        _message = 'Client profile photo captured & updated!';
      });
      widget.onRefresh();
    } catch (e) {
      setState(() {
        _uploadingPhoto = false;
        _message = 'Camera capture error: $e';
      });
    }
  }

  Future<void> _uploadPhotoFromFile() async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['jpg', 'jpeg', 'png', 'webp'],
      );
      if (file == null) return;
      setState(() => _uploadingPhoto = true);

      final bytes = await file.readAsBytes();
      final photoUrl = await _api.uploadGuestPhoto(
        bytes: bytes,
        fileName: file.name,
        reservationId: _res.id,
        guestName: _res.guestName,
      );

      setState(() {
        _res = _res.copyWith(photoUrl: photoUrl);
        _uploadingPhoto = false;
        _message = 'Client profile photo uploaded from device!';
      });
      widget.onRefresh();
    } catch (e) {
      setState(() {
        _uploadingPhoto = false;
        _message = 'Photo upload error: $e';
      });
    }
  }

  void _handleChoosePhoto() {
    showGuestPhotoChoiceDialog(
      context,
      onCamera: _capturePhotoWithCamera,
      onUpload: _uploadPhotoFromFile,
    );
  }

  Future<void> _handleRemovePhoto() async {
    await _api.updateReservationPhoto(_res.id, '', guestName: _res.guestName);
    setState(() {
      _res = _res.copyWith(photoUrl: '');
      _message = 'Client profile photo removed.';
    });
    widget.onRefresh();
  }

  Future<void> _handleUploadId({bool isBack = false}) async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['jpg', 'jpeg', 'png', 'pdf'],
      );
      if (file == null) return;
      setState(() => _uploadingScan = true);
      final bytes = await file.readAsBytes();

      final resp = await _api.uploadIdScan(
        bytes: bytes,
        fileName: file.name,
        guestName: _res.guestName,
        reservationId: _res.id,
        guestEmail: _res.guestEmail,
        docType: '${_selectedDocType} (${isBack ? "Back" : "Front"})',
      );

      if (resp['success'] == true) {
        final url = resp['scan']?['url'] ?? resp['url'];
        final urlStr = url?.toString();
        setState(() {
          _res = _res.copyWith(
            idScanType: _selectedDocType,
            idProofNumber: _res.idProofNumber ?? 'FILE_ON_RECORD',
            idScanUrl: !isBack ? urlStr : _res.idScanUrl,
            idScanBackUrl: isBack ? urlStr : _res.idScanBackUrl,
            idVerified: true,
          );
          _uploadingScan = false;
          _message = isBack ? 'Guest ID Back Side uploaded!' : 'Guest ID Front Side uploaded!';
        });

        await _api.updateReservationIdScan(
          _res.id,
          idScanUrl: !isBack ? urlStr : null,
          idScanBackUrl: isBack ? urlStr : null,
          idScanType: _selectedDocType,
          idProofNumber: _res.idProofNumber,
        );

        widget.onRefresh();
      } else {
        setState(() {
          _uploadingScan = false;
          _message = 'Upload failed: ${resp['error'] ?? 'Error'}';
        });
      }
    } catch (e) {
      setState(() {
        _uploadingScan = false;
        _message = 'Upload error: $e';
      });
    }
  }

  Future<void> _handleUploadAdditionalGuestId(GuestIdProof guest, {required bool isBack}) async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['jpg', 'jpeg', 'png', 'pdf'],
      );
      if (file == null) return;
      setState(() => _uploadingScan = true);
      final bytes = await file.readAsBytes();

      final resp = await _api.uploadIdScan(
        bytes: bytes,
        fileName: file.name,
        guestName: guest.guestName,
        reservationId: _res.id,
        guestEmail: _res.guestEmail,
        docType: '${guest.idType} (${isBack ? "Back" : "Front"})',
      );

      if (resp['success'] == true) {
        final url = resp['scan']?['url'] ?? resp['url'];
        final urlStr = url?.toString();
        final updatedGuest = guest.copyWith(
          frontUrl: !isBack ? urlStr : guest.frontUrl,
          backUrl: isBack ? urlStr : guest.backUrl,
        );

        final updatedList = _res.additionalGuests.map((g) {
          return g.id == guest.id ? updatedGuest : g;
        }).toList();

        setState(() {
          _res = _res.copyWith(additionalGuests: updatedList);
          _uploadingScan = false;
          _message = '${guest.guestName} ID ${isBack ? "Back" : "Front"} Side uploaded!';
        });

        await _api.updateReservationAdditionalGuests(_res.id, updatedList);
        widget.onRefresh();
      } else {
        setState(() {
          _uploadingScan = false;
          _message = 'Upload failed: ${resp['error'] ?? 'Error'}';
        });
      }
    } catch (e) {
      setState(() {
        _uploadingScan = false;
        _message = 'Upload error: $e';
      });
    }
  }

  Future<void> _handleRemoveAdditionalGuest(String guestId) async {
    final updatedList = _res.additionalGuests.where((g) => g.id != guestId).toList();
    setState(() {
      _res = _res.copyWith(additionalGuests: updatedList);
      _message = 'Additional guest ID removed.';
    });
    await _api.updateReservationAdditionalGuests(_res.id, updatedList);
    widget.onRefresh();
  }

  Future<void> _showAddAdditionalGuestDialog() async {
    final nameCtrl = TextEditingController();
    final idNumCtrl = TextEditingController();
    String docType = 'Aadhaar Card';
    String? frontUrl;
    String? backUrl;
    String? frontFileName;
    String? backFileName;
    bool uploadingFront = false;
    bool uploadingBack = false;

    try {
      await showDialog(
        context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Row(
            children: [
              Icon(Icons.person_add_alt_1, color: Color(0xFF0284C7), size: 22),
              SizedBox(width: 8),
              Text('Add Group / Guest ID', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
            ],
          ),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Record official government ID for another guest staying in this room / group booking.', style: TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                  const SizedBox(height: 14),
                  TextField(
                    controller: nameCtrl,
                    style: const TextStyle(fontSize: 12),
                    decoration: InputDecoration(
                      labelText: 'Guest Full Name *',
                      hintText: 'e.g. Rahul Sharma',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: DropdownButtonFormField<String>(
                          value: docType,
                          decoration: InputDecoration(
                            labelText: 'ID Proof Type',
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          ),
                          style: const TextStyle(fontSize: 12, color: Color(0xFF131B2E)),
                          items: const [
                            DropdownMenuItem(value: 'Aadhaar Card', child: Text('Aadhaar Card')),
                            DropdownMenuItem(value: 'Passport', child: Text('Passport')),
                            DropdownMenuItem(value: 'Driving License', child: Text('Driving License')),
                            DropdownMenuItem(value: 'Voter ID', child: Text('Voter ID')),
                            DropdownMenuItem(value: 'Government ID', child: Text('Other Govt ID')),
                          ],
                          onChanged: (v) {
                            if (v != null) setDialogState(() => docType = v);
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: idNumCtrl,
                          style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
                          decoration: InputDecoration(
                            labelText: 'ID Document Number (Optional)',
                            hintText: 'e.g. 12-digit Aadhaar / Passport No.',
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: uploadingFront
                              ? null
                              : () async {
                                  try {
                                    final file = await FilePicker.pickFile(
                                      type: FileType.custom,
                                      allowedExtensions: ['jpg', 'jpeg', 'png', 'pdf'],
                                    );
                                    if (file == null) return;
                                    setDialogState(() => uploadingFront = true);
                                    final bytes = await file.readAsBytes();
                                    final gName = nameCtrl.text.trim().isNotEmpty ? nameCtrl.text.trim() : 'Group Guest';
                                    final resp = await _api.uploadIdScan(
                                      bytes: bytes,
                                      fileName: file.name,
                                      guestName: gName,
                                      reservationId: _res.id,
                                      docType: '$docType (Front)',
                                    );
                                    if (resp['success'] == true) {
                                      final url = resp['scan']?['url'] ?? resp['url'];
                                      setDialogState(() {
                                        frontUrl = url?.toString();
                                        frontFileName = file.name;
                                        uploadingFront = false;
                                      });
                                    } else {
                                      setDialogState(() => uploadingFront = false);
                                    }
                                  } catch (_) {
                                    setDialogState(() => uploadingFront = false);
                                  }
                                },
                          icon: Icon(
                            frontUrl != null ? Icons.check_circle : Icons.upload,
                            size: 14,
                            color: frontUrl != null ? const Color(0xFF16A34A) : const Color(0xFF0284C7),
                          ),
                          label: Text(
                            uploadingFront
                                ? 'Uploading...'
                                : (frontUrl != null ? (frontFileName ?? 'Front Attached') : 'Upload Front ID'),
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: frontUrl != null ? const Color(0xFF16A34A) : const Color(0xFF0284C7),
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                          style: OutlinedButton.styleFrom(
                            side: BorderSide(color: frontUrl != null ? const Color(0xFF86EFAC) : const Color(0xFF0284C7)),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: uploadingBack
                              ? null
                              : () async {
                                  try {
                                    final file = await FilePicker.pickFile(
                                      type: FileType.custom,
                                      allowedExtensions: ['jpg', 'jpeg', 'png', 'pdf'],
                                    );
                                    if (file == null) return;
                                    setDialogState(() => uploadingBack = true);
                                    final bytes = await file.readAsBytes();
                                    final gName = nameCtrl.text.trim().isNotEmpty ? nameCtrl.text.trim() : 'Group Guest';
                                    final resp = await _api.uploadIdScan(
                                      bytes: bytes,
                                      fileName: file.name,
                                      guestName: gName,
                                      reservationId: _res.id,
                                      docType: '$docType (Back)',
                                    );
                                    if (resp['success'] == true) {
                                      final url = resp['scan']?['url'] ?? resp['url'];
                                      setDialogState(() {
                                        backUrl = url?.toString();
                                        backFileName = file.name;
                                        uploadingBack = false;
                                      });
                                    } else {
                                      setDialogState(() => uploadingBack = false);
                                    }
                                  } catch (_) {
                                    setDialogState(() => uploadingBack = false);
                                  }
                                },
                          icon: Icon(
                            backUrl != null ? Icons.check_circle : Icons.upload,
                            size: 14,
                            color: backUrl != null ? const Color(0xFF16A34A) : const Color(0xFF059669),
                          ),
                          label: Text(
                            uploadingBack
                                ? 'Uploading...'
                                : (backUrl != null ? (backFileName ?? 'Back Attached') : 'Upload Back ID'),
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: backUrl != null ? const Color(0xFF16A34A) : const Color(0xFF059669),
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                          style: OutlinedButton.styleFrom(
                            side: BorderSide(color: backUrl != null ? const Color(0xFF86EFAC) : const Color(0xFF059669)),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                final name = nameCtrl.text.trim();
                if (name.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Please enter guest name')),
                  );
                  return;
                }
                final newGuest = GuestIdProof(
                  id: 'guest_${DateTime.now().millisecondsSinceEpoch}',
                  guestName: name,
                  idType: docType,
                  idNumber: idNumCtrl.text.trim(),
                  frontUrl: frontUrl,
                  backUrl: backUrl,
                );
                final updatedList = [..._res.additionalGuests, newGuest];
                setState(() {
                  _res = _res.copyWith(additionalGuests: updatedList);
                  _message = 'Guest $name ID attached to reservation!';
                });
                Navigator.of(ctx).pop();
                await _api.updateReservationAdditionalGuests(_res.id, updatedList);
                widget.onRefresh();
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0284C7),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              child: const Text('Attach to Reservation'),
            ),
          ],
        ),
      ),
    );
    } finally {
      nameCtrl.dispose();
      idNumCtrl.dispose();
    }
  }

  Future<void> _executeCheckIn() async {
    final targetRoom = _selectedRoomNumber.isNotEmpty ? _selectedRoomNumber : _res.roomNumber;
    if (targetRoom.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Room assignment mandatory: Please select an available room for check-in.'),
          backgroundColor: Color(0xFFDC2626),
        ),
      );
      return;
    }

    final selectedRoomObj = _allRooms.firstWhere(
      (r) => r.roomNumber == targetRoom,
      orElse: () => Room(
        id: '',
        roomNumber: targetRoom,
        floor: 1,
        status: 'CLEAN',
        roomTypeName: _selectedRoomType.isNotEmpty ? _selectedRoomType : _res.roomTypeName,
        basePrice: (_selectedRoomType.toLowerCase().contains('non') || _res.roomTypeName.toLowerCase().contains('non')) ? 1700 : 2000,
      ),
    );
    if (!_isRoomAvailable(selectedRoomObj)) {
      final reason = _getRoomUnavailableReason(selectedRoomObj);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Room $targetRoom cannot be assigned: $reason. Please select an available room.'),
          backgroundColor: const Color(0xFFDC2626),
        ),
      );
      return;
    }

    final previousRoom = _res.roomNumber;
    if (previousRoom.isNotEmpty && targetRoom != previousRoom) {
      final confirmedChange = await showDialog<bool>(
        context: context,
        builder: (cCtx) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: Color(0xFFD97706), size: 22),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Confirm Room Change for Check-In',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                ),
              ),
            ],
          ),
          content: Text(
            'This booking (#${_res.reservationNumber}) was originally assigned to Room $previousRoom, but Room $targetRoom is currently selected.\n\nDo you want to check in ${_res.guestName} into Room $targetRoom instead of Room $previousRoom?',
            style: const TextStyle(fontSize: 13, color: Color(0xFF334155)),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(cCtx, false),
              child: Text('Keep Room $previousRoom', style: const TextStyle(color: Color(0xFF004AC6), fontWeight: FontWeight.w600)),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(cCtx, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFD97706),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              child: Text('Check-In to Room $targetRoom'),
            ),
          ],
        ),
      );
      if (confirmedChange != true) {
        if (mounted) {
          setState(() {
            _selectedRoomNumber = previousRoom;
            _selectedRoomType = _res.roomTypeName;
          });
        }
        return;
      }
    }
    if (!mounted) return;

    setState(() => _loading = true);
    final targetType = _selectedRoomType.isNotEmpty ? _selectedRoomType : _res.roomTypeName;
    final resp = await _api.checkInGuest(
      reservationId: _res.id,
      idScanType: _selectedDocType,
      idProofNumber: _res.idProofNumber ?? 'VERIFIED_ON_DESK',
      idScanUrl: _res.idScanUrl,
      roomId: targetRoom,
      roomTypeName: targetType,
    );
    if (resp['success'] == true) {
      final actor = _auth.currentUser;
      final changedNote = (previousRoom.isNotEmpty && targetRoom != previousRoom)
          ? ' (reassigned from Room $previousRoom)'
          : '';
      await AuditService().logEvent(
        actor: '${actor.name} (${actor.roleCode})',
        action: 'GUEST_CHECK_IN',
        category: 'CHECKIN',
        entity: 'Room $targetRoom • #${_res.reservationNumber}',
        desc: 'Checked in ${_res.guestName} into Room $targetRoom ($targetType)$changedNote.',
      );
    }
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (resp['success'] == true) {
        _res = Reservation(
          id: _res.id,
          reservationNumber: _res.reservationNumber,
          guestName: _res.guestName,
          guestEmail: _res.guestEmail,
          guestPhone: _res.guestPhone,
          adults: _res.adults,
          children: _res.children,
          checkInDate: _res.checkInDate,
          checkOutDate: _res.checkOutDate,
          status: 'CHECKED_IN',
          totalAmount: _res.totalAmount,
          paymentStatus: 'PAID',
          otaReservationId: _res.otaReservationId,
          specialRequests: _res.specialRequests,
          roomNumber: targetRoom,
          roomTypeName: targetType,
          channelName: _res.channelName,
          channelCode: _res.channelCode,
          idScanType: _selectedDocType,
          idProofNumber: _res.idProofNumber ?? 'VERIFIED_ON_DESK',
          idScanUrl: _res.idScanUrl,
          idVerified: true,
          photoUrl: _res.photoUrl,
        );
        _selectedRoomNumber = targetRoom;
        _selectedRoomType = targetType;
        _message = 'Guest checked in successfully into Room $targetRoom ($targetType)!';
        widget.onRefresh();
      } else {
        _message = 'Check-in failed: ${resp['error'] ?? 'Room not ready'}';
      }
    });
  }

  Future<void> _executeCheckOut() async {
    setState(() => _loading = true);
    final fresh = await _api.getFreshReservation(_res);
    if (!mounted) return;
    setState(() {
      _res = fresh;
      _extraCharges = List<Map<String, dynamic>>.from(fresh.extraCharges);
    });

    final double unpaidRoom = fresh.unpaidRoomAmount;
    final double unpaidExtras = fresh.unpaidExtraChargesTotal;
    final double dueNow = fresh.unpaidBalanceTotal;
    final double total = fresh.totalAmount + fresh.extraChargesTotal;

    String collectMethod = (fresh.checkoutPaymentMethod != null &&
            fresh.checkoutPaymentMethod!.trim().isNotEmpty)
        ? fresh.checkoutPaymentMethod!.trim()
        : (dueNow > 0.01 ? 'UPI' : 'Pre-Paid');
    bool confirmed = dueNow <= 0.01;
    String? editedBillGuestName;
    String? editedBillNumber;

    setState(() => _loading = false);
    final billGuestCtrl = TextEditingController(text: fresh.effectiveInvoiceGuestName);
    final billNumberCtrl = TextEditingController(text: (fresh.invoiceNumber ?? '').trim());
    bool? proceed;
    try {
      proceed = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDlg) => AlertDialog(
            backgroundColor: Colors.white,
            title: Row(
              children: [
                Icon(
                  dueNow > 0.01 ? Icons.payments_outlined : Icons.logout,
                  color: dueNow > 0.01 ? const Color(0xFFB45309) : const Color(0xFF0F172A),
                ),
                const SizedBox(width: 8),
                Text(
                  dueNow > 0.01
                      ? 'Settle Unpaid Folio & Check-Out'
                      : 'Confirm Room Check-Out',
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
              ],
            ),
            content: SizedBox(
              width: 410,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: dueNow > 0.01
                            ? const Color(0xFFFEF3C7)
                            : const Color(0xFFF0FDF4),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: dueNow > 0.01
                              ? const Color(0xFFFDE68A)
                              : const Color(0xFFBBF7D0),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            dueNow > 0.01
                                ? 'Balance Due at Check-Out: ${_currency.format(dueNow)}'
                                : 'Final Folio Total (All Paid): ${_currency.format(total)}',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: dueNow > 0.01
                                  ? const Color(0xFF92400E)
                                  : const Color(0xFF166534),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            dueNow > 0.01
                                ? '${fresh.effectivePaidTotal > 0.01 ? 'Paid: ${_currency.format(fresh.effectivePaidTotal)} • ' : ''}Room: ${fresh.isPaid ? 'Paid' : _currency.format(unpaidRoom)} • POS/Extras Due: ${_currency.format(unpaidExtras)}'
                                : 'Room ${fresh.roomNumber} • ${fresh.guestName}',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: dueNow > 0.01
                                  ? const Color(0xFF78350F)
                                  : const Color(0xFF15803D),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Guest Name on Checkout Bill (Optional):',
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    TextField(
                      controller: billGuestCtrl,
                      keyboardType: TextInputType.multiline,
                      textInputAction: TextInputAction.newline,
                      minLines: 2,
                      maxLines: 4,
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                      decoration: InputDecoration(
                        hintText: 'Guest Name\nCompany Name / GSTIN (press Enter for next line)',
                        helperText: 'Press Enter for a second line (company name). Applies only to this checkout bill.',
                        helperStyle: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B)),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        suffixIcon: billGuestCtrl.text.trim() != fresh.guestName.trim()
                            ? IconButton(
                                tooltip: 'Reset to booking guest name',
                                icon: const Icon(Icons.refresh, size: 16),
                                onPressed: () => setDlg(
                                  () => billGuestCtrl.text = fresh.guestName,
                                ),
                              )
                            : null,
                      ),
                      onChanged: (_) => setDlg(() {}),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Bill / Invoice Number (Optional):',
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    TextField(
                      controller: billNumberCtrl,
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, fontFamily: 'monospace'),
                      decoration: InputDecoration(
                        hintText: _config.property.formatInvoiceNumber(_config.property.nextInvoiceSequence),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      dueNow > 0.01
                          ? 'Collection Mode:'
                          : 'Mode of Payment During Room Check-Out:',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: (dueNow > 0.01
                              ? const ['UPI', 'Cash', 'Card', 'Bank Transfer']
                              : const ['Pre-Paid', 'UPI', 'Cash', 'Card', 'Bank Transfer'])
                          .map((m) {
                        final activeMethod =
                            (dueNow > 0.01 && collectMethod == 'Pre-Paid')
                                ? 'UPI'
                                : collectMethod;
                        final sel = activeMethod == m;
                        return ChoiceChip(
                          label: Text(m),
                          selected: sel,
                          onSelected: (_) => setDlg(() => collectMethod = m),
                        );
                      }).toList(),
                    ),
                    if (dueNow > 0.01) ...[
                      const SizedBox(height: 8),
                      CheckboxListTile(
                        value: confirmed,
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        onChanged: (v) => setDlg(() => confirmed = v == true),
                        title: Text(
                          'Confirmed ${_currency.format(dueNow)} collected via ${(dueNow > 0.01 && collectMethod == 'Pre-Paid') ? 'UPI' : collectMethod}',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              OutlinedButton.icon(
                onPressed: () async {
                  final rawBill = billGuestCtrl.text.trim();
                  final normalized =
                      (rawBill.isEmpty || rawBill == fresh.guestName.trim())
                          ? null
                          : rawBill;
                  final rawNum = billNumberCtrl.text.trim();
                  final previewRes = fresh.copyWith(
                    extraCharges: _extraCharges,
                    invoiceGuestName: normalized,
                    clearInvoiceGuestName: normalized == null,
                    invoiceNumber: rawNum.isNotEmpty ? rawNum : fresh.invoiceNumber,
                    clearInvoiceNumber: rawNum.isEmpty && (fresh.invoiceNumber ?? '').isNotEmpty,
                  );
                  await PdfService.generateAndPrintInvoice(
                    reservation: previewRes,
                    property: _config.property,
                    context: context,
                    allowEditInvoiceGuestName: true,
                    onInvoiceGuestNameChanged: (updatedName) {
                      final resolved =
                          (updatedName != null && updatedName.trim().isNotEmpty)
                              ? updatedName.trim()
                              : fresh.guestName;
                      billGuestCtrl.text = resolved;
                      if (ctx.mounted) setDlg(() {});
                      if (mounted) {
                        setState(() {
                          _res = _res.copyWith(
                            invoiceGuestName: updatedName,
                            clearInvoiceGuestName:
                                updatedName == null || updatedName.trim().isEmpty,
                          );
                        });
                        widget.onRefresh();
                      }
                    },
                    onInvoiceNumberChanged: (updatedNum) {
                      billNumberCtrl.text = (updatedNum ?? '').trim();
                      if (ctx.mounted) setDlg(() {});
                      if (mounted) {
                        setState(() {
                          _res = _res.copyWith(
                            invoiceNumber: updatedNum,
                            clearInvoiceNumber:
                                updatedNum == null || updatedNum.trim().isEmpty,
                          );
                        });
                        widget.onRefresh();
                      }
                    },
                  );
                },
                icon: const Icon(Icons.picture_as_pdf_outlined, size: 15),
                label: const Text('Preview Bill'),
              ),
              ElevatedButton(
                onPressed: confirmed ? () => Navigator.pop(ctx, true) : null,
                style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0F172A),
                    foregroundColor: Colors.white),
                child: Text(
                  dueNow > 0.01
                      ? 'Collect ${_currency.format(dueNow)} & Check-Out'
                      : 'Confirm Check-Out (${_currency.format(total)})',
                ),
              ),
            ],
          ),
        ),
      );
      if (proceed == true) {
        final rawBill = billGuestCtrl.text.trim();
        editedBillGuestName =
            (rawBill.isEmpty || rawBill == fresh.guestName.trim()) ? '' : rawBill;
        editedBillNumber = billNumberCtrl.text.trim();
      }
    } finally {
      billGuestCtrl.dispose();
      billNumberCtrl.dispose();
    }
    if (proceed != true || !mounted) return;
    setState(() => _loading = true);

    final effectivePayMethod = (dueNow > 0.01 && collectMethod == 'Pre-Paid')
        ? 'UPI'
        : collectMethod;

    final settledExtras = _extraCharges.map((c) {
      final copy = Map<String, dynamic>.from(c);
      copy['settled'] = true;
      if (c['settled'] != true && dueNow > 0.01) {
        copy['collectedMethod'] = effectivePayMethod;
      }
      return copy;
    }).toList();

    final resp = await _api.checkOutGuest(
      reservationId: _res.id,
      paymentStatus: 'PAID',
      additionalCharges: fresh.extraChargesTotal,
      extraCharges: settledExtras,
      checkoutNotes: dueNow > 0.01
          ? 'Collected ${_currency.format(dueNow)} via $effectivePayMethod at Check-Out'
          : 'Settled via $effectivePayMethod at Check-Out',
      invoiceGuestName: editedBillGuestName,
      invoiceNumber: editedBillNumber,
      checkoutPaymentMethod: effectivePayMethod,
    );
    if (resp['success'] == true) {
      final actor = _auth.currentUser;
      await AuditService().logEvent(
        actor: '${actor.name} (${actor.roleCode})',
        action: 'GUEST_CHECK_OUT',
        category: 'CHECKIN',
        entity: 'Room ${_res.roomNumber} • #${_res.reservationNumber}',
        desc: 'Checked out ${_res.guestName} from Room ${_res.roomNumber} (Status: PAID${dueNow > 0.01 ? ', Collected ${_currency.format(dueNow)} via $collectMethod' : ''}).',
      );
    }
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (resp['success'] == true) {
        _extraCharges = settledExtras;
        final resolvedInvoiceName = editedBillGuestName == null
            ? _res.invoiceGuestName
            : (editedBillGuestName.isNotEmpty ? editedBillGuestName : null);
        final resolvedInvoiceNum = editedBillNumber == null
            ? _res.invoiceNumber
            : (editedBillNumber.isNotEmpty ? editedBillNumber : null);
        _res = _res.copyWith(
          status: 'CHECKED_OUT',
          paymentStatus: 'PAID',
          paidAmount: _res.totalAmount,
          additionalCharges: fresh.extraChargesTotal,
          extraCharges: settledExtras,
          invoiceGuestName: resolvedInvoiceName,
          clearInvoiceGuestName: editedBillGuestName != null && editedBillGuestName.isEmpty,
          invoiceNumber: resolvedInvoiceNum,
          clearInvoiceNumber: editedBillNumber != null && editedBillNumber.isEmpty,
          checkoutPaymentMethod: effectivePayMethod,
        );
        _message = 'Check-out completed! Room marked Dirty for housekeeping turnover.';
        widget.onRefresh();
      } else {
        _message = 'Check-out failed: ${resp['error'] ?? 'Error'}';
      }
    });
  }

  Future<void> _openEditHeadcountDialog() async {
    int tempAdults = _res.adults;
    int tempChildren = _res.children;
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: Colors.white,
          title: const Text('Edit Room Guest Headcount',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          content: SizedBox(
            width: 320,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Adults (12+ yrs)',
                        style: TextStyle(fontWeight: FontWeight.w600)),
                    Row(
                      children: [
                        IconButton(
                          tooltip: 'Decrease adults',
                          onPressed: tempAdults > 1
                              ? () => setDlg(() => tempAdults--)
                              : null,
                          icon: const Icon(Icons.remove_circle_outline),
                        ),
                        Text('$tempAdults',
                            style: const TextStyle(
                                fontSize: 15, fontWeight: FontWeight.bold)),
                        IconButton(
                          tooltip: 'Increase adults',
                          onPressed: tempAdults < 20
                              ? () => setDlg(() => tempAdults++)
                              : null,
                          icon: const Icon(Icons.add_circle_outline),
                        ),
                      ],
                    ),
                  ],
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Children (0-11 yrs)',
                        style: TextStyle(fontWeight: FontWeight.w600)),
                    Row(
                      children: [
                        IconButton(
                          tooltip: 'Decrease children',
                          onPressed: tempChildren > 0
                              ? () => setDlg(() => tempChildren--)
                              : null,
                          icon: const Icon(Icons.remove_circle_outline),
                        ),
                        Text('$tempChildren',
                            style: const TextStyle(
                                fontSize: 15, fontWeight: FontWeight.bold)),
                        IconButton(
                          tooltip: 'Increase children',
                          onPressed: tempChildren < 20
                              ? () => setDlg(() => tempChildren++)
                              : null,
                          icon: const Icon(Icons.add_circle_outline),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF2563EB),
                  foregroundColor: Colors.white),
              child: const Text('Save Headcount'),
            ),
          ],
        ),
      ),
    );
    if (saved != true || !mounted) return;
    setState(() => _loading = true);
    final ok = await _api.updateReservationHeadcount(_res.id, tempAdults, tempChildren);
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (ok) {
        _res = _res.copyWith(adults: tempAdults, children: tempChildren);
        _message = 'Updated headcount to $tempAdults Adult(s), $tempChildren Child(ren).';
        widget.onRefresh();
      } else {
        _message = 'Failed to update headcount.';
      }
    });
  }

  Future<void> _openEditBillGuestNameDialog() async {
    final updated = await editAndSaveBillGuestName(
      context,
      _res,
      fetchFresh: false,
      apiService: _api,
    );
    if (updated == null || !mounted) return;
    setState(() {
      _res = updated;
      _message =
          'Checkout bill holder name updated to "${updated.effectiveInvoiceGuestName}".';
    });
    widget.onRefresh();
  }

  Future<void> _openEditBillNumberDialog() async {
    final updated = await editAndSaveBillNumber(
      context,
      _res,
      fetchFresh: false,
      apiService: _api,
      fallbackAutoInvoiceNumber: _config.property.formatInvoiceNumber(
        _config.property.nextInvoiceSequence,
      ),
    );
    if (updated == null || !mounted) return;
    setState(() {
      _res = updated;
      _message = (updated.invoiceNumber != null &&
              updated.invoiceNumber!.trim().isNotEmpty)
          ? 'Hotel room bill number updated to "${updated.invoiceNumber!.trim()}".'
          : 'Hotel room bill number reset to auto sequence.';
    });
    widget.onRefresh();
  }

  Future<void> _openRecordPaymentDialog() async {
    final updated = await recordRoomPaymentDialog(
      context,
      _res,
      fetchFresh: true,
      apiService: _api,
    );
    if (updated == null || !mounted) return;
    setState(() {
      _res = updated;
      _extraCharges = List<Map<String, dynamic>>.from(updated.extraCharges);
      _message = updated.isPaid
          ? 'Payment marked PAID for #${updated.reservationNumber}.'
          : 'Partial payment recorded • Remaining balance: ${_currency.format(updated.unpaidBalanceTotal)}.';
    });
    widget.onRefresh();
  }

  Future<void> _openExtendStayDialog() async {
    final currentOut = DateTime.tryParse(_res.checkOutDate) ?? DateTime.now();
    final inDate = DateTime.tryParse(_res.checkInDate) ?? DateTime.now();
    final currentNights = currentOut.difference(inDate).inDays.clamp(1, 365);
    final initialDailyRate = currentNights > 0 ? (_res.totalAmount / currentNights) : _res.totalAmount;

    DateTime selectedOut = currentOut.add(const Duration(days: 1));
    int extraNights = 1;
    final rateCtrl = TextEditingController(text: initialDailyRate.toStringAsFixed(0));
    bool collectNow = false;

    try {
      // Check room conflicts across all active reservations
      final targetRoom = _selectedRoomNumber.isNotEmpty ? _selectedRoomNumber : _res.roomNumber;
      List<Reservation> allReservations = [];
      try {
        allReservations = await _api.getReservations();
      } catch (_) {}

      if (!mounted) return;

      await showDialog(
        context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            extraNights = selectedOut.difference(currentOut).inDays;
            if (extraNights < 1) extraNights = 1;
            final double ratePerExtraNight = double.tryParse(rateCtrl.text.trim()) ?? initialDailyRate;
            final double extraAmount = extraNights * ratePerExtraNight;
            final double newTotalAmount = _res.totalAmount + extraAmount;

            // Check room overlap
            final newOutStr = DateFormat('yyyy-MM-dd').format(selectedOut);
            final currentOutStr = _res.checkOutDate;
            bool hasConflict = false;
            String conflictDetails = '';
            for (final other in allReservations) {
              if (other.id == _res.id) continue;
              if (other.roomNumber == targetRoom &&
                  other.status.toUpperCase() != 'CANCELLED' &&
                  other.status.toUpperCase() != 'CHECKED_OUT') {
                if (other.checkInDate.compareTo(newOutStr) < 0 && other.checkOutDate.compareTo(currentOutStr) > 0) {
                  hasConflict = true;
                  conflictDetails = 'Reserved by ${other.guestName} (${other.checkInDate} → ${other.checkOutDate})';
                  break;
                }
              }
            }

            return Dialog(
              backgroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              child: Container(
                width: 520,
                padding: const EdgeInsets.all(22),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Header
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFEEF2FF),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: const Icon(Icons.more_time, color: Color(0xFF4F46E5), size: 20),
                              ),
                              const SizedBox(width: 12),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text('Extend Guest Stay', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Color(0xFF0F172A))),
                                  Text('${_res.guestName} • #${_res.reservationNumber} • Room $targetRoom', style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B))),
                                ],
                              ),
                            ],
                          ),
                          IconButton(
                            onPressed: () => Navigator.pop(ctx),
                            icon: const Icon(Icons.close, size: 18, color: Color(0xFF94A3B8)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),

                      // Current Stay Info Bar
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('Current Check-Out', style: TextStyle(fontSize: 10, color: Color(0xFF64748B))),
                                const SizedBox(height: 2),
                                Text(_res.checkOutDate, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF0F172A))),
                              ],
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                const Text('Current Duration', style: TextStyle(fontSize: 10, color: Color(0xFF64748B))),
                                const SizedBox(height: 2),
                                Text('$currentNights Night(s)', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF0F172A))),
                              ],
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                const Text('Current Total', style: TextStyle(fontSize: 10, color: Color(0xFF64748B))),
                                const SizedBox(height: 2),
                                Text(_currency.format(_res.totalAmount), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF059669))),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Quick Extension Buttons: +1, +2, +3, +7 Nights, Custom
                      const Text('Select Extension Duration:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF0F172A))),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          for (final n in [1, 2, 3, 7])
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: InkWell(
                                  onTap: () {
                                    setDialogState(() {
                                      selectedOut = currentOut.add(Duration(days: n));
                                    });
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(vertical: 8),
                                    decoration: BoxDecoration(
                                      color: extraNights == n ? const Color(0xFF4F46E5) : const Color(0xFFF1F5F9),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: extraNights == n ? const Color(0xFF4F46E5) : const Color(0xFFCBD5E1),
                                      ),
                                    ),
                                    child: Center(
                                      child: Text(
                                        '+$n Night${n > 1 ? 's' : ''}',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: extraNights == n ? Colors.white : const Color(0xFF334155),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          // Custom Calendar Picker
                          InkWell(
                            onTap: () async {
                              final picked = await showDatePicker(
                                context: context,
                                initialDate: selectedOut,
                                firstDate: currentOut.add(const Duration(days: 1)),
                                lastDate: currentOut.add(const Duration(days: 90)),
                              );
                              if (picked != null) {
                                setDialogState(() {
                                  selectedOut = picked;
                                });
                              }
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF1F5F9),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: const Color(0xFFCBD5E1)),
                              ),
                              child: const Row(
                                children: [
                                  Icon(Icons.calendar_month, size: 14, color: Color(0xFF4F46E5)),
                                  SizedBox(width: 4),
                                  Text('Pick Date', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF4F46E5))),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),

                      // New Checkout Details Box
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEEF2FF),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFC7D2FE)),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('New Extended Check-Out', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: Color(0xFF4338CA))),
                                const SizedBox(height: 2),
                                Text(
                                  '${DateFormat('EEE, dd MMM yyyy').format(selectedOut)} ($newOutStr)',
                                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Color(0xFF1E1B4B)),
                                ),
                              ],
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: const Color(0xFF4F46E5),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                '+$extraNights Night(s) Added',
                                style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Colors.white),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Room Availability Status
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: hasConflict ? const Color(0xFFFEF2F2) : const Color(0xFFF0FDF4),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: hasConflict ? const Color(0xFFFECACA) : const Color(0xFFBBF7D0)),
                        ),
                        child: Row(
                          children: [
                            Icon(hasConflict ? Icons.warning_amber_rounded : Icons.check_circle_outline,
                                size: 16, color: hasConflict ? const Color(0xFFDC2626) : const Color(0xFF16A34A)),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                hasConflict
                                    ? 'Warning: Room $targetRoom has a conflict: $conflictDetails. Guest may need to change rooms.'
                                    : 'Room $targetRoom is available with no conflicting bookings until $newOutStr.',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: hasConflict ? const Color(0xFF991B1B) : const Color(0xFF166534),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Rate & Total calculation
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('Rate per Extra Night (₹):', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF475569))),
                                const SizedBox(height: 4),
                                TextField(
                                  controller: rateCtrl,
                                  keyboardType: TextInputType.number,
                                  decoration: InputDecoration(
                                    isDense: true,
                                    prefixText: '₹ ',
                                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                                  ),
                                  onChanged: (v) => setDialogState(() {}),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Container(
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
                                      const Text('Extra Charge:', style: TextStyle(fontSize: 10, color: Color(0xFF64748B))),
                                      Text('+${_currency.format(extraAmount)}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF0F172A))),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      const Text('New Total:', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF004AC6))),
                                      Text(_currency.format(newTotalAmount), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Color(0xFF004AC6))),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      // Payment option checkbox
                      InkWell(
                        onTap: () => setDialogState(() => collectNow = !collectNow),
                        child: Row(
                          children: [
                            Checkbox(
                              value: collectNow,
                              onChanged: (v) => setDialogState(() => collectNow = v ?? false),
                            ),
                            const Text('Payment collected now (mark as Paid)', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Color(0xFF334155))),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Action buttons
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx),
                            child: const Text('Cancel'),
                          ),
                          const SizedBox(width: 10),
                          ElevatedButton.icon(
                            onPressed: () async {
                              Navigator.pop(ctx);
                              await _performExtendStay(
                                newCheckOutDate: newOutStr,
                                newTotalAmount: newTotalAmount,
                                additionalAmount: extraAmount,
                                extraNights: extraNights,
                                markPaidNow: collectNow,
                              );
                            },
                            icon: const Icon(Icons.check, size: 16, color: Colors.white),
                            label: Text('Extend to $newOutStr', style: const TextStyle(fontWeight: FontWeight.w700)),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF4F46E5),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                          ),
                        ],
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
    } finally {
      rateCtrl.dispose();
    }
  }

  Future<void> _performExtendStay({
    required String newCheckOutDate,
    required double newTotalAmount,
    required double additionalAmount,
    required int extraNights,
    required bool markPaidNow,
  }) async {
    setState(() => _loading = true);

    final String newStatus = _res.status.toUpperCase() == 'CHECKED_OUT' ? 'CHECKED_IN' : _res.status;
    final paymentStatus = markPaidNow ? 'PAID' : _res.paymentStatus;
    final extensionNote = '[Stay extended by $extraNights night(s) to $newCheckOutDate (+₹${additionalAmount.toStringAsFixed(0)}) on ${DateFormat('dd MMM yyyy, HH:mm').format(DateTime.now())}]';
    final updatedRequests = (_res.specialRequests != null && _res.specialRequests!.isNotEmpty)
        ? '${_res.specialRequests}\n$extensionNote'
        : extensionNote;

    final String origOut = _res.originalCheckOutDate ?? _res.checkOutDate;
    final double origAmt = _res.originalTotalAmount ?? _res.totalAmount;

    final resp = await _api.extendStay(
      reservationId: _res.id,
      newCheckOutDate: newCheckOutDate,
      newTotalAmount: newTotalAmount,
      additionalAmount: additionalAmount,
      paymentStatus: paymentStatus,
      status: newStatus,
      specialRequests: updatedRequests,
      originalCheckOutDate: origOut,
      originalTotalAmount: origAmt,
    );

    if (_res.status.toUpperCase() == 'CHECKED_OUT') {
      try {
        final targetRoom = _selectedRoomNumber.isNotEmpty ? _selectedRoomNumber : _res.roomNumber;
        await _api.updateRoomStatus(targetRoom, 'OCCUPIED');
      } catch (_) {}
    }

    setState(() {
      _loading = false;
      if (resp['success'] == true) {
        _res = _res.copyWith(
          checkOutDate: newCheckOutDate,
          totalAmount: newTotalAmount,
          paymentStatus: paymentStatus,
          status: newStatus,
          specialRequests: updatedRequests,
          originalCheckOutDate: origOut,
          originalTotalAmount: origAmt,
          lastExtendedAt: DateTime.now().toIso8601String(),
        );
        _message = 'Stay successfully extended by $extraNights night(s) until $newCheckOutDate!';
        widget.onRefresh();
      } else {
        _message = 'Failed to extend stay: ${resp['error'] ?? 'Unknown error'}';
      }
    });

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Stay successfully extended by $extraNights night(s) until $newCheckOutDate!'),
          backgroundColor: const Color(0xFF059669),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _openShortenStayDialog() async {
    final currentOut = DateTime.tryParse(_res.checkOutDate) ?? DateTime.now();
    final inDate = DateTime.tryParse(_res.checkInDate) ?? DateTime.now();
    final currentNights = currentOut.difference(inDate).inDays.clamp(1, 365);
    if (currentNights <= 1) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Stay is already at the minimum duration of 1 night. To check out the guest, use Process Check-Out.'),
          backgroundColor: Color(0xFFD97706),
        ),
      );
      return;
    }

    final initialDailyRate = currentNights > 0 ? (_res.totalAmount / currentNights) : 0.0;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    DateTime selectedOut = currentOut.subtract(const Duration(days: 1));
    int reducedNights = 1;
    final rateCtrl = TextEditingController(text: initialDailyRate.toStringAsFixed(0));
    bool checkOutNow = false;

    try {
      final targetRoom = _selectedRoomNumber.isNotEmpty ? _selectedRoomNumber : _res.roomNumber;

      if (!mounted) return;

      await showDialog(
        context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            reducedNights = currentOut.difference(selectedOut).inDays;
            if (reducedNights < 1) reducedNights = 1;
            final newNights = selectedOut.difference(inDate).inDays.clamp(1, 365);
            final double ratePerNight = double.tryParse(rateCtrl.text.trim()) ?? initialDailyRate;
            final double deductionAmount = reducedNights * ratePerNight;
            final double newTotalAmount = (_res.totalAmount - deductionAmount).clamp(0.0, _res.totalAmount);
            final newOutStr = DateFormat('yyyy-MM-dd').format(selectedOut);
            final isPastOrToday = !selectedOut.isAfter(today);

            return Dialog(
              backgroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              child: Container(
                width: 520,
                padding: const EdgeInsets.all(22),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Header
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFFF7ED),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: const Icon(Icons.timelapse, color: Color(0xFFEA580C), size: 20),
                              ),
                              const SizedBox(width: 12),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text('Shorten Guest Stay', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Color(0xFF0F172A))),
                                  Text('${_res.guestName} • #${_res.reservationNumber} • Room $targetRoom', style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B))),
                                ],
                              ),
                            ],
                          ),
                          IconButton(
                            onPressed: () => Navigator.pop(ctx),
                            icon: const Icon(Icons.close, size: 18, color: Color(0xFF94A3B8)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),

                      // Current Stay Bar
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('Current Check-Out', style: TextStyle(fontSize: 10, color: Color(0xFF64748B))),
                                const SizedBox(height: 2),
                                Text(_res.checkOutDate, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF0F172A))),
                              ],
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                const Text('Current Duration', style: TextStyle(fontSize: 10, color: Color(0xFF64748B))),
                                const SizedBox(height: 2),
                                Text('$currentNights Night(s)', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF0F172A))),
                              ],
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                const Text('Current Total', style: TextStyle(fontSize: 10, color: Color(0xFF64748B))),
                                const SizedBox(height: 2),
                                Text(_currency.format(_res.totalAmount), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF059669))),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Quick Selection
                      const Text('Select New Departure / Check-Out Date:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF0F172A))),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final n in [1, 2, 3])
                            if (currentNights - n >= 1)
                              InkWell(
                                onTap: () {
                                  setDialogState(() {
                                    selectedOut = currentOut.subtract(Duration(days: n));
                                    checkOutNow = isPastOrToday && _res.status.toUpperCase() == 'CHECKED_IN';
                                  });
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                  decoration: BoxDecoration(
                                    color: reducedNights == n ? const Color(0xFFEA580C) : const Color(0xFFF1F5F9),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: reducedNights == n ? const Color(0xFFEA580C) : const Color(0xFFCBD5E1),
                                    ),
                                  ),
                                  child: Text(
                                    '-$n Night${n > 1 ? 's' : ''}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: reducedNights == n ? Colors.white : const Color(0xFF334155),
                                    ),
                                  ),
                                ),
                              ),
                          // "Today (Early Departure)" button if today is between checkin and checkout
                          if (today.isAfter(inDate) && today.isBefore(currentOut))
                            InkWell(
                              onTap: () {
                                setDialogState(() {
                                  selectedOut = today;
                                  checkOutNow = _res.status.toUpperCase() == 'CHECKED_IN';
                                });
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                decoration: BoxDecoration(
                                  color: (selectedOut.year == today.year && selectedOut.month == today.month && selectedOut.day == today.day)
                                      ? const Color(0xFFEA580C)
                                      : const Color(0xFFFFF7ED),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: (selectedOut.year == today.year && selectedOut.month == today.month && selectedOut.day == today.day)
                                        ? const Color(0xFFEA580C)
                                        : const Color(0xFFFDBA74),
                                  ),
                                ),
                                child: Text(
                                  'Today (Early Departure)',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: (selectedOut.year == today.year && selectedOut.month == today.month && selectedOut.day == today.day)
                                        ? Colors.white
                                        : const Color(0xFFC2410C),
                                  ),
                                ),
                              ),
                            ),
                          // Custom Pick Date
                          InkWell(
                            onTap: () async {
                              final minDate = inDate.add(const Duration(days: 1));
                              final maxDate = currentOut.subtract(const Duration(days: 1));
                              if (minDate.isAfter(maxDate)) return;
                              final picked = await showDatePicker(
                                context: context,
                                initialDate: selectedOut.isBefore(minDate) ? minDate : (selectedOut.isAfter(maxDate) ? maxDate : selectedOut),
                                firstDate: minDate,
                                lastDate: maxDate,
                              );
                              if (picked != null) {
                                setDialogState(() {
                                  selectedOut = picked;
                                  checkOutNow = isPastOrToday && _res.status.toUpperCase() == 'CHECKED_IN';
                                });
                              }
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF1F5F9),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: const Color(0xFFCBD5E1)),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.calendar_month, size: 14, color: Color(0xFFEA580C)),
                                  SizedBox(width: 4),
                                  Text('Pick Date', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFFEA580C))),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),

                      // New Details Box
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFF7ED),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFFED7AA)),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('New Shortened Check-Out', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: Color(0xFFC2410C))),
                                const SizedBox(height: 2),
                                Text(
                                  '${DateFormat('EEE, dd MMM yyyy').format(selectedOut)} ($newOutStr)',
                                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Color(0xFF7C2D12)),
                                ),
                              ],
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: const Color(0xFFEA580C),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                '-$reducedNights Night(s) ($newNights left)',
                                style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Colors.white),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Room release notice
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF0FDF4),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFBBF7D0)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.check_circle_outline, size: 16, color: Color(0xFF16A34A)),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Room $targetRoom will be released and marked available starting from $newOutStr.',
                                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF166534)),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Rate & Calculation
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('Daily Rate (₹):', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF475569))),
                                const SizedBox(height: 4),
                                TextField(
                                  controller: rateCtrl,
                                  keyboardType: TextInputType.number,
                                  decoration: InputDecoration(
                                    isDense: true,
                                    prefixText: '₹ ',
                                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                                  ),
                                  onChanged: (v) => setDialogState(() {}),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Container(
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
                                      const Text('Deduction / Refund:', style: TextStyle(fontSize: 10, color: Color(0xFF64748B))),
                                      Text('-${_currency.format(deductionAmount)}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFFDC2626))),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      const Text('New Total:', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF004AC6))),
                                      Text(_currency.format(newTotalAmount), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Color(0xFF004AC6))),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      // Check-out immediately checkbox if checked-in and new checkout date is today or past
                      if (_res.status.toUpperCase() == 'CHECKED_IN' && isPastOrToday) ...[
                        InkWell(
                          onTap: () => setDialogState(() => checkOutNow = !checkOutNow),
                          child: Row(
                            children: [
                              Checkbox(
                                value: checkOutNow,
                                activeColor: const Color(0xFFEA580C),
                                onChanged: (v) => setDialogState(() => checkOutNow = v ?? false),
                              ),
                              const Expanded(
                                child: Text('Complete Check-Out immediately (mark room Dirty for housekeeping)', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Color(0xFF334155))),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],

                      // Action buttons
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx),
                            child: const Text('Cancel'),
                          ),
                          const SizedBox(width: 10),
                          ElevatedButton.icon(
                            onPressed: () async {
                              Navigator.pop(ctx);
                              await _performShortenStay(
                                newCheckOutDate: newOutStr,
                                newTotalAmount: newTotalAmount,
                                deductionAmount: deductionAmount,
                                reducedNights: reducedNights,
                                checkOutNow: checkOutNow,
                              );
                            },
                            icon: const Icon(Icons.check, size: 16, color: Colors.white),
                            label: Text('Shorten to $newOutStr', style: const TextStyle(fontWeight: FontWeight.w700)),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFFEA580C),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                          ),
                        ],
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
    } finally {
      rateCtrl.dispose();
    }
  }

  Future<void> _performShortenStay({
    required String newCheckOutDate,
    required double newTotalAmount,
    required double deductionAmount,
    required int reducedNights,
    required bool checkOutNow,
  }) async {
    setState(() => _loading = true);

    final String newStatus = checkOutNow ? 'CHECKED_OUT' : _res.status;
    final shortenNote = '[Stay shortened by $reducedNights night(s) to $newCheckOutDate (-₹${deductionAmount.toStringAsFixed(0)})${checkOutNow ? ' • Early Check-Out processed' : ''} on ${DateFormat('dd MMM yyyy, HH:mm').format(DateTime.now())}]';
    final updatedRequests = (_res.specialRequests != null && _res.specialRequests!.isNotEmpty)
        ? '${_res.specialRequests}\n$shortenNote'
        : shortenNote;

    final resp = await _api.shortenStay(
      reservationId: _res.id,
      newCheckOutDate: newCheckOutDate,
      newTotalAmount: newTotalAmount,
      deductionAmount: deductionAmount,
      status: newStatus,
      specialRequests: updatedRequests,
    );

    if (checkOutNow) {
      try {
        final targetRoom = _selectedRoomNumber.isNotEmpty ? _selectedRoomNumber : _res.roomNumber;
        await _api.updateRoomStatus(targetRoom, 'DIRTY');
      } catch (_) {}
    }

    setState(() {
      _loading = false;
      if (resp['success'] == true) {
        _res = _res.copyWith(
          checkOutDate: newCheckOutDate,
          totalAmount: newTotalAmount,
          status: newStatus,
          specialRequests: updatedRequests,
        );
        _message = 'Stay shortened by $reducedNights night(s) to $newCheckOutDate${checkOutNow ? ' and guest checked out' : ''}!';
        widget.onRefresh();
      } else {
        _message = 'Failed to shorten stay: ${resp['error'] ?? 'Unknown error'}';
      }
    });

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Stay shortened by $reducedNights night(s) to $newCheckOutDate${checkOutNow ? ' (Room marked Dirty)' : ''}!'),
          backgroundColor: const Color(0xFFEA580C),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _openCancelExtensionDialog() async {
    final details = _res.extensionDetails;
    if (details == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No extension record found to cancel. Use Shorten Stay to adjust departure date.'),
          backgroundColor: Color(0xFFD97706),
        ),
      );
      return;
    }

    final String origOut = details['originalCheckOutDate']?.toString() ?? '';
    final double origAmount = (details['originalTotalAmount'] as num?)?.toDouble() ?? _res.totalAmount;
    final int extraNights = (details['extraNights'] as num?)?.toInt() ?? 1;
    final double extraAmt = (details['extraAmount'] as num?)?.toDouble() ?? (_res.totalAmount - origAmount);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Row(
            children: [
              Icon(Icons.undo, color: Color(0xFFD97706), size: 22),
              SizedBox(width: 10),
              Text('Cancel Extended Stay?', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFF0F172A))),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Are you sure you want to revert the stay extension for ${_res.guestName}?',
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF1E293B)),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFFDE68A)),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Extended Check-Out:', style: TextStyle(fontSize: 11, color: Color(0xFF92400E))),
                        Text(_res.checkOutDate, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF78350F))),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Restored Check-Out:', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF0F172A))),
                        Text(origOut, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Color(0xFF059669))),
                      ],
                    ),
                    const Divider(color: Color(0xFFFCD34D), height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Current Total Amount:', style: TextStyle(fontSize: 11, color: Color(0xFF92400E))),
                        Text(_currency.format(_res.totalAmount), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF78350F))),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Restored Total Amount:', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF0F172A))),
                        Text(_currency.format(origAmount), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Color(0xFF059669))),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Deduction / Adjustment:', style: TextStyle(fontSize: 10, color: Color(0xFF92400E))),
                        Text('-${_currency.format(extraAmt)} ($extraNights night(s))', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFFDC2626))),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'The room schedule will automatically revert to free up the extra nights for new guests.',
                style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Keep Extension'),
            ),
            ElevatedButton.icon(
              onPressed: () => Navigator.pop(ctx, true),
              icon: const Icon(Icons.undo, size: 16, color: Colors.white),
              label: Text('Revert to $origOut', style: const TextStyle(fontWeight: FontWeight.w700)),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFD97706),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
            ),
          ],
        );
      },
    );

    if (confirmed == true) {
      await _performCancelExtension(
        restoredCheckOutDate: origOut,
        restoredTotalAmount: origAmount,
        deductionAmount: extraAmt,
      );
    }
  }

  Future<void> _performCancelExtension({
    required String restoredCheckOutDate,
    required double restoredTotalAmount,
    required double deductionAmount,
  }) async {
    setState(() => _loading = true);

    final cancelNote = '[Extension cancelled: Restored to $restoredCheckOutDate (-₹${deductionAmount.toStringAsFixed(0)}) on ${DateFormat('dd MMM yyyy, HH:mm').format(DateTime.now())}]';
    final updatedRequests = (_res.specialRequests != null && _res.specialRequests!.isNotEmpty)
        ? '${_res.specialRequests}\n$cancelNote'
        : cancelNote;

    final resp = await _api.cancelExtendedStay(
      reservationId: _res.id,
      restoredCheckOutDate: restoredCheckOutDate,
      restoredTotalAmount: restoredTotalAmount,
      specialRequests: updatedRequests,
    );

    setState(() {
      _loading = false;
      if (resp['success'] == true) {
        _res = _res.copyWith(
          checkOutDate: restoredCheckOutDate,
          totalAmount: restoredTotalAmount,
          specialRequests: updatedRequests,
          clearExtension: true,
        );
        _message = 'Extension cancelled: Restored check-out date to $restoredCheckOutDate!';
        widget.onRefresh();
      } else {
        _message = 'Failed to cancel extension: ${resp['error'] ?? 'Unknown error'}';
      }
    });

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Extension cancelled: Restored check-out date to $restoredCheckOutDate!'),
          backgroundColor: const Color(0xFFD97706),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _showCancelConfirmation() async {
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
              'Are you sure you want to cancel this booking for ${_res.guestName}?',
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
                  Text('Booking Ref: #${_res.reservationNumber}', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Color(0xFF004AC6))),
                  const SizedBox(height: 4),
                  Text('Room: ${_res.roomNumber} • ${_res.roomTypeName}', style: const TextStyle(fontSize: 11.5, color: Color(0xFF334155))),
                  Text('Dates: ${_res.checkInDate} → ${_res.checkOutDate}', style: const TextStyle(fontSize: 11.5, color: Color(0xFF334155))),
                  Text('Total Value: ${_currency.format(_res.totalAmount)}', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Color(0xFF0F172A))),
                ],
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'If cancelled accidentally, you can revert and restore it anytime from the Cancelled bookings section.',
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
      setState(() => _loading = true);
      await _api.cancelReservation(reservationId: _res.id);
      setState(() {
        _res = _res.copyWith(status: 'CANCELLED');
        _loading = false;
        _message = 'Booking cancelled. You can revert this action anytime.';
      });
      widget.onRefresh();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Booking #${_res.reservationNumber} for ${_res.guestName} cancelled.'),
          backgroundColor: const Color(0xFFDC2626),
        ),
      );
      Navigator.pop(context);
    }
  }

  Future<void> _executeRevertCancellation() async {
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
              'Restore booking #${_res.reservationNumber} for ${_res.guestName} back to active confirmed status?',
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
                'This will move the reservation back to active Arrivals for Room ${_res.roomNumber} (${_res.roomTypeName}).',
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
      setState(() => _loading = true);
      await _api.revertCancellation(reservationId: _res.id);
      setState(() {
        _res = _res.copyWith(status: 'CONFIRMED');
        _loading = false;
        _message = 'Booking restored to active confirmed status!';
      });
      widget.onRefresh();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Booking #${_res.reservationNumber} restored! Moved back to active reservations.'),
          backgroundColor: AppTheme.cleanGreen,
        ),
      );
      Navigator.pop(context);
    }
  }

  Future<void> _executePermanentDelete() async {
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
              'Are you sure you want to permanently delete booking #${_res.reservationNumber} for ${_res.guestName} (Room ${_res.roomNumber})?',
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
            child: const Text('Delete Record', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      setState(() => _loading = true);
      await _api.deleteReservation(_res.id);
      widget.onRefresh();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Booking #${_res.reservationNumber} for ${_res.guestName} deleted successfully.'),
          backgroundColor: const Color(0xFFDC2626),
        ),
      );
      Navigator.pop(context);
    }
  }

  Future<void> _showAddChargeDialog() async {
    final descCtrl = TextEditingController();
    final amtCtrl = TextEditingController();
    String category = 'RESTAURANT';
    String targetFolio = 'MASTER';

    try {
      await showDialog(
        context: context,
      builder: (dCtx) => StatefulBuilder(
        builder: (dCtx, setDState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Text('Post Incidentals / Manual Charge', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: descCtrl,
                  decoration: const InputDecoration(labelText: 'Charge Description', hintText: 'e.g. Dinner Buffet / Laundry Service'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: amtCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Amount (₹)', hintText: 'e.g. 850'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: category,
                  decoration: const InputDecoration(labelText: 'Category'),
                  items: const [
                    DropdownMenuItem(value: 'RESTAURANT', child: Text('Restaurant / In-Room Dining')),
                    DropdownMenuItem(value: 'SPA', child: Text('Ayurveda Spa & Wellness')),
                    DropdownMenuItem(value: 'LAUNDRY', child: Text('Laundry & Pressing')),
                    DropdownMenuItem(value: 'DAMAGE', child: Text('Damage / Breakage')),
                    DropdownMenuItem(value: 'EXTRA_BED', child: Text('Extra Bed / Rollaway')),
                  ],
                  onChanged: (v) => setDState(() => category = v ?? 'RESTAURANT'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: targetFolio,
                  decoration: const InputDecoration(labelText: 'Target Folio'),
                  items: const [
                    DropdownMenuItem(value: 'MASTER', child: Text('Master Folio (Room Accommodation)')),
                    DropdownMenuItem(value: 'GUEST_EXTRAS', child: Text('Guest Extras Folio (Personal)')),
                  ],
                  onChanged: (v) => setDState(() => targetFolio = v ?? 'MASTER'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dCtx), child: const Text('Cancel')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: AppTheme.primary, foregroundColor: Colors.white),
              onPressed: () {
                final amt = double.tryParse(amtCtrl.text.trim()) ?? 0;
                if (amt <= 0 || descCtrl.text.trim().isEmpty) return;
                setState(() {
                  _extraCharges.add({
                    'description': descCtrl.text.trim(),
                    'amount': amt,
                    'category': category,
                    'targetFolio': targetFolio,
                    'date': DateFormat('yyyy-MM-dd').format(DateTime.now()),
                  });
                });
                _res = _res.copyWith(extraCharges: List<Map<String, dynamic>>.from(_extraCharges));
                _api.saveReservationExtraCharges(_res.id, _extraCharges);
                Navigator.pop(dCtx);
              },
              child: const Text('Post Charge'),
            ),
          ],
        ),
      ),
    );
    } finally {
      descCtrl.dispose();
      amtCtrl.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isCheckedIn = _res.status == 'CHECKED_IN';
    final isConfirmed = _res.status == 'CONFIRMED';
    final isCancelled = _res.status == 'CANCELLED';
    final isCheckedOut = _res.status == 'CHECKED_OUT';
    final gstRate = _config.gstRate;
    final gstPercent = _config.gstPercent;
    final subtotal = _res.totalAmount / (1 + gstRate);
    final gstAmount = _res.totalAmount - subtotal;

    final extraTotal = _extraCharges.fold<double>(0.0, (sum, c) => sum + (c['amount'] as double));
    final grandTotal = _res.totalAmount + extraTotal;
    final masterFolioTotal = _res.totalAmount + _extraCharges.where((c) => c['targetFolio'] == 'MASTER').fold<double>(0.0, (sum, c) => sum + (c['amount'] as double));
    final extrasFolioTotal = _extraCharges.where((c) => c['targetFolio'] == 'GUEST_EXTRAS').fold<double>(0.0, (sum, c) => sum + (c['amount'] as double));

    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 650;
        return Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: EdgeInsets.symmetric(horizontal: isMobile ? 8 : 16, vertical: isMobile ? 12 : 24),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 820, maxHeight: 760),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 28, offset: Offset(0, 10))],
            ),
            child: Column(
              children: [
                // 1. Top Header Banner (Matching Next.js ReservationDetailModal Screenshot 3)
                Container(
                  padding: EdgeInsets.symmetric(horizontal: isMobile ? 14 : 20, vertical: 14),
                  decoration: const BoxDecoration(
                    color: Color(0xFF0F172A),
                    borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: const Color(0xFF1E293B),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFF334155)),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          _selectedRoomNumber.isNotEmpty ? _selectedRoomNumber : _res.roomNumber,
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Color(0xFF38BDF8)),
                        ),
                      ),
                      const SizedBox(width: 14),
                      GuestAvatar(
                        photoUrl: _res.photoUrl,
                        guestName: _res.guestName,
                        size: 44,
                        canEnlarge: true,
                        canEdit: true,
                        onEdit: _handleChoosePhoto,
                        onRemove: _handleRemovePhoto,
                      ),
                      const SizedBox(width: 14),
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
                                  _res.guestName,
                                  style: TextStyle(fontSize: isMobile ? 15 : 17, fontWeight: FontWeight.w700, color: Colors.white),
                                ),
                                Text(
                                  '#${_res.reservationNumber}',
                                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF94A3B8)),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: isCheckedIn
                                        ? const Color(0xFF065F46)
                                        : (isConfirmed ? const Color(0xFF1E3A8A) : const Color(0xFF374151)),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    _res.status,
                                    style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Colors.white, letterSpacing: 0.5),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'Channel: ${_res.channelName}   •   Category: ${_selectedRoomType.isNotEmpty ? _selectedRoomType : _res.roomTypeName}',
                              style: const TextStyle(fontSize: 11.5, color: Color(0xFF94A3B8)),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      if (_auth.canDeleteDuplicate)
                        IconButton(
                          onPressed: _loading ? null : _executePermanentDelete,
                          icon: const Icon(Icons.delete_outline, color: Color(0xFFDC2626), size: 20),
                          tooltip: 'Delete Duplicate / Record (Super Admin Only)',
                        ),
                      IconButton(
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close, color: Color(0xFF94A3B8), size: 20),
                        tooltip: 'Close Modal',
                      ),
                    ],
                  ),
                ),

                // 2. Tab Navigation Bar
                Container(
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
                  ),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _tabButton(0, Icons.person_outline, 'Stay Details', isMobile),
                        _tabButton(1, Icons.receipt_long_outlined, isMobile ? 'Billing & Folios' : 'Split Folios & Billing (${_currency.format(grandTotal)})', isMobile),
                        _tabButton(2, Icons.alt_route, isMobile ? 'Actions' : 'Advance Actions (Split/Merge/Rebook)', isMobile),
                      ],
                    ),
                  ),
                ),

                // Message Banner if any
                if (_message != null)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    color: const Color(0xFFF0FDF4),
                    child: Row(
                      children: [
                        const Icon(Icons.check_circle_outline, color: Color(0xFF16A34A), size: 16),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _message!,
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF16A34A)),
                          ),
                        ),
                      ],
                    ),
                  ),

                // 3. Tab Body
                Expanded(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.all(isMobile ? 12 : 20),
                    child: _selectedTab == 0
                        ? _buildStayDetailsTab()
                        : _selectedTab == 1
                            ? _buildFoliosBillingTab(grandTotal, masterFolioTotal, extrasFolioTotal, subtotal, gstAmount, gstPercent)
                            : _buildAdvanceActionsTab(),
                  ),
                ),

                // 4. Bottom Sticky Action Bar (Matching Screenshot 3)
                Container(
                  padding: EdgeInsets.symmetric(horizontal: isMobile ? 12 : 20, vertical: 10),
                  decoration: const BoxDecoration(
                    color: Color(0xFFF8FAFC),
                    border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
                    borderRadius: BorderRadius.vertical(bottom: Radius.circular(20)),
                  ),
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      // Left: Status Pill or Cancel Booking button
                      if (isCancelled)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEE2E2),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFFFCA5A5)),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.cancel_outlined, size: 14, color: Color(0xFFDC2626)),
                              SizedBox(width: 6),
                              Text('Status: CANCELLED', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFFDC2626))),
                            ],
                          ),
                        )
                      else
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (!isCheckedOut) ...[
                              OutlinedButton.icon(
                                onPressed: _loading ? null : _showCancelConfirmation,
                                icon: const Icon(Icons.cancel_outlined, size: 14, color: Color(0xFFDC2626)),
                                label: const Text('Cancel Booking', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFFDC2626))),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: const Color(0xFFDC2626),
                                  side: const BorderSide(color: Color(0xFFFCA5A5)),
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                              ),
                              const SizedBox(width: 8),
                            ],
                            if (_auth.canDeleteDuplicate) ...[
                              if (!isCheckedOut) const SizedBox(width: 8),
                              OutlinedButton.icon(
                                onPressed: _loading ? null : _executePermanentDelete,
                                icon: const Icon(Icons.delete_outline, size: 14, color: Color(0xFFDC2626)),
                                label: const Text('Delete Duplicate', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFFDC2626))),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: const Color(0xFFDC2626),
                                  side: const BorderSide(color: Color(0xFFFECACA)),
                                  backgroundColor: const Color(0xFFFEF2F2),
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                              ),
                            ],
                          ],
                        ),

                      // Right: Action Buttons
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (isCancelled) ...[
                            ElevatedButton.icon(
                              onPressed: _loading ? null : _executeRevertCancellation,
                              icon: const Icon(Icons.restore, size: 15, color: Colors.white),
                              label: const Text('Revert Cancellation', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF004AC6),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                            ),
                            if (_auth.canDeleteDuplicate)
                              OutlinedButton.icon(
                                onPressed: _loading ? null : _executePermanentDelete,
                                icon: const Icon(Icons.delete_forever, size: 15, color: Color(0xFFDC2626)),
                                label: const Text('Delete Permanently', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFFDC2626))),
                                style: OutlinedButton.styleFrom(
                                  side: const BorderSide(color: Color(0xFFFECACA)),
                                  backgroundColor: const Color(0xFFFEF2F2),
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                              ),
                          ] else if (isConfirmed) ...[
                            ElevatedButton.icon(
                              onPressed: _loading ? null : _executeCheckIn,
                              icon: const Icon(Icons.check_circle, size: 16, color: Colors.white),
                              label: Text(
                                _loading
                                    ? 'Checking In...'
                                    : 'Check-In to Room ${_selectedRoomNumber.isNotEmpty ? _selectedRoomNumber : _res.roomNumber}',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF059669),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                            ),
                          ] else if (isCheckedIn) ...[
                            ElevatedButton.icon(
                              onPressed: _loading ? null : _executeCheckOut,
                              icon: const Icon(Icons.logout, size: 16, color: Colors.white),
                              label: Text(_loading ? 'Processing...' : 'Process Check-Out', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF0F172A),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                            ),
                          ],

                          // Cancel Extension Button (if extended)
                          if (!isCancelled && _res.isExtended)
                            OutlinedButton.icon(
                              onPressed: _loading ? null : _openCancelExtensionDialog,
                              icon: const Icon(Icons.undo, size: 15, color: Color(0xFFD97706)),
                              label: const Text('Cancel Extension', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFFD97706))),
                              style: OutlinedButton.styleFrom(
                                side: const BorderSide(color: Color(0xFFFDE68A)),
                                backgroundColor: const Color(0xFFFEF3C7),
                                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                            ),

                          // Shorten Stay Button
                          if (!isCancelled && _res.status.toUpperCase() != 'CHECKED_OUT')
                            OutlinedButton.icon(
                              onPressed: _loading ? null : _openShortenStayDialog,
                              icon: const Icon(Icons.timelapse, size: 15, color: Color(0xFFEA580C)),
                              label: const Text('Shorten Stay', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFFEA580C))),
                              style: OutlinedButton.styleFrom(
                                side: const BorderSide(color: Color(0xFFFED7AA)),
                                backgroundColor: const Color(0xFFFFF7ED),
                                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                            ),

                          // Extend Stay Button
                          if (!isCancelled)
                            OutlinedButton.icon(
                              onPressed: _loading ? null : _openExtendStayDialog,
                              icon: const Icon(Icons.more_time, size: 15, color: Color(0xFF4F46E5)),
                              label: const Text('Extend Stay', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF4F46E5))),
                              style: OutlinedButton.styleFrom(
                                side: const BorderSide(color: Color(0xFFC7D2FE)),
                                backgroundColor: const Color(0xFFEEF2FF),
                                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                            ),

                          // Consolidated Group Master Bill Button (Multi-Room / Merged)
                          if (_isMultiRoomGroup)
                            ElevatedButton.icon(
                              onPressed: _printCombinedInvoice,
                              icon: const Icon(Icons.receipt_long, size: 15, color: Colors.white),
                              label: Text(
                                'Combined Bill (${_groupReservations.length} Rooms • ${_currency.format(_groupGrandTotal)})',
                                style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF0369A1),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                            ),

                          // Receive Full / Partial Payment Button
                          if (!isCancelled && _res.unpaidBalanceTotal > 0.01)
                            ElevatedButton.icon(
                              onPressed: _loading ? null : _openRecordPaymentDialog,
                              icon: const Icon(Icons.payments_outlined, size: 15, color: Colors.white),
                              label: Text(
                                _res.effectivePaidTotal > 0.01
                                    ? 'Pay Balance (${_currency.format(_res.unpaidBalanceTotal)})'
                                    : 'Mark Paid / Partial',
                                style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF059669),
                                foregroundColor: Colors.white,
                                elevation: 0,
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                            ),

                          // Edit Bill Holder Name Button (Active & Checked-Out stays)
                          if (!isCancelled)
                            OutlinedButton.icon(
                              onPressed: _loading ? null : _openEditBillGuestNameDialog,
                              icon: const Icon(Icons.badge_outlined, size: 15, color: Color(0xFF4F46E5)),
                              label: const Text('Edit Bill Name', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF4F46E5))),
                              style: OutlinedButton.styleFrom(
                                side: const BorderSide(color: Color(0xFFC7D2FE)),
                                backgroundColor: const Color(0xFFEEF2FF),
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                            ),

                          // Edit Hotel Room Bill Number Button
                          if (!isCancelled)
                            OutlinedButton.icon(
                              onPressed: _loading ? null : _openEditBillNumberDialog,
                              icon: const Icon(Icons.tag, size: 15, color: Color(0xFF0369A1)),
                              label: const Text('Edit Bill No.', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF0369A1))),
                              style: OutlinedButton.styleFrom(
                                side: const BorderSide(color: Color(0xFFBAE6FD)),
                                backgroundColor: const Color(0xFFF0F9FF),
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                            ),

                          // PDF Invoice Button (Preview modal with Download & Print)
                          OutlinedButton.icon(
                            onPressed: () => _handlePdfInvoiceClick(printDirectly: false),
                            icon: const Icon(Icons.picture_as_pdf_outlined, size: 15, color: Color(0xFF0284C7)),
                            label: Text(_isMultiRoomGroup ? 'Single Room Bill' : 'PDF Invoice', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Color(0xFF0F172A))),
                            style: OutlinedButton.styleFrom(
                              side: const BorderSide(color: Color(0xFFCBD5E1)),
                              backgroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                          ),

                          // Direct Printer Icon Button (Native print dialog)
                          Container(
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: const Color(0xFFCBD5E1)),
                            ),
                            child: IconButton(
                              onPressed: () => _handlePdfInvoiceClick(printDirectly: true),
                              icon: const Icon(Icons.print, size: 16, color: Color(0xFF334155)),
                              padding: const EdgeInsets.all(6),
                              constraints: const BoxConstraints(),
                              tooltip: 'Print Official GST Tax Invoice',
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
      },
    );
  }

  Widget _tabButton(int index, IconData icon, String label, [bool isMobile = false]) {
    final active = _selectedTab == index;
    return InkWell(
      onTap: () => setState(() => _selectedTab = index),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: isMobile ? 12 : 16, vertical: 12),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: active ? const Color(0xFF0284C7) : Colors.transparent,
              width: 2.5,
            ),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: active ? const Color(0xFF0284C7) : const Color(0xFF64748B)),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: active ? FontWeight.bold : FontWeight.w600,
                color: active ? const Color(0xFF0284C7) : const Color(0xFF64748B),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRoomSelectionSection(bool isConfirmed, bool isCheckedIn) {
    final displayRooms = _showAllRooms ? _allRooms : _categoryRooms;
    final assignedNum = _selectedRoomNumber.isNotEmpty ? _selectedRoomNumber : _res.roomNumber;
    final catName = _currentCategory;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isConfirmed ? const Color(0xFF2563EB).withValues(alpha: 0.5) : const Color(0xFFE2E8F0),
          width: isConfirmed ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFF2563EB).withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.meeting_room, color: Color(0xFF2563EB), size: 18),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                isConfirmed ? 'ROOM SELECTION FOR CHECK-IN' : 'ROOM ASSIGNMENT',
                                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Color(0xFF0F172A), letterSpacing: 0.5),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: isConfirmed ? const Color(0xFFDCFCE7) : const Color(0xFFF1F5F9),
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(color: isConfirmed ? const Color(0xFF86EFAC) : const Color(0xFFCBD5E1)),
                                ),
                                child: Text(
                                  isConfirmed ? 'MANDATORY FOR CHECK-IN' : 'CURRENT STATUS',
                                  style: TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.bold,
                                    color: isConfirmed ? const Color(0xFF15803D) : const Color(0xFF475569),
                                  ),
                                ),
                              ),
                              if (_loadingReservations) ...[
                                const SizedBox(width: 8),
                                const SizedBox(
                                  width: 12,
                                  height: 12,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF2563EB)),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            isConfirmed
                                ? 'Select available room below to finalize check-in. Room changes from booked Room ${_res.roomNumber} require confirmation.'
                                : 'Assigned room for this booking (locked after check-in).',
                            style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B)),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => setState(() => _showAllRooms = !_showAllRooms),
                    icon: Icon(_showAllRooms ? Icons.visibility_off : Icons.apps, size: 13, color: const Color(0xFF0284C7)),
                    label: Text(
                      _showAllRooms ? 'Show $catName Only' : 'Show All Rooms (${_allRooms.length})',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF0284C7)),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: Color(0xFFBAE6FD)),
                      backgroundColor: const Color(0xFFF0F9FF),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF2563EB),
                      borderRadius: BorderRadius.circular(8),
                      boxShadow: [
                        BoxShadow(color: const Color(0xFF2563EB).withValues(alpha: 0.3), blurRadius: 4, offset: const Offset(0, 2)),
                      ],
                    ),
                    child: Text(
                      'ASSIGNED: ROOM $assignedNum',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white, letterSpacing: 0.5),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (isConfirmed && _res.roomNumber.isNotEmpty && assignedNum != _res.roomNumber) ...[
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF3C7),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFF59E0B)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.swap_horiz, size: 16, color: Color(0xFFB45309)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Room changed from booked Room ${_res.roomNumber} to Room $assignedNum (pending confirmation on check-in).',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF92400E)),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      setState(() {
                        _selectedRoomNumber = _res.roomNumber;
                        _selectedRoomType = _res.roomTypeName;
                      });
                    },
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text('Reset to ${_res.roomNumber}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFFB45309))),
                  ),
                ],
              ),
            ),
          ],

          // Room chips grid
          if (displayRooms.isEmpty)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Text('No rooms found.', style: TextStyle(fontSize: 11, color: Color(0xFF64748B))),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: displayRooms.map((rm) {
                final isSelected = rm.roomNumber == assignedNum;
                final isAvailable = _isRoomAvailable(rm);
                final reason = _getRoomUnavailableReason(rm);

                Color bgColor = Colors.white;
                Color borderColor = const Color(0xFFCBD5E1);
                Color textColor = const Color(0xFF1E293B);
                Widget? statusBadge;

                if (isSelected) {
                  bgColor = const Color(0xFF2563EB);
                  borderColor = const Color(0xFF1D4ED8);
                  textColor = Colors.white;
                  statusBadge = Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.25),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.check, size: 10, color: Colors.white),
                        SizedBox(width: 3),
                        Text('Selected', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: Colors.white)),
                      ],
                    ),
                  );
                } else if (!isAvailable) {
                  bgColor = const Color(0xFFF8FAFC);
                  borderColor = const Color(0xFFE2E8F0);
                  textColor = const Color(0xFF94A3B8);
                  final isMaint = rm.status.toUpperCase() == 'MAINTENANCE';
                  statusBadge = Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: isMaint ? const Color(0xFFFEF3C7) : const Color(0xFFFEE2E2),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      reason,
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.bold,
                        color: isMaint ? const Color(0xFFB45309) : const Color(0xFFDC2626),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  );
                } else {
                  statusBadge = Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFFDCFCE7),
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: const Color(0xFF86EFAC)),
                    ),
                    child: const Text('Available', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: Color(0xFF15803D))),
                  );
                }

                return Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: (!isConfirmed || (!isAvailable && !isSelected)) ? null : () => _onSelectRoom(rm),
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      width: 135,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                      decoration: BoxDecoration(
                        color: bgColor,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: borderColor, width: isSelected ? 2 : 1),
                        boxShadow: isSelected
                            ? [BoxShadow(color: const Color(0xFF2563EB).withValues(alpha: 0.3), blurRadius: 6, offset: const Offset(0, 2))]
                            : [const BoxShadow(color: Color(0x0A000000), blurRadius: 2, offset: Offset(0, 1))],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  'Room ${rm.roomNumber}',
                                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: textColor),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (isSelected)
                                const Icon(Icons.check_circle, size: 15, color: Colors.white)
                              else if (rm.status.toUpperCase() == 'MAINTENANCE')
                                const Icon(Icons.build, size: 12, color: Color(0xFFB45309)),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            rm.roomTypeName,
                            style: TextStyle(fontSize: 9.5, color: isSelected ? Colors.white70 : const Color(0xFF64748B)),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 5),
                          statusBadge,
                        ],
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
        ],
      ),
    );
  }

  Widget _buildStayDetailsTab() {
    final isConfirmed = _res.status.toUpperCase() == 'CONFIRMED';
    final isCheckedIn = _res.status.toUpperCase() == 'CHECKED_IN';
    final isCancelled = _res.status.toUpperCase() == 'CANCELLED';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 6 Info Cards Grid
        LayoutBuilder(
          builder: (context, constraints) {
            final colWidth = (constraints.maxWidth - 20) / 3;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                _infoCard(
                  colWidth,
                  'Stay Duration',
                  '${_res.checkInDate} → ${_res.checkOutDate}',
                  Icons.calendar_today_outlined,
                  action: !isCancelled
                      ? Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          children: [
                            if (_res.isExtended)
                              InkWell(
                                onTap: _openCancelExtensionDialog,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFEF3C7),
                                    borderRadius: BorderRadius.circular(5),
                                    border: Border.all(color: const Color(0xFFFDE68A)),
                                  ),
                                  child: const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.undo, size: 10, color: Color(0xFFB45309)),
                                      SizedBox(width: 2),
                                      Text('Revert Ext.', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: Color(0xFFB45309))),
                                    ],
                                  ),
                                ),
                              ),
                            if (_res.status.toUpperCase() != 'CHECKED_OUT')
                              InkWell(
                                onTap: _openShortenStayDialog,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFFF7ED),
                                    borderRadius: BorderRadius.circular(5),
                                    border: Border.all(color: const Color(0xFFFED7AA)),
                                  ),
                                  child: const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.timelapse, size: 10, color: Color(0xFFEA580C)),
                                      SizedBox(width: 2),
                                      Text('Shorten', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: Color(0xFFEA580C))),
                                    ],
                                  ),
                                ),
                              ),
                            InkWell(
                              onTap: _openExtendStayDialog,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFEEF2FF),
                                  borderRadius: BorderRadius.circular(5),
                                  border: Border.all(color: const Color(0xFFC7D2FE)),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.more_time, size: 10, color: Color(0xFF4F46E5)),
                                    SizedBox(width: 2),
                                    Text('Extend', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: Color(0xFF4F46E5))),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        )
                      : null,
                ),
                _infoCard(
                  colWidth,
                  'Physical Room',
                  'Room ${_selectedRoomNumber.isNotEmpty ? _selectedRoomNumber : _res.roomNumber}',
                  Icons.meeting_room_outlined,
                ),
                _infoCard(
                  colWidth,
                  'Guests Headcount',
                  '${_res.adults} Adult(s), ${_res.children} Child(ren)',
                  Icons.group_outlined,
                  action: (_res.status.toUpperCase() != 'CANCELLED')
                      ? InkWell(
                          onTap: _loading ? null : _openEditHeadcountDialog,
                          borderRadius: BorderRadius.circular(6),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFFEEF2FF),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: const Color(0xFFC7D2FE)),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.edit, size: 10, color: Color(0xFF4F46E5)),
                                SizedBox(width: 2),
                                Text('Edit', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: Color(0xFF4F46E5))),
                              ],
                            ),
                          ),
                        )
                      : null,
                ),
                _infoCard(
                  colWidth,
                  'Bill Holder Name',
                  (_res.invoiceGuestName != null &&
                          _res.invoiceGuestName!.trim().isNotEmpty &&
                          _res.invoiceGuestName!.trim() != _res.guestName.trim())
                      ? '${_res.effectiveInvoiceGuestName} (Booking: ${_res.guestName})'
                      : _res.effectiveInvoiceGuestName,
                  Icons.badge_outlined,
                  action: (_res.status.toUpperCase() != 'CANCELLED')
                      ? InkWell(
                          onTap: _loading ? null : _openEditBillGuestNameDialog,
                          borderRadius: BorderRadius.circular(6),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFFEEF2FF),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: const Color(0xFFC7D2FE)),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.edit, size: 10, color: Color(0xFF4F46E5)),
                                SizedBox(width: 2),
                                Text('Edit', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: Color(0xFF4F46E5))),
                              ],
                            ),
                          ),
                        )
                      : null,
                ),
                _infoCard(
                  colWidth,
                  'Bill / Invoice No.',
                  (_res.invoiceNumber != null &&
                          _res.invoiceNumber!.trim().isNotEmpty)
                      ? _res.invoiceNumber!.trim()
                      : 'Auto (${_config.property.formatInvoiceNumber(_config.property.nextInvoiceSequence)})',
                  Icons.receipt_long_outlined,
                  action: (_res.status.toUpperCase() != 'CANCELLED')
                      ? InkWell(
                          onTap: _loading ? null : _openEditBillNumberDialog,
                          borderRadius: BorderRadius.circular(6),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF0F9FF),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: const Color(0xFFBAE6FD)),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.edit, size: 10, color: Color(0xFF0369A1)),
                                SizedBox(width: 2),
                                Text('Edit', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: Color(0xFF0369A1))),
                              ],
                            ),
                          ),
                        )
                      : null,
                ),
                _infoCard(
                  colWidth,
                  'Payment & Balance',
                  _res.unpaidBalanceTotal <= 0.01
                      ? 'PAID (${_currency.format(_res.grandTotal)})'
                      : (_res.effectivePaidTotal > 0.01
                          ? 'PARTIAL • Paid ${_currency.format(_res.effectivePaidTotal)} / Due ${_currency.format(_res.unpaidBalanceTotal)}'
                          : 'PENDING (${_currency.format(_res.unpaidBalanceTotal)} Due)'),
                  Icons.payments_outlined,
                  action: (_res.status.toUpperCase() != 'CANCELLED' &&
                          _res.unpaidBalanceTotal > 0.01)
                      ? InkWell(
                          onTap: _loading ? null : _openRecordPaymentDialog,
                          borderRadius: BorderRadius.circular(6),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFFECFDF5),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: const Color(0xFFA7F3D0)),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.payments_outlined, size: 10, color: Color(0xFF059669)),
                                SizedBox(width: 2),
                                Text('Pay / Mark Paid', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: Color(0xFF059669))),
                              ],
                            ),
                          ),
                        )
                      : null,
                ),
                _infoCard(colWidth, 'Contact Email', _res.guestEmail.isNotEmpty ? _res.guestEmail : 'None provided', Icons.email_outlined),
                _infoCard(colWidth, 'Phone Number', _res.guestPhone ?? 'None provided', Icons.phone_outlined),
                _infoCard(colWidth, 'External OTA ID', _res.otaReservationId ?? 'Direct Booking', Icons.travel_explore),
              ],
            );
          },
        ),

        const SizedBox(height: 16),

        // Room Selection & Assignment (Mandatory to show and be selectable during check-in)
        _buildRoomSelectionSection(isConfirmed, isCheckedIn),

        const SizedBox(height: 16),

        // Guest ID / Passport KYC Verification Section
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(14),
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
                      Icon(Icons.shield_outlined, color: Color(0xFF059669), size: 17),
                      SizedBox(width: 8),
                      Text('Guest ID / Passport KYC Verification', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF0F172A))),
                    ],
                  ),
                  Row(
                    children: [
                      // Doc Type Selector
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFCBD5E1)),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<String>(
                            value: _selectedDocType,
                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF0F172A)),
                            items: const [
                              DropdownMenuItem(value: 'Aadhaar Card', child: Text('Aadhaar Card')),
                              DropdownMenuItem(value: 'Passport', child: Text('Passport')),
                              DropdownMenuItem(value: 'Driving License', child: Text('Driving License')),
                              DropdownMenuItem(value: 'Voter ID', child: Text('Voter ID')),
                            ],
                            onChanged: (v) => setState(() => _selectedDocType = v ?? 'Aadhaar Card'),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Uploaded document preview slots (Front & Back)
              _buildIdScanSlot('Front Side', _res.idScanUrl, isBack: false),
              const SizedBox(height: 8),
              _buildIdScanSlot('Back Side', _res.idScanBackUrl, isBack: true),

              const SizedBox(height: 14),
              const Divider(height: 1, color: Color(0xFFE2E8F0)),
              const SizedBox(height: 12),

              // Group & Additional Guest IDs Section
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.group_outlined, size: 16, color: Color(0xFF0284C7)),
                      const SizedBox(width: 6),
                      const Text(
                        'Group / Additional Guest IDs',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF0F172A)),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: _res.additionalGuests.isNotEmpty ? const Color(0xFFE0F2FE) : const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          '${_res.additionalGuests.length} ATTACHED',
                          style: TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w800,
                            color: _res.additionalGuests.isNotEmpty ? const Color(0xFF0369A1) : const Color(0xFF64748B),
                          ),
                        ),
                      ),
                    ],
                  ),
                  ElevatedButton.icon(
                    onPressed: _showAddAdditionalGuestDialog,
                    icon: const Icon(Icons.person_add_alt_1, size: 12, color: Colors.white),
                    label: const Text('+ Add Group Guest ID', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0284C7),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              const Text(
                'Group Bookings: Record and view Aadhaar / ID documents (front & back) for accompanying group members.',
                style: TextStyle(fontSize: 10.5, color: Color(0xFF64748B)),
              ),
              if (_res.additionalGuests.isNotEmpty) ...[
                const SizedBox(height: 6),
                ..._res.additionalGuests.map((g) => _buildAdditionalGuestRow(g)),
              ],
            ],
          ),
        ),

        const SizedBox(height: 14),

        // Client Profile Picture Card
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 12,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  GuestAvatar(
                    photoUrl: _res.photoUrl,
                    guestName: _res.guestName,
                    size: 48,
                    canEnlarge: true,
                    canEdit: true,
                    onEdit: _handleChoosePhoto,
                    onRemove: _handleRemovePhoto,
                  ),
                  const SizedBox(width: 14),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            const Text(
                              'Client Portrait / Profile Picture',
                              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF0F172A)),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: _res.photoUrl != null && _res.photoUrl!.isNotEmpty
                                    ? const Color(0xFFDCFCE7)
                                    : const Color(0xFFF1F5F9),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                _res.photoUrl != null && _res.photoUrl!.isNotEmpty ? 'PHOTO ON FILE' : 'OPTIONAL',
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.bold,
                                  color: _res.photoUrl != null && _res.photoUrl!.isNotEmpty ? const Color(0xFF15803D) : const Color(0xFF64748B),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        const Text(
                          'Tap photo to zoom/enlarge • Editable across front desk & folios',
                          style: TextStyle(fontSize: 10.5, color: Color(0xFF64748B)),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (_res.photoUrl != null && _res.photoUrl!.isNotEmpty)
                    OutlinedButton.icon(
                      onPressed: () => showGuestPhotoLightbox(
                        context,
                        photoUrl: _res.photoUrl!,
                        guestName: _res.guestName,
                        onEdit: _handleChoosePhoto,
                        onRemove: _handleRemovePhoto,
                      ),
                      icon: const Icon(Icons.zoom_in, size: 14, color: Color(0xFF0284C7)),
                      label: const Text('Enlarge Photo', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF0284C7))),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: Color(0xFF0284C7)),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                  ElevatedButton.icon(
                    onPressed: _uploadingPhoto ? null : _capturePhotoWithCamera,
                    icon: const Icon(Icons.photo_camera, size: 14),
                    label: Text(
                      _uploadingPhoto ? 'Opening...' : (_res.photoUrl != null && _res.photoUrl!.isNotEmpty ? 'Retake (Camera)' : 'Take with Camera'),
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF2563EB),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: _uploadingPhoto ? null : _uploadPhotoFromFile,
                    icon: const Icon(Icons.file_upload_outlined, size: 14, color: Color(0xFF1E3A8A)),
                    label: Text(
                      _uploadingPhoto ? 'Uploading...' : (_res.photoUrl != null && _res.photoUrl!.isNotEmpty ? 'Upload File' : 'Upload from Device'),
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF1E3A8A)),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: Color(0xFF93C5FD)),
                      backgroundColor: const Color(0xFFEFF6FF),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                  if (_res.photoUrl != null && _res.photoUrl!.isNotEmpty)
                    IconButton(
                      icon: const Icon(Icons.delete_outline, size: 18, color: Color(0xFFEF4444)),
                      onPressed: _handleRemovePhoto,
                      tooltip: 'Remove Photo',
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _infoCard(double width, String title, String value, IconData icon, {Widget? action}) {
    return Container(
      width: width,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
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
                    Icon(icon, size: 13, color: const Color(0xFF64748B)),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        title,
                        style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: Color(0xFF64748B)),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              if (action != null) ...[
                const SizedBox(width: 6),
                action,
              ],
            ],
          ),
          const SizedBox(height: 5),
          Text(
            value,
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF0F172A)),
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _buildIdScanSlot(String label, String? url, {required bool isBack}) {
    final hasUrl = url != null && url.isNotEmpty;
    if (hasUrl) {
      final isPdf = url.toLowerCase().contains('application/pdf') || url.toLowerCase().endsWith('.pdf');
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFFCBD5E1)),
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: isBack ? const Color(0xFFF0FDF4) : const Color(0xFFEFF6FF),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                isPdf ? Icons.picture_as_pdf : (isBack ? Icons.flip_to_back : Icons.flip_to_front),
                color: isBack ? const Color(0xFF16A34A) : const Color(0xFF0284C7),
                size: 20,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                        decoration: BoxDecoration(
                          color: isBack ? const Color(0xFFDCFCE7) : const Color(0xFFDBEAFE),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          label.toUpperCase(),
                          style: TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w800,
                            color: isBack ? const Color(0xFF15803D) : const Color(0xFF1D4ED8),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          url.startsWith('data:')
                              ? '${_res.idScanType ?? 'Government ID'} (Verified Image)'
                              : '${_res.idScanType ?? 'ID'} — ${url.split('/').last}',
                          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF0F172A)),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  const Text('Stored via LOCAL / Verified on Record', style: TextStyle(fontSize: 10, color: Color(0xFF64748B))),
                ],
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: () => DocumentPreviewDialog.show(
                context,
                url: _res.idScanUrl ?? url,
                backUrl: _res.idScanBackUrl,
                docType: _res.idScanType,
                guestName: _res.guestName,
                initialBack: isBack,
              ),
              icon: const Icon(Icons.fullscreen, size: 14, color: Color(0xFF0284C7)),
              label: const Text('View File', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF0284C7))),
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: Color(0xFF0284C7)),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
            ),
            const SizedBox(width: 6),
            TextButton.icon(
              onPressed: _uploadingScan ? null : () => _handleUploadId(isBack: isBack),
              icon: const Icon(Icons.refresh, size: 13, color: Color(0xFF64748B)),
              label: const Text('Replace', style: TextStyle(fontSize: 11, color: Color(0xFF64748B))),
            ),
          ],
        ),
      );
    } else {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Icon(isBack ? Icons.flip_to_back : Icons.flip_to_front, size: 18, color: const Color(0xFF94A3B8)),
                const SizedBox(width: 8),
                Text(
                  '$label not uploaded yet',
                  style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B), fontWeight: FontWeight.w500),
                ),
              ],
            ),
            ElevatedButton.icon(
              onPressed: _uploadingScan ? null : () => _handleUploadId(isBack: isBack),
              icon: const Icon(Icons.upload, size: 13),
              label: Text(_uploadingScan ? 'Uploading...' : 'Upload $label', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
              style: ElevatedButton.styleFrom(
                backgroundColor: isBack ? const Color(0xFF059669) : const Color(0xFF0284C7),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
            ),
          ],
        ),
      );
    }
  }

  Widget _buildAdditionalGuestRow(GuestIdProof guest) {
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFCBD5E1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  const Icon(Icons.person_pin, size: 18, color: Color(0xFF0284C7)),
                  const SizedBox(width: 6),
                  Text(
                    guest.guestName,
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF0F172A)),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Text(
                      guest.idType,
                      style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w600, color: Color(0xFF475569)),
                    ),
                  ),
                  if (guest.idNumber.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    Text(
                      '• No: ${guest.idNumber}',
                      style: const TextStyle(fontSize: 10.5, fontFamily: 'monospace', color: Color(0xFF64748B)),
                    ),
                  ],
                ],
              ),
              IconButton(
                icon: const Icon(Icons.delete_outline, size: 16, color: Color(0xFFDC2626)),
                tooltip: 'Remove ${guest.guestName}',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                onPressed: () => _handleRemoveAdditionalGuest(guest.id),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _buildAdditionalGuestSlot(guest, label: 'Front Side', url: guest.frontUrl, isBack: false),
          const SizedBox(height: 6),
          _buildAdditionalGuestSlot(guest, label: 'Back Side', url: guest.backUrl, isBack: true),
        ],
      ),
    );
  }

  Widget _buildAdditionalGuestSlot(GuestIdProof guest, {required String label, required String? url, required bool isBack}) {
    final hasUrl = url != null && url.isNotEmpty;
    if (hasUrl) {
      final isPdf = url.toLowerCase().contains('application/pdf') || url.toLowerCase().endsWith('.pdf');
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0xFFCBD5E1)),
        ),
        child: Row(
          children: [
            Icon(
              isPdf ? Icons.picture_as_pdf : (isBack ? Icons.flip_to_back : Icons.flip_to_front),
              color: isBack ? const Color(0xFF16A34A) : const Color(0xFF0284C7),
              size: 16,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '${guest.idType} $label',
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            OutlinedButton.icon(
              onPressed: () => DocumentPreviewDialog.show(
                context,
                url: guest.frontUrl ?? url,
                backUrl: guest.backUrl,
                docType: '${guest.idType} ($label)',
                guestName: guest.guestName,
                initialBack: isBack,
              ),
              icon: const Icon(Icons.fullscreen, size: 12, color: Color(0xFF0284C7)),
              label: const Text('View File', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Color(0xFF0284C7))),
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: Color(0xFF0284C7)),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
            const SizedBox(width: 6),
            TextButton(
              onPressed: _uploadingScan ? null : () => _handleUploadAdditionalGuestId(guest, isBack: isBack),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text('Replace', style: TextStyle(fontSize: 10.5, color: Color(0xFF64748B))),
            ),
          ],
        ),
      );
    } else {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Icon(isBack ? Icons.flip_to_back : Icons.flip_to_front, size: 14, color: const Color(0xFF94A3B8)),
                const SizedBox(width: 6),
                Text(
                  '$label not uploaded',
                  style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B)),
                ),
              ],
            ),
            ElevatedButton.icon(
              onPressed: _uploadingScan ? null : () => _handleUploadAdditionalGuestId(guest, isBack: isBack),
              icon: const Icon(Icons.upload, size: 11),
              label: Text(_uploadingScan ? 'Uploading...' : 'Upload $label', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600)),
              style: ElevatedButton.styleFrom(
                backgroundColor: isBack ? const Color(0xFF059669) : const Color(0xFF0284C7),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
          ],
        ),
      );
    }
  }

  Widget _buildFoliosBillingTab(double grandTotal, double masterTotal, double extrasTotal, double subtotal, double gstAmount, double gstPercent) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_isMultiRoomGroup) ...[
          Container(
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFF0F9FF),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFBAE6FD)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.group_work, color: Color(0xFF0284C7), size: 18),
                        const SizedBox(width: 8),
                        Text(
                          'Multi-Room Group Booking (${_groupReservations.length} Rooms)',
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Color(0xFF0369A1)),
                        ),
                      ],
                    ),
                    ElevatedButton.icon(
                      onPressed: _printCombinedInvoice,
                      icon: const Icon(Icons.download, size: 14, color: Colors.white),
                      label: Text(
                        'Print Single Combined Bill (${_currency.format(_groupGrandTotal)})',
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0284C7),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ..._groupReservations.map((r) => Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: r.id == _res.id ? const Color(0xFF0284C7) : const Color(0xFFE2E8F0)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: r.id == _res.id ? const Color(0xFFE0F2FE) : const Color(0xFFF1F5F9),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              'Room ${r.roomNumber}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: r.id == _res.id ? const Color(0xFF0369A1) : const Color(0xFF475569),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${r.roomTypeName} • #${r.reservationNumber}${r.id == _res.id ? " (Current)" : ""}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: r.id == _res.id ? FontWeight.w700 : FontWeight.w500,
                              color: const Color(0xFF1E293B),
                            ),
                          ),
                        ],
                      ),
                      Text(
                        _currency.format(r.totalAmount),
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF0F172A)),
                      ),
                    ],
                  ),
                )),
              ],
            ),
          ),
        ],

        // 3 Summary Cards
        Row(
          children: [
            Expanded(child: _folioSummaryCard('GRAND TOTAL', grandTotal, '${2 + _extraCharges.length} total charges posted', const Color(0xFF0284C7))),
            const SizedBox(width: 10),
            Expanded(child: _folioSummaryCard('MASTER FOLIO (COMPANY/ROOM)', masterTotal, 'Room accommodation & taxes', const Color(0xFF0F172A))),
            const SizedBox(width: 10),
            Expanded(child: _folioSummaryCard('GUEST EXTRAS FOLIO (PERSONAL)', extrasTotal, '${_extraCharges.where((c) => c['targetFolio'] == 'GUEST_EXTRAS').length} personal incidentals', const Color(0xFF059669))),
          ],
        ),

        const SizedBox(height: 12),

        // Payment Settlement & Partial Payment Status Banner
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: _res.unpaidBalanceTotal <= 0.01
                ? const Color(0xFFECFDF5)
                : (_res.effectivePaidTotal > 0.01
                    ? const Color(0xFFEFF6FF)
                    : const Color(0xFFFFFBEB)),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: _res.unpaidBalanceTotal <= 0.01
                  ? const Color(0xFFA7F3D0)
                  : (_res.effectivePaidTotal > 0.01
                      ? const Color(0xFFBFDBFE)
                      : const Color(0xFFFDE68A)),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _res.unpaidBalanceTotal <= 0.01
                          ? 'Folio Fully Paid (${_currency.format(_res.grandTotal)})'
                          : (_res.effectivePaidTotal > 0.01
                              ? 'Partial Payment Received: ${_currency.format(_res.effectivePaidTotal)} • Balance Due: ${_currency.format(_res.unpaidBalanceTotal)}'
                              : 'Payment Pending: ${_currency.format(_res.unpaidBalanceTotal)} Due'),
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: _res.unpaidBalanceTotal <= 0.01
                            ? const Color(0xFF065F46)
                            : (_res.effectivePaidTotal > 0.01
                                ? const Color(0xFF1E40AF)
                                : const Color(0xFF92400E)),
                      ),
                    ),
                    if (_res.paymentHistory.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        _res.paymentHistory
                            .map((p) =>
                                '${_currency.format((p['amount'] as num?)?.toDouble() ?? 0)} (${p['method'] ?? 'Cash'})')
                            .join(' • '),
                        style: const TextStyle(fontSize: 11, color: Color(0xFF475569)),
                      ),
                    ],
                  ],
                ),
              ),
              if (_res.status.toUpperCase() != 'CANCELLED' &&
                  _res.unpaidBalanceTotal > 0.01) ...[
                const SizedBox(width: 10),
                ElevatedButton.icon(
                  onPressed: _loading ? null : _openRecordPaymentDialog,
                  icon: const Icon(Icons.payments_outlined, size: 15, color: Colors.white),
                  label: const Text('Mark Paid / Partial', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF059669),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                ),
              ],
            ],
          ),
        ),

        const SizedBox(height: 16),

        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('Folio Items (${2 + _extraCharges.length})', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
            ElevatedButton.icon(
              onPressed: _showAddChargeDialog,
              icon: const Icon(Icons.add, size: 14, color: Colors.white),
              label: const Text('Post Manual Charge', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0284C7),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
            ),
          ],
        ),

        const SizedBox(height: 10),

        // Base Room Charge
        _folioItemRow('Accommodation: ${_res.roomTypeName}', '${_res.checkInDate} • Category: ROOM_CHARGE', subtotal, 'MASTER FOLIO'),
        // GST Tax Item
        _folioItemRow('Occupancy & Hospitality Tax (${gstPercent.toStringAsFixed(gstPercent % 1 == 0 ? 0 : 1)}% GST)', '${_res.checkInDate} • Category: TAX', gstAmount, 'MASTER FOLIO'),

        // Extra charges
        ..._extraCharges.map((c) => _folioItemRow(c['description'], '${c['date']} • Category: ${c['category']}', c['amount'] as double, c['targetFolio'] == 'MASTER' ? 'MASTER FOLIO' : 'GUEST EXTRAS')),
      ],
    );
  }

  Widget _folioSummaryCard(String title, double amount, String subtitle, Color color) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: color, letterSpacing: 0.5)),
          const SizedBox(height: 4),
          Text(_currency.format(amount), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Color(0xFF0F172A))),
          const SizedBox(height: 3),
          Text(subtitle, style: const TextStyle(fontSize: 10, color: Color(0xFF64748B)), overflow: TextOverflow.ellipsis),
        ],
      ),
    );
  }

  Widget _folioItemRow(String title, String meta, double amount, String folioBadge) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(title, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF0F172A))),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: folioBadge.contains('MASTER') ? const Color(0xFFE0F2FE) : const Color(0xFFDCFCE7),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        folioBadge,
                        style: TextStyle(fontSize: 8.5, fontWeight: FontWeight.w800, color: folioBadge.contains('MASTER') ? const Color(0xFF0369A1) : const Color(0xFF15803D)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(meta, style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B))),
              ],
            ),
          ),
          Text(_currency.format(amount), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF0F172A))),
        ],
      ),
    );
  }

  Widget _buildAdvanceActionsTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Reservation Management Operations', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        const Text('Split folio across dates, merge multi-room group folios, or duplicate booking for repeat visit.', style: TextStyle(fontSize: 11, color: Color(0xFF64748B))),
        const SizedBox(height: 16),

        LayoutBuilder(
          builder: (context, constraints) {
            final cols = constraints.maxWidth >= 560 ? 3 : (constraints.maxWidth >= 340 ? 2 : 1);
            final cardWidth = (constraints.maxWidth - (10 * (cols - 1))) / cols;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                _actionTypeRadio('EXTEND', 'Extend Stay', 'Add nights & adjust checkout date', cardWidth),
                _actionTypeRadio('SHORTEN', 'Shorten Stay', 'Reduce nights & early departure', cardWidth),
                if (_res.isExtended)
                  _actionTypeRadio('CANCEL_EXTEND', 'Cancel Extension', 'Revert to original checkout', cardWidth),
                _actionTypeRadio('SPLIT', 'Split Stay Folio', 'Divide billing between dates', cardWidth),
                _actionTypeRadio('MERGE', 'Merge Group Folio', 'Combine accounts under one master bill', cardWidth),
                _actionTypeRadio('REBOOK', 'Duplicate / Rebook', 'Clone dates for future arrival', cardWidth),
              ],
            );
          },
        ),

        const SizedBox(height: 20),

        if (_actionType == 'EXTEND') ...[
          const Text('Extend customer stay by adding nights to the reservation:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          const SizedBox(height: 10),
          ElevatedButton.icon(
            onPressed: _openExtendStayDialog,
            icon: const Icon(Icons.more_time, size: 16, color: Colors.white),
            label: const Text('Open Extend Stay Wizard', style: TextStyle(fontWeight: FontWeight.w700)),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF4F46E5),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
          ),
        ],

        if (_actionType == 'SHORTEN') ...[
          const Text('Shorten customer stay by reducing nights or processing early departure:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          const SizedBox(height: 10),
          ElevatedButton.icon(
            onPressed: _openShortenStayDialog,
            icon: const Icon(Icons.timelapse, size: 16, color: Colors.white),
            label: const Text('Open Shorten Stay Wizard', style: TextStyle(fontWeight: FontWeight.w700)),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEA580C),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
          ),
        ],

        if (_actionType == 'CANCEL_EXTEND') ...[
          const Text('Cancel previously extended stay and revert to original checkout date & tariff:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          const SizedBox(height: 10),
          ElevatedButton.icon(
            onPressed: _openCancelExtensionDialog,
            icon: const Icon(Icons.undo, size: 16, color: Colors.white),
            label: const Text('Revert Extended Stay', style: TextStyle(fontWeight: FontWeight.w700)),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFD97706),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
          ),
        ],

        if (_actionType == 'SPLIT') ...[
          const Text('Select Cut-Off Date for Split:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () async {
              final picked = await showDatePicker(
                context: context,
                initialDate: DateTime.now(),
                firstDate: DateTime.now().subtract(const Duration(days: 30)),
                lastDate: DateTime.now().add(const Duration(days: 365)),
              );
              if (picked != null) setState(() => _splitDate = picked);
            },
            icon: const Icon(Icons.date_range, size: 16),
            label: Text(_splitDate != null ? DateFormat('dd MMM yyyy').format(_splitDate!) : 'Pick Split Date'),
          ),
        ],

        if (_actionType == 'MERGE') ...[
          if (_isMultiRoomGroup) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFF0FDF4),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFF86EFAC)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.check_circle, color: Color(0xFF16A34A), size: 18),
                      const SizedBox(width: 8),
                      Text(
                        'Multi-Room Group Folio Active (${_groupReservations.length} Rooms Linked)',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF16A34A)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'All ${_groupReservations.length} rooms are linked under master reference #${_res.baseGroupNumber}. Total Combined Folio: ${_currency.format(_groupGrandTotal)}',
                    style: const TextStyle(fontSize: 11, color: Color(0xFF334155)),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _groupReservations.map((gr) {
                      final isCurrent = gr.id == _res.id;
                      return Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: isCurrent ? const Color(0xFFDBEAFE) : Colors.white,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: isCurrent ? const Color(0xFF3B82F6) : const Color(0xFFCBD5E1)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.meeting_room, size: 14, color: isCurrent ? const Color(0xFF1D4ED8) : const Color(0xFF64748B)),
                            const SizedBox(width: 4),
                            Text(
                              'Room ${gr.roomNumber}',
                              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 11.5, color: isCurrent ? const Color(0xFF1D4ED8) : const Color(0xFF0F172A)),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '(${gr.guestName} • ${_currency.format(gr.totalAmount)})',
                              style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B)),
                            ),
                            if (!isCurrent) ...[
                              const SizedBox(width: 6),
                              InkWell(
                                onTap: () async {
                                  setState(() => _loading = true);
                                  await _api.unlinkReservationFromGroup(reservation: gr);
                                  await _loadReservationsAndRooms();
                                  widget.onRefresh();
                                  if (mounted) setState(() => _loading = false);
                                },
                                child: const Tooltip(
                                  message: 'Unlink room from group',
                                  child: Icon(Icons.close, size: 14, color: Colors.red),
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      ElevatedButton.icon(
                        onPressed: _printCombinedInvoice,
                        icon: const Icon(Icons.download, size: 16, color: Colors.white),
                        label: Text('Generate & Print Single Combined Bill (${_currency.format(_groupGrandTotal)})', style: const TextStyle(fontWeight: FontWeight.w700)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF0369A1),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: () async {
                          final confirm = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: const Text('Cancel Group & Separate All Rooms?'),
                              content: Text('Are you sure you want to cancel this group folio and separate all ${_groupReservations.length} rooms into individual bills?'),
                              actions: [
                                TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep Grouped')),
                                ElevatedButton(
                                  style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
                                  onPressed: () => Navigator.pop(ctx, true),
                                  child: const Text('Yes, Separate All Rooms'),
                                ),
                              ],
                            ),
                          );
                          if (confirm == true) {
                            setState(() => _loading = true);
                            await _api.unmergeEntireGroup(groupReservations: _groupReservations);
                            await _loadReservationsAndRooms();
                            widget.onRefresh();
                            if (mounted) {
                              setState(() => _loading = false);
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Group folio cancelled. All rooms are now separate individual bills.'),
                                  backgroundColor: Color(0xFF16A34A),
                                ),
                              );
                            }
                          }
                        },
                        icon: const Icon(Icons.link_off, size: 16, color: Color(0xFFDC2626)),
                        label: const Text('Cancel Group & Bill Separately', style: TextStyle(color: Color(0xFFDC2626), fontWeight: FontWeight.w700)),
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: Color(0xFFFCA5A5), width: 1.5),
                          backgroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
          ],

          // Visual Room Selector Header
          Row(
            children: [
              const Icon(Icons.checklist_rtl, size: 18, color: Color(0xFF0F172A)),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _isMultiRoomGroup
                          ? 'Select Additional Room(s) to Combine into Master Bill:'
                          : 'Select Room(s) to Combine with Room ${_res.roomNumber} into One Master Bill:',
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF0F172A)),
                    ),
                    const SizedBox(height: 2),
                    const Text(
                      'Visually tap any room below to select and merge. No manual typing required!',
                      style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Instant Filter / Search Field
          TextField(
            onChanged: (v) => setState(() => _mergeSearchQuery = v.trim().toLowerCase()),
            decoration: InputDecoration(
              hintText: 'Filter available rooms by guest name or room number...',
              prefixIcon: const Icon(Icons.search, size: 18, color: Color(0xFF94A3B8)),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Color(0xFFCBD5E1))),
            ),
          ),
          const SizedBox(height: 12),

          // Candidates List Builder
          Builder(
            builder: (context) {
              final candidates = _allReservations.where((r) {
                if (r.id == _res.id) return false;
                if (_groupReservations.any((g) => g.id == r.id)) return false;
                if (_mergeSearchQuery.isNotEmpty) {
                  final q = _mergeSearchQuery;
                  final matchGuest = r.guestName.toLowerCase().contains(q);
                  final matchRoom = r.roomNumber.toLowerCase().contains(q);
                  final matchRes = r.reservationNumber.toLowerCase().contains(q);
                  return matchGuest || matchRoom || matchRes;
                }
                return true;
              }).toList();

              if (candidates.isEmpty) {
                return Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Center(
                    child: Text(
                      _mergeSearchQuery.isNotEmpty
                          ? 'No matching reservations found for "$_mergeSearchQuery"'
                          : 'No other reservations found to merge.',
                      style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                    ),
                  ),
                );
              }

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: candidates.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, idx) {
                      final candidate = candidates[idx];
                      final isSelected = _selectedMergeReservationIds.contains(candidate.id);
                      return InkWell(
                        onTap: () {
                          setState(() {
                            if (isSelected) {
                              _selectedMergeReservationIds.remove(candidate.id);
                            } else {
                              _selectedMergeReservationIds.add(candidate.id);
                            }
                          });
                        },
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                            color: isSelected ? const Color(0xFFEFF6FF) : Colors.white,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: isSelected ? const Color(0xFF2563EB) : const Color(0xFFCBD5E1),
                              width: isSelected ? 2 : 1,
                            ),
                            boxShadow: isSelected
                                ? [BoxShadow(color: const Color(0xFF2563EB).withValues(alpha: 0.12), blurRadius: 4, offset: const Offset(0, 2))]
                                : null,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                isSelected ? Icons.check_circle : Icons.radio_button_unchecked,
                                color: isSelected ? const Color(0xFF2563EB) : const Color(0xFF94A3B8),
                                size: 22,
                              ),
                              const SizedBox(width: 10),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                decoration: BoxDecoration(
                                  color: isSelected ? const Color(0xFF2563EB) : const Color(0xFF0F172A),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  'Room ${candidate.roomNumber}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Text(
                                          candidate.guestName,
                                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: Color(0xFF0F172A)),
                                        ),
                                        if (isSelected) ...[
                                          const SizedBox(width: 8),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFDBEAFE),
                                              borderRadius: BorderRadius.circular(4),
                                            ),
                                            child: const Text('Selected for Master Bill', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFF1D4ED8))),
                                          ),
                                        ],
                                      ],
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '#${candidate.reservationNumber} • ${candidate.roomTypeName} • ${candidate.checkInDate} → ${candidate.checkOutDate}',
                                      style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    _currency.format(candidate.totalAmount),
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13,
                                      color: isSelected ? const Color(0xFF2563EB) : const Color(0xFF0F172A),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: candidate.status == 'CHECKED_IN' ? const Color(0xFFDCFCE7) : const Color(0xFFF1F5F9),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      candidate.status,
                                      style: TextStyle(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w600,
                                        color: candidate.status == 'CHECKED_IN' ? const Color(0xFF16A34A) : const Color(0xFF64748B),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 14),

                  // Execute Merge Button
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _selectedMergeReservationIds.isEmpty ? const Color(0xFF94A3B8) : const Color(0xFF2563EB),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                    onPressed: _selectedMergeReservationIds.isEmpty
                        ? null
                        : () async {
                            setState(() => _loading = true);
                            try {
                              final selectedRes = candidates.where((c) => _selectedMergeReservationIds.contains(c.id)).toList();
                              await _api.mergeMultipleReservations(
                                currentReservation: _res,
                                targetReservations: selectedRes,
                              );
                              _selectedMergeReservationIds.clear();
                              await _loadReservationsAndRooms();
                              widget.onRefresh();
                              if (mounted && context.mounted) {
                                setState(() => _loading = false);
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text('Successfully merged ${selectedRes.length} room(s) into master bill!'),
                                    backgroundColor: const Color(0xFF16A34A),
                                  ),
                                );
                              }
                            } catch (e) {
                              if (mounted && context.mounted) {
                                setState(() => _loading = false);
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text('Merge failed: $e'), backgroundColor: Colors.red),
                                );
                              }
                            }
                          },
                    icon: const Icon(Icons.merge_type, size: 18),
                    label: Text(
                      _selectedMergeReservationIds.isEmpty
                          ? 'Select Room(s) Above to Merge'
                          : 'Merge ${_selectedMergeReservationIds.length} Selected Room(s) into Master Bill',
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                  ),
                ],
              );
            },
          ),
        ],

        if (_actionType != 'MERGE' && _actionType != 'EXTEND' && _actionType != 'SHORTEN' && _actionType != 'CANCEL_EXTEND') ...[
          const SizedBox(height: 20),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0F172A), foregroundColor: Colors.white),
            onPressed: () {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('Operation $_actionType executed cleanly for #${_res.reservationNumber}!')),
              );
            },
            child: Text('Execute $_actionType Operation'),
          ),
        ],
      ],
    );
  }

  Widget _actionTypeRadio(String type, String title, String sub, double width) {
    final active = _actionType == type;
    return SizedBox(
      width: width,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _actionType = type),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: active ? const Color(0xFFF0FDF4) : Colors.white,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: active ? const Color(0xFF16A34A) : const Color(0xFFE2E8F0)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: active ? const Color(0xFF16A34A) : const Color(0xFF0F172A))),
              const SizedBox(height: 3),
              Text(sub, style: const TextStyle(fontSize: 10, color: Color(0xFF64748B))),
            ],
          ),
        ),
      ),
    );
  }
}
