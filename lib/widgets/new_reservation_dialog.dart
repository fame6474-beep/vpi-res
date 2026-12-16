import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/models.dart';
import '../services/api_service.dart';
import '../services/audit_service.dart';
import '../services/auth_service.dart';
import '../services/config_service.dart';
import '../utils/camera_helper.dart';
import 'guest_photo_viewer.dart';
import 'document_preview_dialog.dart';

class _AdditionalGuestEntry {
  final String id;
  final TextEditingController nameController;
  final TextEditingController idNumberController;
  String idType;
  String? frontUrl;
  String? backUrl;
  String? frontFileName;
  String? backFileName;
  Uint8List? frontBytes;
  Uint8List? backBytes;
  bool uploadingFront = false;
  bool uploadingBack = false;

  _AdditionalGuestEntry({
    required this.id,
    String initialName = '',
    String initialIdNumber = '',
  })  : idType = 'Aadhaar Card',
        nameController = TextEditingController(text: initialName),
        idNumberController = TextEditingController(text: initialIdNumber);

  void dispose() {
    nameController.dispose();
    idNumberController.dispose();
  }

  GuestIdProof toGuestIdProof() {
    return GuestIdProof(
      id: id,
      guestName: nameController.text.trim().isNotEmpty
          ? nameController.text.trim()
          : 'Additional Guest',
      idType: idType,
      idNumber: idNumberController.text.trim(),
      frontUrl: frontUrl,
      backUrl: backUrl,
    );
  }
}

class NewReservationDialog extends StatefulWidget {
  final VoidCallback? onBookingCreated;
  final String? initialRoomNumber;
  final String? initialRoomType;
  final bool isWalkIn;

  const NewReservationDialog({
    super.key,
    this.onBookingCreated,
    this.initialRoomNumber,
    this.initialRoomType,
    this.isWalkIn = false,
  });

  @override
  State<NewReservationDialog> createState() => _NewReservationDialogState();
}

class _NewReservationDialogState extends State<NewReservationDialog> {
  final ApiService _api = ApiService();
  final ConfigService _config = ConfigService();
  final DateFormat _dateFormat = DateFormat('yyyy-MM-dd');
  final DateFormat _displayFormat = DateFormat('dd MMM yyyy');

  // Selected Room
  String _selectedRoomType = 'Deluxe AC Room';
  String _selectedRoomNumber = '';
  final Set<String> _selectedRoomNumbers = <String>{};
  bool _multiRoomMode = false;
  int _adults = 2;
  int _children = 0;

  // Reservations for checking availability
  List<Reservation> _reservations = [];
  bool _loadingReservations = false;

  // Future Booking Dates
  late DateTime _checkInDate;
  late DateTime _checkOutDate;

  // Pricing & Front Desk Rate Override
  double _customNightlyRate = 2000.0;
  double _extraSurcharge = 0.0;
  bool _isReducedInput = false;
  final TextEditingController _rateController = TextEditingController();
  final TextEditingController _surchargeController = TextEditingController(text: '0');
  String _surchargeReason = 'Front Desk Markup';

  // Guest Details & Channels
  String _selectedChannel = 'DIRECT';
  String _paymentStatus = 'PAID';
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _notesController = TextEditingController();
  String _idScanType = 'Aadhaar Card';
  final TextEditingController _idNumberController = TextEditingController();

  // Front ID Scan
  String? _idScanUrl;
  String? _uploadedFileName;
  Uint8List? _uploadedFileBytes;
  bool _uploadingId = false;
  bool _idUploadError = false;

  // Back ID Scan
  String? _idScanBackUrl;
  String? _uploadedBackFileName;
  Uint8List? _uploadedBackFileBytes;
  bool _uploadingBackId = false;

  // Additional Group Guests (Group / Multi-guest bookings)
  final List<_AdditionalGuestEntry> _additionalGuests = [];

  String? _guestPhotoUrl;
  String? _photoFileName;
  Uint8List? _photoFileBytes;
  bool _uploadingPhoto = false;
  bool _saving = false;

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

  List<Room> _getRoomsForType(String typeName) {
    final list = _allRooms.where((r) => _matchesCategory(r, typeName)).toList();
    list.sort((a, b) => a.roomNumber.compareTo(b.roomNumber));
    return list;
  }

  bool _isRoomAvailable(Room room, DateTime checkIn, DateTime checkOut) {
    if (room.status.toUpperCase() == 'MAINTENANCE') {
      return false;
    }

    final inStr = _dateFormat.format(checkIn);
    final outStr = _dateFormat.format(checkOut);
    final todayStr = _dateFormat.format(DateTime.now());

    // If checkIn is today or past, and room is currently marked OCCUPIED in database
    if (inStr.compareTo(todayStr) <= 0 && room.status.toUpperCase() == 'OCCUPIED') {
      return false;
    }

    for (final res in _reservations) {
      final st = res.status.toUpperCase();
      if (st == 'CANCELLED' || st == 'NO_SHOW' || st == 'CHECKED_OUT') continue;
      if (res.roomNumber.trim().toLowerCase() == room.roomNumber.trim().toLowerCase()) {
        final overlap = res.checkInDate.compareTo(outStr) < 0 && res.checkOutDate.compareTo(inStr) > 0;
        if (overlap) {
          return false;
        }
      }
    }
    return true;
  }

  String _getRoomUnavailableReason(Room room, DateTime checkIn, DateTime checkOut) {
    if (room.status.toUpperCase() == 'MAINTENANCE') {
      return 'Maintenance';
    }

    final inStr = _dateFormat.format(checkIn);
    final outStr = _dateFormat.format(checkOut);
    final todayStr = _dateFormat.format(DateTime.now());

    if (inStr.compareTo(todayStr) <= 0 && room.status.toUpperCase() == 'OCCUPIED') {
      return 'Currently Occupied';
    }

    for (final res in _reservations) {
      final st = res.status.toUpperCase();
      if (st == 'CANCELLED' || st == 'NO_SHOW' || st == 'CHECKED_OUT') continue;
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

  void _revalidateRoomSelection() {
    if (_multiRoomMode) {
      final unavailableRooms = <String>[];
      _selectedRoomNumbers.removeWhere((rNum) {
        final roomObj = _allRooms.firstWhere(
          (r) => r.roomNumber == rNum,
          orElse: () => Room(id: '', roomNumber: rNum, floor: 1, status: 'CLEAN', roomTypeName: _selectedRoomType, basePrice: _customNightlyRate),
        );
        final avail = _isRoomAvailable(roomObj, _checkInDate, _checkOutDate);
        if (!avail) unavailableRooms.add(rNum);
        return !avail;
      });
      if (unavailableRooms.isNotEmpty) {
        _selectedRoomNumber = _selectedRoomNumbers.isNotEmpty ? _selectedRoomNumbers.first : '';
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Room(s) ${unavailableRooms.join(", ")} unavailable for the selected dates and deselected. Please pick available room(s) manually.'),
              duration: const Duration(seconds: 4),
              backgroundColor: const Color(0xFFD97706),
            ),
          );
        }
      }
      return;
    }

    // Do not auto-assign a room if none has been selected yet.
    if (_selectedRoomNumber.isEmpty) return;

    final currentRoomObj = _allRooms.firstWhere(
      (r) => r.roomNumber == _selectedRoomNumber,
      orElse: () => Room(id: '', roomNumber: _selectedRoomNumber, floor: 1, status: 'CLEAN', roomTypeName: _selectedRoomType, basePrice: _customNightlyRate),
    );

    final isCurrentAvail = _isRoomAvailable(currentRoomObj, _checkInDate, _checkOutDate);
    if (!isCurrentAvail) {
      final prev = _selectedRoomNumber;
      _selectedRoomNumber = '';
      _selectedRoomNumbers.clear();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Room $prev is unavailable for the selected dates. Please select an available room manually.'),
            duration: const Duration(seconds: 4),
            backgroundColor: const Color(0xFFD97706),
          ),
        );
      }
    }
  }

  void _onRoomNumberSelected(Room rm) {
    setState(() {
      if (_multiRoomMode) {
        if (_selectedRoomNumbers.contains(rm.roomNumber)) {
          if (_selectedRoomNumbers.length > 1) {
            _selectedRoomNumbers.remove(rm.roomNumber);
          }
        } else {
          _selectedRoomNumbers.add(rm.roomNumber);
        }
        _selectedRoomNumber = _selectedRoomNumbers.first;
      } else {
        _selectedRoomNumbers.clear();
        _selectedRoomNumbers.add(rm.roomNumber);
        _selectedRoomNumber = rm.roomNumber;
      }

      if (!_matchesCategory(rm, _selectedRoomType)) {
        final matchingCategory = _rooms.firstWhere(
          (r) => _matchesCategory(rm, r['type']),
          orElse: () => {'type': rm.roomTypeName, 'price': rm.basePrice},
        );
        _selectedRoomType = matchingCategory['type'];
        _customNightlyRate = (matchingCategory['price'] as num).toDouble();
        _rateController.text = _customNightlyRate.toInt().toString();
      }
    });
  }

  List<Map<String, dynamic>> get _rooms {
    final liveCatalog = _config.roomCatalog;
    final liveRooms = _allRooms;
    if (liveCatalog.isNotEmpty) {
      return liveCatalog.map((rt) {
        final catRooms = liveRooms.where((rm) => _matchesCategory(rm, rt.name)).toList();
        final availRooms = catRooms.where((rm) => _isRoomAvailable(rm, _checkInDate, _checkOutDate)).toList();
        final roomNum = availRooms.isNotEmpty
            ? availRooms.first.roomNumber
            : (catRooms.isNotEmpty ? catRooms.first.roomNumber : '101');
        return {
          'type': rt.name,
          'roomNumber': roomNum,
          'price': rt.price,
          'image': rt.imageUrl,
          'tag': '${availRooms.length} of ${catRooms.length} Available • Max ${rt.maxOccupancy} Guests',
          'availCount': availRooms.length,
          'totalCount': catRooms.length,
        };
      }).toList();
    }
    return _fallbackRooms;
  }

  List<Map<String, String>> get _channels {
    final active = _config.activeChannels;
    if (active.isNotEmpty) {
      return active
          .map((c) => {
                'code': c.code,
                'name': c.name,
                'sub': '${(c.commissionRate * 100).round()}% Comm',
              })
          .toList();
    }
    return _fallbackChannels;
  }

  final List<Map<String, dynamic>> _fallbackRooms = [
    {
      'type': 'Deluxe AC Room',
      'roomNumber': '201',
      'price': 2000.0,
      'image': 'https://images.unsplash.com/photo-1590490360182-c33d57733427?auto=format&fit=crop&w=600&q=80',
      'tag': 'King Bed • Air Conditioned • Balcony',
    },
    {
      'type': 'Deluxe Non-AC Room',
      'roomNumber': '101',
      'price': 1700.0,
      'image': 'https://images.unsplash.com/photo-1566073771259-6a8506099945?auto=format&fit=crop&w=600&q=80',
      'tag': 'King Bed • Naturally Ventilated • Veranda',
    },
  ];

  final List<Map<String, String>> _fallbackChannels = [
    {'code': 'DIRECT', 'name': 'Direct Walk-In', 'sub': '0% Commission'},
    {'code': 'BOOKING_COM', 'name': 'Booking.com', 'sub': '15% Comm'},
    {'code': 'AGODA', 'name': 'Agoda', 'sub': '16% Comm'},
    {'code': 'AIRBNB', 'name': 'Airbnb', 'sub': '14% Comm'},
  ];

  @override
  void initState() {
    super.initState();
    // Default check-in: today, check-out: 1 day later for walk-in, 2 days for future booking
    final now = DateTime.now();
    _checkInDate = DateTime(now.year, now.month, now.day);
    _checkOutDate = _checkInDate.add(Duration(days: widget.isWalkIn ? 1 : 2));

    if (widget.initialRoomType != null && widget.initialRoomType!.isNotEmpty) {
      _selectedRoomType = widget.initialRoomType!;
    } else if (_rooms.isNotEmpty) {
      _selectedRoomType = _rooms.first['type'];
    }

    _selectedRoomNumbers.clear();
    if (widget.initialRoomNumber != null && widget.initialRoomNumber!.isNotEmpty) {
      _selectedRoomNumber = widget.initialRoomNumber!;
      _selectedRoomNumbers.add(_selectedRoomNumber);
    } else {
      _selectedRoomNumber = '';
    }

    if (_rooms.isNotEmpty) {
      final matchingRoom = _rooms.firstWhere(
        (r) => r['type'] == _selectedRoomType,
        orElse: () => _rooms.first,
      );
      _customNightlyRate = (matchingRoom['price'] as num).toDouble();
    }
    _rateController.text = _customNightlyRate.toInt().toString();

    _loadInitialData();
  }

  Future<void> _loadInitialData() async {
    setState(() => _loadingReservations = true);
    try {
      await _config.refresh();
      final reservations = await _api.getReservations();
      if (mounted) {
        setState(() {
          _reservations = reservations;
          _loadingReservations = false;
          _revalidateRoomSelection();
          if (!_channels.any((c) => c['code'] == _selectedChannel) && _channels.isNotEmpty) {
            _selectedChannel = _channels.first['code']!;
          }
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingReservations = false);
    }
  }

  @override
  void dispose() {
    _rateController.dispose();
    _surchargeController.dispose();
    _nameController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _notesController.dispose();
    _idNumberController.dispose();
    for (final g in _additionalGuests) {
      g.dispose();
    }
    super.dispose();
  }

  int get _nightsCount {
    final diff = _checkOutDate.difference(_checkInDate).inDays;
    return diff > 0 ? diff : 1;
  }

  double get _baseRoomPrice {
    final selected = _rooms.firstWhere(
      (r) => r['type'] == _selectedRoomType,
      orElse: () => _rooms[0],
    );
    return (selected['price'] as num).toDouble();
  }

  bool get _canEditBookingRate {
    final role = AuthService().currentUser.role;
    if (role == UserRole.managerAdmin) return true;
    if (role == UserRole.manager) return AuthService().canEditPrices;
    return false;
  }

  void _onRoomSelected(Map<String, dynamic> room) {
    setState(() {
      _selectedRoomType = room['type'];
      final catRooms = _getRoomsForType(room['type']);
      final avail = catRooms.where((r) => _isRoomAvailable(r, _checkInDate, _checkOutDate)).toList();
      if (_multiRoomMode) {
        _selectedRoomNumber = _selectedRoomNumbers.isNotEmpty ? _selectedRoomNumbers.first : '';
      } else {
        if (_selectedRoomNumber.isNotEmpty && avail.any((r) => r.roomNumber == _selectedRoomNumber)) {
          // Keep current room if still valid and available in this category
        } else {
          _selectedRoomNumber = '';
          _selectedRoomNumbers.clear();
        }
      }
      _customNightlyRate = (room['price'] as num).toDouble();
      _rateController.text = _customNightlyRate.toInt().toString();
    });
  }

  double _calculateSubtotal() {
    double roomTotal = 0.0;
    for (final rNum in _selectedRoomNumbers) {
      final rObj = _allRooms.firstWhere(
        (r) => r.roomNumber == rNum,
        orElse: () => Room(id: '', roomNumber: rNum, floor: 1, status: 'CLEAN', roomTypeName: _selectedRoomType, basePrice: _customNightlyRate),
      );
      final rate = (_customNightlyRate != _baseRoomPrice && _selectedRoomNumbers.length == 1)
          ? _customNightlyRate
          : rObj.basePrice;
      roomTotal += rate;
    }
    return (roomTotal * _nightsCount) + _extraSurcharge;
  }

  double _calculateGST() {
    return _config.calculateTax(_calculateSubtotal());
  }

  double _calculateTotal() {
    return _config.calculateGrossTotal(_calculateSubtotal());
  }

  Future<void> _selectCheckInDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _checkInDate,
      firstDate: DateTime(2025, 1, 1),
      lastDate: DateTime(2030, 12, 31),
      helpText: 'SELECT FUTURE CHECK-IN DATE',
      confirmText: 'SET CHECK-IN',
    );
    if (picked != null && mounted) {
      setState(() {
        _checkInDate = picked;
        if (!_checkOutDate.isAfter(_checkInDate)) {
          _checkOutDate = _checkInDate.add(const Duration(days: 1));
        }
        _revalidateRoomSelection();
      });
    }
  }

  Future<void> _selectCheckOutDate() async {
    final minDate = _checkInDate.add(const Duration(days: 1));
    final initial = _checkOutDate.isAfter(_checkInDate) ? _checkOutDate : minDate;

    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: minDate,
      lastDate: DateTime(2030, 12, 31),
      helpText: 'SELECT FUTURE CHECK-OUT DATE',
      confirmText: 'SET CHECK-OUT',
    );
    if (picked != null && mounted) {
      setState(() {
        _checkOutDate = picked;
        _revalidateRoomSelection();
      });
    }
  }

  Future<void> _pickAndUploadId({bool isBack = false}) async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['jpg', 'jpeg', 'png', 'pdf'],
      );
      if (file == null || !mounted) return;
      setState(() {
        if (isBack) {
          _uploadingBackId = true;
        } else {
          _uploadingId = true;
          _idUploadError = false;
        }
      });

      final bytes = await file.readAsBytes();
      final guestName = _nameController.text.trim().isNotEmpty ? _nameController.text.trim() : 'Guest';
      final guestEmail = _emailController.text.trim();

      final resp = await _api.uploadIdScan(
        bytes: bytes,
        fileName: file.name,
        guestName: guestName,
        guestEmail: guestEmail,
        docType: '$_idScanType (${isBack ? "Back" : "Front"})',
      );

      if (!mounted) return;
      if (resp['success'] == true) {
        final url = resp['scan']?['url'] ?? resp['url'] ?? '';
        setState(() {
          if (isBack) {
            _uploadedBackFileName = file.name;
            _uploadedBackFileBytes = bytes;
            _idScanBackUrl = url.toString();
            _uploadingBackId = false;
          } else {
            _uploadedFileName = file.name;
            _uploadedFileBytes = bytes;
            _idScanUrl = url.toString();
            _uploadingId = false;
            _idUploadError = false;
          }
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('ID Proof ${isBack ? "Back Side" : "Front Side"} "${file.name}" uploaded successfully!'),
            backgroundColor: const Color(0xFF16A34A),
            duration: const Duration(seconds: 2),
          ),
        );
      } else {
        setState(() {
          if (isBack) {
            _uploadingBackId = false;
          } else {
            _uploadingId = false;
          }
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Upload failed: ${resp['error'] ?? 'Unknown error'}'),
            backgroundColor: const Color(0xFFDC2626),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        if (isBack) {
          _uploadingBackId = false;
        } else {
          _uploadingId = false;
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not open file picker: $e'),
          backgroundColor: const Color(0xFFDC2626),
        ),
      );
    }
  }

  void _clearUploadedId({bool isBack = false}) {
    setState(() {
      if (isBack) {
        _uploadedBackFileName = null;
        _uploadedBackFileBytes = null;
        _idScanBackUrl = null;
      } else {
        _uploadedFileName = null;
        _uploadedFileBytes = null;
        _idScanUrl = null;
        _idUploadError = false;
      }
    });
  }

  void _addAdditionalGuest() {
    setState(() {
      _additionalGuests.add(_AdditionalGuestEntry(
        id: 'guest_${DateTime.now().millisecondsSinceEpoch}_${_additionalGuests.length + 1}',
        initialName: '',
      ));
    });
  }

  void _removeAdditionalGuest(int index) {
    setState(() {
      final item = _additionalGuests.removeAt(index);
      item.dispose();
    });
  }

  Future<void> _pickAndUploadAdditionalGuestId(_AdditionalGuestEntry guest, {bool isBack = false}) async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['jpg', 'jpeg', 'png', 'pdf'],
      );
      if (file == null || !mounted) return;

      setState(() {
        if (isBack) {
          guest.uploadingBack = true;
        } else {
          guest.uploadingFront = true;
        }
      });

      final bytes = await file.readAsBytes();

      final guestName = guest.nameController.text.trim().isNotEmpty
          ? guest.nameController.text.trim()
          : (_nameController.text.trim().isNotEmpty ? '${_nameController.text.trim()} (Group Member)' : 'Group Guest');

      final resp = await _api.uploadIdScan(
        bytes: bytes,
        fileName: file.name,
        guestName: guestName,
        guestEmail: _emailController.text.trim(),
        docType: '${guest.idType} (${isBack ? "Back" : "Front"})',
      );

      if (!mounted) return;
      if (resp['success'] == true) {
        final url = resp['scan']?['url'] ?? resp['url'] ?? '';
        setState(() {
          if (isBack) {
            guest.backFileName = file.name;
            guest.backBytes = bytes;
            guest.backUrl = url.toString();
            guest.uploadingBack = false;
          } else {
            guest.frontFileName = file.name;
            guest.frontBytes = bytes;
            guest.frontUrl = url.toString();
            guest.uploadingFront = false;
          }
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('$guestName ID ${isBack ? "Back Side" : "Front Side"} uploaded successfully!'),
            backgroundColor: const Color(0xFF16A34A),
            duration: const Duration(seconds: 2),
          ),
        );
      } else {
        setState(() {
          if (isBack) {
            guest.uploadingBack = false;
          } else {
            guest.uploadingFront = false;
          }
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Upload failed: ${resp['error'] ?? 'Unknown error'}'),
            backgroundColor: const Color(0xFFDC2626),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        if (isBack) {
          guest.uploadingBack = false;
        } else {
          guest.uploadingFront = false;
        }
      });
    }
  }

  void _clearAdditionalGuestId(_AdditionalGuestEntry guest, {bool isBack = false}) {
    setState(() {
      if (isBack) {
        guest.backFileName = null;
        guest.backBytes = null;
        guest.backUrl = null;
      } else {
        guest.frontFileName = null;
        guest.frontBytes = null;
        guest.frontUrl = null;
      }
    });
  }

  Widget _buildIdUploadCard({
    required String title,
    required String subtitle,
    required String? fileName,
    required String? fileUrl,
    required Uint8List? fileBytes,
    required bool isLoading,
    required bool hasError,
    required bool isBack,
    VoidCallback? onUpload,
    VoidCallback? onClear,
    VoidCallback? onPreview,
  }) {
    final hasFile = fileUrl != null || fileBytes != null;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: hasFile
            ? const Color(0xFFF0FDF4)
            : (hasError ? const Color(0xFFFEF2F2) : const Color(0xFFF8FAFC)),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: hasFile
              ? const Color(0xFF86EFAC)
              : (hasError ? const Color(0xFFDC2626) : const Color(0xFFCBD5E1)),
          width: hasError ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                hasFile
                    ? Icons.check_circle
                    : (isBack ? Icons.flip_to_back : Icons.flip_to_front),
                size: 16,
                color: hasFile
                    ? const Color(0xFF16A34A)
                    : (hasError ? const Color(0xFFDC2626) : const Color(0xFF2563EB)),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.bold,
                    color: hasError ? const Color(0xFFDC2626) : const Color(0xFF1E293B),
                  ),
                ),
              ),
              if (hasFile && fileUrl != null && fileUrl.isNotEmpty) ...[
                InkWell(
                  onTap: onPreview ?? () {
                    final guestName = _nameController.text.trim().isNotEmpty
                        ? _nameController.text.trim()
                        : 'Guest';
                    DocumentPreviewDialog.show(
                      context,
                      url: isBack ? (_idScanUrl ?? fileUrl) : fileUrl,
                      backUrl: isBack ? fileUrl : _idScanBackUrl,
                      docType: '$_idScanType (${isBack ? "Back Side" : "Front Side"})',
                      guestName: guestName,
                      initialBack: isBack,
                    );
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFFDBEAFE),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.visibility, size: 12, color: Color(0xFF1D4ED8)),
                        SizedBox(width: 3),
                        Text('View', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF1D4ED8))),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: const TextStyle(fontSize: 10, color: Color(0xFF64748B)),
          ),
          const SizedBox(height: 8),
          if (!hasFile) ...[
            InkWell(
              onTap: isLoading ? null : (onUpload ?? () => _pickAndUploadId(isBack: isBack)),
              borderRadius: BorderRadius.circular(6),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                decoration: BoxDecoration(
                  color: hasError ? const Color(0xFFFEE2E2) : const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: hasError ? const Color(0xFFDC2626) : const Color(0xFF93C5FD),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (isLoading)
                      const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF2563EB)),
                      )
                    else
                      Icon(
                        Icons.cloud_upload_outlined,
                        size: 16,
                        color: hasError ? const Color(0xFFDC2626) : const Color(0xFF2563EB),
                      ),
                    const SizedBox(width: 6),
                    Text(
                      isLoading ? 'Uploading...' : 'Upload File (JPG, PNG, PDF)',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: hasError ? const Color(0xFFDC2626) : const Color(0xFF1D4ED8),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (hasError) ...[
              const SizedBox(height: 4),
              const Row(
                children: [
                  Icon(Icons.error_outline, size: 12, color: Color(0xFFDC2626)),
                  SizedBox(width: 4),
                  Text(
                    'Mandatory: ID front side required',
                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFFDC2626)),
                  ),
                ],
              ),
            ],
          ] else ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: const Color(0xFFBBF7D0)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.description_outlined, size: 16, color: Color(0xFF16A34A)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      fileName ?? (isBack ? 'Back ID Attached' : 'Front ID Attached'),
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF14532D),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: isLoading ? null : (onUpload ?? () => _pickAndUploadId(isBack: isBack)),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text('Replace', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: Color(0xFF2563EB))),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    icon: const Icon(Icons.delete_outline, size: 16, color: Color(0xFFDC2626)),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    tooltip: 'Remove',
                    onPressed: onClear ?? () => _clearUploadedId(isBack: isBack),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAdditionalGuestCard(_AdditionalGuestEntry guest, int index) {
    return Container(
      margin: const EdgeInsets.only(top: 10),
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
                  Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      color: const Color(0xFFEFF6FF),
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(color: const Color(0xFFBFDBFE)),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      '${index + 2}',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF2563EB)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Guest #${index + 2} Details & ID Proof',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF1E293B)),
                  ),
                ],
              ),
              IconButton(
                icon: const Icon(Icons.delete_outline, size: 18, color: Color(0xFFDC2626)),
                tooltip: 'Remove Guest #${index + 2}',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                onPressed: () => _removeAdditionalGuest(index),
              ),
            ],
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth > 550;
              final nameField = TextField(
                controller: guest.nameController,
                style: const TextStyle(fontSize: 12),
                decoration: InputDecoration(
                  labelText: 'Guest #${index + 2} Full Name *',
                  hintText: 'e.g. John Doe',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                ),
              );
              final typeField = DropdownButtonFormField<String>(
                value: guest.idType,
                decoration: InputDecoration(
                  labelText: 'ID Type',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                ),
                style: const TextStyle(fontSize: 11.5, color: Color(0xFF131B2E)),
                items: const [
                  DropdownMenuItem(value: 'Aadhaar Card', child: Text('Aadhaar Card')),
                  DropdownMenuItem(value: 'Passport', child: Text('Passport')),
                  DropdownMenuItem(value: 'Driving License', child: Text('Driving License')),
                  DropdownMenuItem(value: 'Voter ID', child: Text('Voter ID')),
                  DropdownMenuItem(value: 'Government ID', child: Text('Other Govt ID')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => guest.idType = v);
                },
              );
              final numField = TextField(
                controller: guest.idNumberController,
                style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
                decoration: InputDecoration(
                  labelText: 'ID Number (Optional)',
                  hintText: 'e.g. 12-digit Aadhaar / Passport',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                ),
              );

              if (isWide) {
                return Row(
                  children: [
                    Expanded(flex: 3, child: nameField),
                    const SizedBox(width: 8),
                    Expanded(flex: 2, child: typeField),
                    const SizedBox(width: 8),
                    Expanded(flex: 3, child: numField),
                  ],
                );
              } else {
                return Column(
                  children: [
                    nameField,
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(child: typeField),
                        const SizedBox(width: 8),
                        Expanded(child: numField),
                      ],
                    ),
                  ],
                );
              }
            },
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, constraints) {
              final isDual = constraints.maxWidth > 520;
              final frontCard = _buildIdUploadCard(
                title: '${guest.idType} Front Side',
                subtitle: 'Photo & Document Details',
                fileName: guest.frontFileName,
                fileUrl: guest.frontUrl,
                fileBytes: guest.frontBytes,
                isLoading: guest.uploadingFront,
                hasError: false,
                isBack: false,
                onUpload: () => _pickAndUploadAdditionalGuestId(guest, isBack: false),
                onClear: () => _clearAdditionalGuestId(guest, isBack: false),
                onPreview: () {
                  final name = guest.nameController.text.trim().isNotEmpty
                      ? guest.nameController.text.trim()
                      : 'Guest #${index + 2}';
                  DocumentPreviewDialog.show(
                    context,
                    url: guest.frontUrl ?? '',
                    backUrl: guest.backUrl,
                    docType: '${guest.idType} (Front Side)',
                    guestName: name,
                    initialBack: false,
                  );
                },
              );
              final backCard = _buildIdUploadCard(
                title: '${guest.idType} Back Side',
                subtitle: 'Address & QR Code Details',
                fileName: guest.backFileName,
                fileUrl: guest.backUrl,
                fileBytes: guest.backBytes,
                isLoading: guest.uploadingBack,
                hasError: false,
                isBack: true,
                onUpload: () => _pickAndUploadAdditionalGuestId(guest, isBack: true),
                onClear: () => _clearAdditionalGuestId(guest, isBack: true),
                onPreview: () {
                  final name = guest.nameController.text.trim().isNotEmpty
                      ? guest.nameController.text.trim()
                      : 'Guest #${index + 2}';
                  DocumentPreviewDialog.show(
                    context,
                    url: guest.frontUrl ?? (guest.backUrl ?? ''),
                    backUrl: guest.backUrl,
                    docType: '${guest.idType} (Back Side)',
                    guestName: name,
                    initialBack: true,
                  );
                },
              );

              if (isDual) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: frontCard),
                    const SizedBox(width: 8),
                    Expanded(child: backCard),
                  ],
                );
              } else {
                return Column(
                  children: [
                    frontCard,
                    const SizedBox(height: 8),
                    backCard,
                  ],
                );
              }
            },
          ),
        ],
      ),
    );
  }

  Future<void> _capturePhotoWithCamera() async {
    try {
      final res = await CameraHelper.captureWithCamera(context);
      if (res == null || !mounted) return;
      setState(() => _uploadingPhoto = true);

      final guestName = _nameController.text.trim().isNotEmpty ? _nameController.text.trim() : 'Guest';
      final guestEmail = _emailController.text.trim();

      final resp = await _api.uploadIdScan(
        bytes: res.bytes,
        fileName: res.fileName,
        guestName: guestName,
        guestEmail: guestEmail,
        docType: 'CLIENT_PORTRAIT',
      );

      if (!mounted) return;
      if (resp['success'] == true) {
        final url = resp['scan']?['url'] ?? resp['url'] ?? res.dataUri ?? '';
        setState(() {
          _photoFileName = res.fileName;
          _photoFileBytes = res.bytes;
          _guestPhotoUrl = url.toString();
          _uploadingPhoto = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Client photo captured with camera!'),
            backgroundColor: Color(0xFF16A34A),
            duration: Duration(seconds: 2),
          ),
        );
      } else {
        setState(() => _uploadingPhoto = false);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _uploadingPhoto = false);
    }
  }

  Future<void> _pickAndUploadPhotoFile() async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['jpg', 'jpeg', 'png', 'webp'],
      );
      if (file == null || !mounted) return;
      setState(() => _uploadingPhoto = true);

      final bytes = await file.readAsBytes();
      final guestName = _nameController.text.trim().isNotEmpty ? _nameController.text.trim() : 'Guest';
      final guestEmail = _emailController.text.trim();

      final resp = await _api.uploadIdScan(
        bytes: bytes,
        fileName: file.name,
        guestName: guestName,
        guestEmail: guestEmail,
        docType: 'CLIENT_PORTRAIT',
      );

      if (!mounted) return;
      if (resp['success'] == true) {
        final url = resp['scan']?['url'] ?? resp['url'] ?? '';
        setState(() {
          _photoFileName = file.name;
          _photoFileBytes = bytes;
          _guestPhotoUrl = url.toString();
          _uploadingPhoto = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Client photo "${file.name}" attached successfully!'),
            backgroundColor: const Color(0xFF16A34A),
            duration: const Duration(seconds: 2),
          ),
        );
      } else {
        setState(() => _uploadingPhoto = false);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _uploadingPhoto = false);
    }
  }

  void _clearUploadedPhoto() {
    setState(() {
      _photoFileName = null;
      _photoFileBytes = null;
      _guestPhotoUrl = null;
    });
  }

  Future<void> _handleConfirm() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter guest full name'),
          backgroundColor: Color(0xFFBA1A1A),
        ),
      );
      return;
    }

    final phone = _phoneController.text.trim();
    final digitsOnly = phone.replaceAll(RegExp(r'[^0-9]'), '');
    if (phone.isEmpty || digitsOnly.length < 10 || !RegExp(r'^[0-9+\-\s()]{7,20}$').hasMatch(phone)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter a valid 10+ digit mobile phone number (digits only, optional +91 / - / spaces).'),
          backgroundColor: Color(0xFFBA1A1A),
        ),
      );
      return;
    }

    final email = _emailController.text.trim();
    if (email.isNotEmpty && !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter a valid email address (e.g. guest@example.com) or leave blank.'),
          backgroundColor: Color(0xFFBA1A1A),
        ),
      );
      return;
    }

    // MANDATORY ID PROOF ENFORCEMENT
    if (_idScanUrl == null && _uploadedFileBytes == null) {
      setState(() => _idUploadError = true);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('ID Proof Mandatory: Please upload guest ID proof (Aadhaar, Passport, DL, or Voter ID) before confirming booking.'),
          backgroundColor: Color(0xFFDC2626),
          duration: Duration(seconds: 4),
        ),
      );
      return;
    }

    final rawTypedRate = double.tryParse(_rateController.text);
    if (!_config.allowRateReduction &&
        (_customNightlyRate < _baseRoomPrice || (rawTypedRate != null && rawTypedRate < _baseRoomPrice))) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Amount reduction is strictly prohibited. Minimum allowable rate is standard catalog rate ₹${_baseRoomPrice.toInt()}/night.'),
          backgroundColor: const Color(0xFFBA1A1A),
        ),
      );
      return;
    }

    if (_selectedRoomNumbers.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Room Selection Required: Please tap an available room number before confirming booking.'),
          backgroundColor: Color(0xFFDC2626),
          duration: Duration(seconds: 4),
        ),
      );
      return;
    }

    for (final rNum in _selectedRoomNumbers) {
      final selectedRoomObj = _allRooms.firstWhere(
        (r) => r.roomNumber == rNum,
        orElse: () => Room(id: '', roomNumber: rNum, floor: 1, status: 'CLEAN', roomTypeName: _selectedRoomType, basePrice: _customNightlyRate),
      );
      if (!_isRoomAvailable(selectedRoomObj, _checkInDate, _checkOutDate)) {
        final reason = _getRoomUnavailableReason(selectedRoomObj, _checkInDate, _checkOutDate);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Room $rNum is not available for the selected dates: $reason. Please select an available room.'),
            backgroundColor: const Color(0xFFDC2626),
            duration: const Duration(seconds: 4),
          ),
        );
        return;
      }
    }

    final total = _calculateTotal();
    final sortedSelected = _selectedRoomNumbers.toList()..sort();
    final roomSummary = sortedSelected.map((r) => 'Room $r').join(', ');
    final confirmedSave = await showDialog<bool>(
      context: context,
      builder: (cCtx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            const Icon(Icons.verified_outlined, color: Color(0xFF2563EB), size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                widget.isWalkIn ? 'Confirm Walk-In Room & Details' : 'Confirm Booking Room & Details',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFEFF6FF),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFF93C5FD)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('ASSIGNED ROOM(S)', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: Color(0xFF1D4ED8), letterSpacing: 0.5)),
                  const SizedBox(height: 3),
                  Text(
                    '$roomSummary • $_selectedRoomType',
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: Color(0xFF0F172A)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text('Guest: $name ($phone)', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Color(0xFF1E293B))),
            const SizedBox(height: 4),
            Text(
              'Stay: ${_displayFormat.format(_checkInDate)} → ${_displayFormat.format(_checkOutDate)} ($_nightsCount Night${_nightsCount > 1 ? "s" : ""})',
              style: const TextStyle(fontSize: 12, color: Color(0xFF475569)),
            ),
            const SizedBox(height: 4),
            Text(
              'Total: ₹${total.toInt()} • Payment: $_paymentStatus',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF059669)),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(cCtx, false),
            child: const Text('Go Back & Change', style: TextStyle(color: Color(0xFF475569))),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.pop(cCtx, true),
            icon: const Icon(Icons.check_circle, size: 16),
            label: Text(widget.isWalkIn ? 'Confirm Walk-In' : 'Confirm Booking'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF2563EB),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
          ),
        ],
      ),
    );
    if (confirmedSave != true) return;
    if (!mounted) return;

    setState(() => _saving = true);
    final customNotes = <String>[];
    if (_selectedRoomNumbers.length > 1) {
      customNotes.add('Multi-Room Booking: ${_selectedRoomNumbers.length} Rooms (${_selectedRoomNumbers.join(', ')})');
    }
    if (_customNightlyRate != _baseRoomPrice) {
      customNotes.add('Custom Nightly Rate: ₹${_customNightlyRate.toInt()}/night (Catalog base: ₹${_baseRoomPrice.toInt()})');
    }
    if (_extraSurcharge > 0) {
      customNotes.add('Front Desk Surcharge: +₹${_extraSurcharge.toInt()} ($_surchargeReason)');
    }
    if (_notesController.text.trim().isNotEmpty) {
      customNotes.add(_notesController.text.trim());
    }

    final invoiceNumber = await _config.allocateInvoiceNumber();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final baseSeq = (timestamp % 9000) + 1000;
    final roomList = _selectedRoomNumbers.toList();
    final int roomCount = roomList.length.clamp(1, 100);
    final int baseAdults = _adults ~/ roomCount;
    final int remAdults = _adults % roomCount;
    final int baseChildren = _children ~/ roomCount;
    final int remChildren = _children % roomCount;
    bool anyFailed = false;

    for (int i = 0; i < roomList.length; i++) {
      final rNum = roomList[i];
      final rObj = _allRooms.firstWhere(
        (r) => r.roomNumber == rNum,
        orElse: () => Room(id: '', roomNumber: rNum, floor: 1, status: 'CLEAN', roomTypeName: _selectedRoomType, basePrice: _customNightlyRate),
      );

      final int roomAdults = baseAdults + (i < remAdults ? 1 : 0);
      final int roomChildren = baseChildren + (i < remChildren ? 1 : 0);

      final singleRoomSubtotal = (_customNightlyRate != _baseRoomPrice && roomList.length == 1)
          ? (_customNightlyRate * _nightsCount)
          : (rObj.basePrice * _nightsCount);
      final singleRoomTotal = _config.calculateGrossTotal(singleRoomSubtotal) + (i == 0 ? _extraSurcharge : 0.0);

      final resNumber = roomList.length > 1
          ? 'VP-2026-$baseSeq-${String.fromCharCode(65 + i)}'
          : 'VP-2026-$baseSeq';

      final invNum = roomList.length > 1
          ? '$invoiceNumber-${String.fromCharCode(65 + i)}'
          : invoiceNumber;

      final newRes = Reservation(
        id: 'res_${timestamp + i}',
        reservationNumber: resNumber,
        invoiceNumber: invNum,
        guestName: name,
        guestEmail: _emailController.text.trim().isEmpty ? '' : _emailController.text.trim(),
        guestPhone: _phoneController.text.trim(),
        adults: roomAdults,
        children: roomChildren,
        checkInDate: _dateFormat.format(_checkInDate),
        checkOutDate: _dateFormat.format(_checkOutDate),
        status: widget.isWalkIn ? 'CHECKED_IN' : 'CONFIRMED',
        totalAmount: roomList.length > 1 ? singleRoomTotal : total,
        paymentStatus: _paymentStatus,
        otaReservationId: _selectedChannel == 'DIRECT' ? null : 'OTA-${(timestamp + i) % 100000}',
        specialRequests: customNotes.isNotEmpty
            ? customNotes.join(' | ')
            : 'Booked via PMS Modal. Room Guests: $roomAdults Adults, $roomChildren Children${roomCount > 1 ? ' (Group Total: $_adults Adults, $_children Children)' : ''}.',
        roomNumber: rNum,
        roomTypeName: rObj.roomTypeName,
        channelName: _channels.firstWhere(
          (c) => c['code'] == _selectedChannel,
          orElse: () => {'name': 'Direct Guest Portal'},
        )['name']!,
        channelCode: _selectedChannel,
        idScanType: _idScanType,
        idProofNumber: _idNumberController.text.trim().isNotEmpty
            ? _idNumberController.text.trim()
            : '',
        idScanUrl: _idScanUrl,
        idScanBackUrl: _idScanBackUrl,
        idVerified: _idScanUrl != null && _idScanUrl!.isNotEmpty,
        photoUrl: _guestPhotoUrl,
        additionalGuests: _additionalGuests.map((g) => g.toGuestIdProof()).toList(),
      );

      final created = await _api.createReservation(newRes);
      if (created) {
        final actor = AuthService().currentUser;
        await AuditService().logEvent(
          actor: '${actor.name} (${actor.roleCode})',
          action: 'RESERVATION_CREATED',
          category: 'BOOKING',
          entity: 'Room $rNum • #$resNumber',
          desc: 'Created ${widget.isWalkIn ? "Walk-In (CHECKED_IN)" : "CONFIRMED"} booking for $name in Room $rNum (${rObj.roomTypeName}) for ${newRes.checkInDate} to ${newRes.checkOutDate}.',
        );
      } else {
        anyFailed = true;
      }
    }

    if (!mounted) return;
    if (anyFailed) {
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not save reservation: selected room overlaps an existing booking or sync failed.'),
          backgroundColor: Color(0xFFDC2626),
          duration: Duration(seconds: 4),
        ),
      );
      return;
    }
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);

    setState(() => _saving = false);
    navigator.pop();
    widget.onBookingCreated?.call();

    final roomStr = roomList.length > 1 ? '${roomList.length} Rooms (${roomList.join(", ")})' : 'Room $_selectedRoomNumber';
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          widget.isWalkIn
              ? 'Walk-In Guest $name checked in immediately into $roomStr!\nStay: ${_dateFormat.format(_checkInDate)} to ${_dateFormat.format(_checkOutDate)} ($_nightsCount Nights) • Total: ₹${total.toInt()}'
              : 'Future reservation created for $name!\nStay: ${_dateFormat.format(_checkInDate)} to ${_dateFormat.format(_checkOutDate)} ($_nightsCount Nights) • $roomStr • Total: ₹${total.toInt()}',
        ),
        backgroundColor: widget.isWalkIn ? const Color(0xFF059669) : const Color(0xFF2563EB),
        duration: const Duration(seconds: 4),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final total = _calculateTotal();
    final gst = _calculateGST();

    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 650;
        return Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: EdgeInsets.symmetric(horizontal: isMobile ? 8 : 16, vertical: isMobile ? 12 : 20),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 760, maxHeight: 880),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              boxShadow: const [
                BoxShadow(
                  color: Colors.black26,
                  blurRadius: 24,
                  offset: Offset(0, 8),
                ),
              ],
            ),
            child: Column(
              children: [
                // Modal Header
                Container(
                  padding: EdgeInsets.symmetric(horizontal: isMobile ? 14 : 24, vertical: 14),
                  decoration: const BoxDecoration(
                    border: Border(bottom: BorderSide(color: Color(0x33C2C8C4))),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: const Color(0xFF2563EB).withValues(alpha: 0.08),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(Icons.calendar_month, color: Color(0xFF2563EB), size: 18),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    isMobile
                                        ? (widget.isWalkIn ? 'Walk-In Check-In' : 'New Reservation')
                                        : (widget.isWalkIn ? 'Front Desk Walk-In Check-In' : 'New Reservation / Future Booking'),
                                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Color(0xFF131B2E)),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    isMobile
                                        ? (widget.isWalkIn ? 'Immediate room assignment' : 'Future arrival & tariff setup')
                                        : (widget.isWalkIn
                                            ? 'Mandatory room assignment for immediate guest check-in at front desk.'
                                            : 'Select any future arrival date, customize nightly tariffs, or apply front desk rate additions.'),
                                    style: const TextStyle(fontSize: 11, color: Color(0xFF727875)),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, size: 20, color: Color(0xFF727875)),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                ),

            // Modal Body
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Section 1: Room Selection
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('1. SELECT ROOM CATEGORY', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF727875), letterSpacing: 0.5)),
                        Text(
                          _selectedRoomNumber.isNotEmpty ? 'Selected: Room $_selectedRoomNumber' : 'No Room Selected Yet',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: _selectedRoomNumber.isNotEmpty ? const Color(0xFF2563EB) : const Color(0xFFD97706),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final isWide = constraints.maxWidth > 500;
                        final cardWidth = isWide ? (constraints.maxWidth - 12) / 2 : constraints.maxWidth;
                        return Wrap(
                          spacing: 12,
                          runSpacing: 10,
                          children: _rooms.map((room) {
                            final isSel = room['type'] == _selectedRoomType;
                            return InkWell(
                              onTap: () => _onRoomSelected(room),
                              borderRadius: BorderRadius.circular(12),
                              child: Container(
                                width: cardWidth,
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: isSel ? const Color(0xFF2563EB).withValues(alpha: 0.04) : Colors.white,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: isSel ? const Color(0xFF2563EB) : const Color(0x4DC3C6D7),
                                    width: isSel ? 2 : 1,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(8),
                                      child: Image.network(
                                        room['image'],
                                        width: 58,
                                        height: 48,
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, __, ___) => Container(
                                          width: 58,
                                          height: 48,
                                          color: const Color(0xFFF2F3FF),
                                          child: const Icon(Icons.image, size: 20, color: Color(0xFFC3C6D7)),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            room['type'],
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: isSel ? FontWeight.bold : FontWeight.w600,
                                              color: const Color(0xFF131B2E),
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          Text(room['tag'], style: const TextStyle(fontSize: 9.5, color: Color(0xFF727875))),
                                          Text(
                                            'Standard: ₹${(room['price'] as num).toInt()} / night',
                                            style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: Color(0xFF004AC6)),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (isSel)
                                      const Icon(Icons.check_circle, size: 18, color: Color(0xFF2563EB)),
                                  ],
                                ),
                              ),
                            );
                          }).toList(),
                        );
                      },
                    ),

                    const SizedBox(height: 14),

                    // Section 1b: Interactive Room Number Selection
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.meeting_room_outlined, size: 16, color: Color(0xFF2563EB)),
                                  const SizedBox(width: 6),
                                  Text(
                                    widget.isWalkIn
                                        ? 'SELECT ROOM NUMBER (MANDATORY FOR WALK-IN)'
                                        : 'SELECT AVAILABLE ROOM NUMBER',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFF1E293B),
                                      letterSpacing: 0.5,
                                    ),
                                  ),
                                  if (widget.isWalkIn) ...[
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFDCFCE7),
                                        borderRadius: BorderRadius.circular(4),
                                        border: Border.all(color: const Color(0xFF86EFAC)),
                                      ),
                                      child: const Text('MANDATORY', style: TextStyle(fontSize: 8.5, fontWeight: FontWeight.bold, color: Color(0xFF15803D))),
                                    ),
                                  ] else ...[
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFF1F5F9),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: const Text('OPTIONAL', style: TextStyle(fontSize: 8.5, fontWeight: FontWeight.bold, color: Color(0xFF64748B))),
                                    ),
                                  ],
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
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  InkWell(
                                    onTap: () {
                                      setState(() {
                                        _multiRoomMode = !_multiRoomMode;
                                        if (!_multiRoomMode && _selectedRoomNumbers.length > 1) {
                                          final keep = _selectedRoomNumbers.first;
                                          _selectedRoomNumbers.clear();
                                          _selectedRoomNumbers.add(keep);
                                          _selectedRoomNumber = keep;
                                        }
                                      });
                                    },
                                    borderRadius: BorderRadius.circular(6),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: _multiRoomMode ? const Color(0xFFEFF6FF) : const Color(0xFFF8FAFC),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                          color: _multiRoomMode ? const Color(0xFF2563EB) : const Color(0xFFCBD5E1),
                                          width: _multiRoomMode ? 1.5 : 1,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            _multiRoomMode ? Icons.check_box : Icons.check_box_outline_blank,
                                            size: 14,
                                            color: _multiRoomMode ? const Color(0xFF2563EB) : const Color(0xFF64748B),
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            'Multiple Rooms',
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.bold,
                                              color: _multiRoomMode ? const Color(0xFF1D4ED8) : const Color(0xFF475569),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: _selectedRoomNumbers.isEmpty ? const Color(0xFFFEF3C7) : const Color(0xFF2563EB),
                                      borderRadius: BorderRadius.circular(6),
                                      border: _selectedRoomNumbers.isEmpty ? Border.all(color: const Color(0xFFF59E0B)) : null,
                                    ),
                                    child: Text(
                                      _selectedRoomNumbers.isEmpty
                                          ? 'NO ROOM SELECTED'
                                          : (_selectedRoomNumbers.length > 1
                                              ? 'ASSIGNED: ${_selectedRoomNumbers.length} ROOMS (${(_selectedRoomNumbers.toList()..sort()).join(", ")})'
                                              : 'ASSIGNED: ROOM $_selectedRoomNumber'),
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.bold,
                                        color: _selectedRoomNumbers.isEmpty ? const Color(0xFFB45309) : Colors.white,
                                        letterSpacing: 0.5,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _multiRoomMode
                                ? 'Multi-Room Mode Active: Tap available rooms to add or remove them from this group booking (${_selectedRoomNumbers.length} rooms selected):'
                                : (_selectedRoomNumbers.isEmpty
                                    ? 'Required: Please tap an available room below to assign it (${_displayFormat.format(_checkInDate)} to ${_displayFormat.format(_checkOutDate)}). Auto-selection is disabled:'
                                    : 'Room $_selectedRoomNumber selected for ${widget.isWalkIn ? "walk-in check-in" : "booking"} (${_displayFormat.format(_checkInDate)} to ${_displayFormat.format(_checkOutDate)}):'),
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: _multiRoomMode || _selectedRoomNumbers.isEmpty ? FontWeight.w600 : FontWeight.normal,
                              color: _multiRoomMode
                                  ? const Color(0xFF1D4ED8)
                                  : (_selectedRoomNumbers.isEmpty ? const Color(0xFFB45309) : const Color(0xFF64748B)),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Builder(
                            builder: (context) {
                              final catRooms = _getRoomsForType(_selectedRoomType);
                              final displayRooms = catRooms.isNotEmpty ? catRooms : _allRooms;

                              return Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: displayRooms.map((rm) {
                                  final isAvail = _isRoomAvailable(rm, _checkInDate, _checkOutDate);
                                  final isSelected = _selectedRoomNumbers.contains(rm.roomNumber);
                                  final reason = !isAvail ? _getRoomUnavailableReason(rm, _checkInDate, _checkOutDate) : '';

                                  return InkWell(
                                    onTap: isAvail
                                        ? () => _onRoomNumberSelected(rm)
                                        : () {
                                            ScaffoldMessenger.of(context).showSnackBar(
                                              SnackBar(
                                                content: Text('Room ${rm.roomNumber} is unavailable: $reason'),
                                                duration: const Duration(seconds: 2),
                                                backgroundColor: const Color(0xFFDC2626),
                                              ),
                                            );
                                          },
                                    borderRadius: BorderRadius.circular(8),
                                    child: AnimatedContainer(
                                      duration: const Duration(milliseconds: 150),
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                      decoration: BoxDecoration(
                                        color: isSelected
                                            ? const Color(0xFF2563EB)
                                            : (isAvail ? Colors.white : const Color(0xFFF1F5F9)),
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color: isSelected
                                              ? const Color(0xFF1D4ED8)
                                              : (isAvail ? const Color(0xFFCBD5E1) : const Color(0xFFE2E8F0)),
                                          width: isSelected ? 2 : 1,
                                        ),
                                        boxShadow: isSelected
                                            ? [
                                                BoxShadow(
                                                  color: const Color(0xFF2563EB).withValues(alpha: 0.25),
                                                  blurRadius: 6,
                                                  offset: const Offset(0, 2),
                                                )
                                              ]
                                            : null,
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            isSelected
                                                ? Icons.check_circle
                                                : (isAvail ? Icons.meeting_room_outlined : Icons.lock_outline),
                                            size: 14,
                                            color: isSelected
                                                ? Colors.white
                                                : (isAvail ? const Color(0xFF0F172A) : const Color(0xFF94A3B8)),
                                          ),
                                          const SizedBox(width: 6),
                                          Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                'Room ${rm.roomNumber}',
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.bold,
                                                  color: isSelected
                                                      ? Colors.white
                                                      : (isAvail ? const Color(0xFF0F172A) : const Color(0xFF64748B)),
                                                ),
                                              ),
                                              Text(
                                                isAvail ? 'Available' : reason,
                                                style: TextStyle(
                                                  fontSize: 9,
                                                  fontWeight: FontWeight.w600,
                                                  color: isSelected
                                                      ? Colors.white.withValues(alpha: 0.9)
                                                      : (isAvail ? const Color(0xFF16A34A) : const Color(0xFFDC2626)),
                                                ),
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
                          if (_selectedRoomNumbers.length > 1) ...[
                            const SizedBox(height: 10),
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: const Color(0xFFEFF6FF),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: const Color(0xFFBFDBFE)),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.info_outline, size: 16, color: Color(0xFF2563EB)),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Multi-Room Group Booking: ${_selectedRoomNumbers.length} rooms (${(_selectedRoomNumbers.toList()..sort()).join(", ")}) selected. Combined room rate will be applied and linked individual bookings created upon confirmation.',
                                      style: const TextStyle(fontSize: 11, color: Color(0xFF1E40AF), fontWeight: FontWeight.w500),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),

                    const SizedBox(height: 20),

                    // Section 2: Future Dates & Guest Steppers
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('2. DATES & GUEST OCCUPANCY', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF727875), letterSpacing: 0.5)),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: const Color(0xFFE0F2FE),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '$_nightsCount ${_nightsCount == 1 ? 'Night' : 'Nights'} Stay Duration',
                            style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF0369A1)),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final isWide = constraints.maxWidth > 550;
                        final colWidth = isWide ? (constraints.maxWidth - 36) / 4 : (constraints.maxWidth - 12) / 2;

                        return Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          children: [
                            // Interactive Check-In Date Picker Tile
                            _buildClickableDateTile(
                              title: 'CHECK-IN DATE',
                              displayDate: _displayFormat.format(_checkInDate),
                              sub: 'Click to change date',
                              icon: Icons.calendar_today,
                              width: colWidth,
                              onTap: _selectCheckInDate,
                              color: const Color(0xFF0284C7),
                            ),

                            // Interactive Check-Out Date Picker Tile
                            _buildClickableDateTile(
                              title: 'CHECK-OUT DATE',
                              displayDate: _displayFormat.format(_checkOutDate),
                              sub: 'Click to change date',
                              icon: Icons.event,
                              width: colWidth,
                              onTap: _selectCheckOutDate,
                              color: const Color(0xFF4F46E5),
                            ),

                            // Adults Stepper
                            Builder(
                              builder: (context) {
                                final selectedRoomCount = _selectedRoomNumbers.length.clamp(1, 15);
                                final maxAdults = 8 * selectedRoomCount;
                                return Container(
                                  width: colWidth,
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF2F3FF),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(color: const Color(0x4DC3C6D7)),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        selectedRoomCount > 1
                                            ? 'Total Group Adults (split across $selectedRoomCount rooms)'
                                            : 'Adults (12+ yrs)',
                                        style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: Color(0xFF727875)),
                                      ),
                                      const SizedBox(height: 4),
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          InkWell(
                                            onTap: () {
                                              if (_adults > 1) setState(() => _adults--);
                                            },
                                            child: const Icon(Icons.remove_circle_outline, size: 18, color: Color(0xFF2563EB)),
                                          ),
                                          Text(
                                            '$_adults Adult${_adults > 1 ? "s" : ""}',
                                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF131B2E)),
                                          ),
                                          InkWell(
                                            onTap: () {
                                              if (_adults < maxAdults) setState(() => _adults++);
                                            },
                                            child: const Icon(Icons.add_circle_outline, size: 18, color: Color(0xFF2563EB)),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),

                            // Children Stepper
                            Builder(
                              builder: (context) {
                                final selectedRoomCount = _selectedRoomNumbers.length.clamp(1, 15);
                                final maxChildren = 6 * selectedRoomCount;
                                return Container(
                                  width: colWidth,
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF2F3FF),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(color: const Color(0x4DC3C6D7)),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        selectedRoomCount > 1
                                            ? 'Total Group Children (split across $selectedRoomCount rooms)'
                                            : 'Children (0-11 yrs)',
                                        style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: Color(0xFF727875)),
                                      ),
                                      const SizedBox(height: 4),
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          InkWell(
                                            onTap: () {
                                              if (_children > 0) setState(() => _children--);
                                            },
                                            child: const Icon(Icons.remove_circle_outline, size: 18, color: Color(0xFF2563EB)),
                                          ),
                                          Text(
                                            '$_children Child${_children == 1 ? "" : "ren"}',
                                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF131B2E)),
                                          ),
                                          InkWell(
                                            onTap: () {
                                              if (_children < maxChildren) setState(() => _children++);
                                            },
                                            child: const Icon(Icons.add_circle_outline, size: 18, color: Color(0xFF2563EB)),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ],
                        );
                      },
                    ),

                    const SizedBox(height: 20),

                    // Section 3: FRONT DESK CUSTOM RATE & SURCHARGE ADDITION
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFAF8FF),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0x99C2C8C4)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(5),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF004AC6).withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: const Icon(Icons.price_change, size: 16, color: Color(0xFF004AC6)),
                                  ),
                                  const SizedBox(width: 8),
                                  const Text(
                                    '3. RATE ADJUSTMENT & SURCHARGE ADD-ON',
                                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF131B2E), letterSpacing: 0.5),
                                  ),
                                ],
                              ),
                              Text(
                                'Standard Catalog: ₹${_baseRoomPrice.toInt()} / night',
                                style: const TextStyle(fontSize: 10, color: Color(0xFF727875), fontWeight: FontWeight.bold),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),

                          Row(
                            children: [
                              // 1. Custom Nightly Rate Override Input
                              Expanded(
                                flex: 3,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text('Nightly Tariff (Min: ₹${_baseRoomPrice.toInt()})', style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: Color(0xFF131B2E))),
                                        if (!_canEditBookingRate)
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                            decoration: BoxDecoration(color: const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(4)),
                                            child: const Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(Icons.lock_outline, size: 10, color: Color(0xFF64748B)),
                                                SizedBox(width: 3),
                                                Text('Locked (Standard)', style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: Color(0xFF64748B))),
                                              ],
                                            ),
                                          )
                                        else if (_isReducedInput)
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                            decoration: BoxDecoration(color: const Color(0xFFFFE4E6), borderRadius: BorderRadius.circular(4)),
                                            child: const Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(Icons.block_outlined, size: 10, color: Color(0xFFBE123C)),
                                                SizedBox(width: 3),
                                                Text('Reduction Blocked', style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: Color(0xFFBE123C))),
                                              ],
                                            ),
                                          )
                                        else if (_customNightlyRate > _baseRoomPrice)
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                            decoration: BoxDecoration(color: const Color(0xFFDCFCE7), borderRadius: BorderRadius.circular(4)),
                                            child: Text('+ ₹${(_customNightlyRate - _baseRoomPrice).toInt()} Surge', style: const TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: Color(0xFF15803D))),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    TextField(
                                      controller: _rateController,
                                      enabled: _canEditBookingRate,
                                      keyboardType: TextInputType.number,
                                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: !_canEditBookingRate ? const Color(0xFF64748B) : (_isReducedInput ? const Color(0xFFBA1A1A) : const Color(0xFF131B2E))),
                                      decoration: InputDecoration(
                                        prefixText: '₹ ',
                                        prefixStyle: TextStyle(fontWeight: FontWeight.bold, color: _canEditBookingRate ? const Color(0xFF004AC6) : const Color(0xFF64748B)),
                                        hintText: '${_baseRoomPrice.toInt()}',
                                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                                        enabledBorder: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(8),
                                          borderSide: BorderSide(color: _isReducedInput ? const Color(0xFFE11D48) : const Color(0x4DC3C6D7)),
                                        ),
                                        disabledBorder: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(8),
                                          borderSide: const BorderSide(color: Color(0x20000000)),
                                        ),
                                        filled: true,
                                        fillColor: !_canEditBookingRate ? const Color(0xFFF8FAFC) : (_isReducedInput ? const Color(0xFFFFF1F2) : Colors.white),
                                      ),
                                      onChanged: (val) {
                                        if (!_canEditBookingRate) return;
                                        setState(() {
                                          final parsed = double.tryParse(val);
                                          if (_config.allowRateReduction) {
                                            _isReducedInput = false;
                                            _customNightlyRate = parsed != null && parsed >= 0 ? parsed : _baseRoomPrice;
                                          } else {
                                            _isReducedInput = parsed != null && parsed < _baseRoomPrice;
                                            _customNightlyRate = (parsed == null || parsed < _baseRoomPrice) ? _baseRoomPrice : parsed;
                                          }
                                        });
                                      },
                                    ),
                                    if (!_canEditBookingRate)
                                      const Padding(
                                        padding: EdgeInsets.only(top: 4),
                                        child: Row(
                                          children: [
                                            Icon(Icons.lock_outline, size: 11, color: Color(0xFF64748B)),
                                            SizedBox(width: 4),
                                            Expanded(
                                              child: Text(
                                                'Standard catalog rate locked. Admin permission required to edit room price.',
                                                style: TextStyle(fontSize: 9.5, color: Color(0xFF64748B)),
                                              ),
                                            ),
                                          ],
                                        ),
                                      )
                                    else if (_isReducedInput)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 4),
                                        child: Row(
                                          children: [
                                            const Icon(Icons.warning_amber_rounded, size: 11, color: Color(0xFFE11D48)),
                                            const SizedBox(width: 4),
                                            Expanded(
                                              child: Text(
                                                'Reduction below ₹${_baseRoomPrice.toInt()} not allowed.',
                                                style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: Color(0xFFE11D48)),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 14),

                              // 2. Extra Flat Surcharge / Price Markup Addition
                              Expanded(
                                flex: 3,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text('Extra Surcharge Addition (+₹)', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: Color(0xFF131B2E))),
                                    const SizedBox(height: 4),
                                    TextField(
                                      controller: _surchargeController,
                                      enabled: _canEditBookingRate,
                                      keyboardType: TextInputType.number,
                                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: !_canEditBookingRate ? const Color(0xFF64748B) : const Color(0xFF131B2E)),
                                      decoration: InputDecoration(
                                        prefixText: '+ ₹ ',
                                        prefixStyle: TextStyle(fontWeight: FontWeight.bold, color: _canEditBookingRate ? const Color(0xFFB45309) : const Color(0xFF64748B)),
                                        hintText: 'e.g. 1000',
                                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                                        disabledBorder: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(8),
                                          borderSide: const BorderSide(color: Color(0x20000000)),
                                        ),
                                        filled: true,
                                        fillColor: !_canEditBookingRate ? const Color(0xFFF8FAFC) : Colors.white,
                                      ),
                                      onChanged: (val) {
                                        if (!_canEditBookingRate) return;
                                        setState(() {
                                          _extraSurcharge = double.tryParse(val) ?? 0.0;
                                        });
                                      },
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),

                          const SizedBox(height: 12),

                          // Quick Surcharge Preset Buttons
                          Row(
                            children: [
                              const Text('Quick Add-on: ', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF727875))),
                              const SizedBox(width: 6),
                              _presetSurchargeBtn('+ ₹500', 500, 'Weekend Surcharge'),
                              const SizedBox(width: 6),
                              _presetSurchargeBtn('+ ₹1,000', 1000, 'Peak Season Surge'),
                              const SizedBox(width: 6),
                              _presetSurchargeBtn('+ ₹1,500', 1500, 'Extra Bed & Breakfast'),
                              const SizedBox(width: 6),
                              _presetSurchargeBtn('+ ₹2,500', 2500, 'Holiday Surge Quote'),
                              if (_extraSurcharge > 0) ...[
                                const SizedBox(width: 8),
                                InkWell(
                                  onTap: () {
                                    setState(() {
                                      _extraSurcharge = 0.0;
                                      _surchargeController.text = '0';
                                    });
                                  },
                                  child: const Text('Reset', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFFBA1A1A))),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 20),

                    // Section 4: Distribution Channel
                    const Text('4. BOOKING SOURCE / CHANNEL', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF727875), letterSpacing: 0.5)),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: _channels.map((ch) {
                        final isSel = ch['code'] == _selectedChannel;
                        return InkWell(
                          onTap: () => setState(() => _selectedChannel = ch['code']!),
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            decoration: BoxDecoration(
                              color: isSel ? const Color(0xFF2563EB) : Colors.white,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: isSel ? const Color(0xFF2563EB) : const Color(0x4DC3C6D7),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  ch['name']!,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: isSel ? Colors.white : const Color(0xFF131B2E),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  ch['sub']!,
                                  style: TextStyle(
                                    fontSize: 9,
                                    color: isSel ? const Color(0xFFD2E7DE) : const Color(0xFF727875),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }).toList(),
                    ),

                    const SizedBox(height: 20),

                    // Section 5: Guest Contact Information
                    const Text('5. GUEST DETAILS', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF727875), letterSpacing: 0.5)),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: TextField(
                            controller: _nameController,
                            style: const TextStyle(fontSize: 12),
                            decoration: InputDecoration(
                              labelText: 'Guest Full Name *',
                              hintText: 'e.g. Jonathan Hastings',
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: _phoneController,
                            style: const TextStyle(fontSize: 12),
                            decoration: InputDecoration(
                              labelText: 'Mobile Phone',
                              hintText: '+91 98765 43210',
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _emailController,
                            style: const TextStyle(fontSize: 12),
                            decoration: InputDecoration(
                              labelText: 'Email Address (Optional)',
                              hintText: 'guest@example.com (optional)',
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: _notesController,
                            style: const TextStyle(fontSize: 12),
                            decoration: InputDecoration(
                              labelText: 'Staff Notes / Rate Reason',
                              hintText: 'e.g. Phone booking rate agreed, sea view requested',
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            ),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 12),

                    // Government ID Proof (Mandatory for Reservation & Walk-In)
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: _idUploadError ? const Color(0xFFFEF2F2) : const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: _idUploadError ? const Color(0xFFDC2626) : const Color(0xFFCBD5E1),
                          width: _idUploadError ? 1.5 : 1,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            runSpacing: 4,
                            children: [
                              const Icon(Icons.badge_outlined, size: 18, color: Color(0xFF2563EB)),
                              const Text(
                                'Government ID Proof',
                                style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF131B2E)),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFEE2E2),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: const Text(
                                  'MANDATORY FOR ALL BOOKINGS & WALK-IN',
                                  style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: Color(0xFFDC2626)),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Statutory Mandate: Valid Government Photo ID scan must be uploaded before confirming this reservation or walk-in.',
                            style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                flex: 2,
                                child: DropdownButtonFormField<String>(
                                  value: _idScanType,
                                  decoration: InputDecoration(
                                    labelText: 'ID Proof Type *',
                                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                  ),
                                  style: const TextStyle(fontSize: 12, color: Color(0xFF131B2E)),
                                  items: const [
                                    DropdownMenuItem(value: 'Aadhaar Card', child: Text('Aadhaar Card')),
                                    DropdownMenuItem(value: 'Passport', child: Text('Passport')),
                                    DropdownMenuItem(value: 'Driving License', child: Text('Driving License')),
                                    DropdownMenuItem(value: 'Voter ID', child: Text('Voter ID')),
                                    DropdownMenuItem(value: 'Government ID', child: Text('Other Govt Photo ID')),
                                  ],
                                  onChanged: (v) {
                                    if (v != null) setState(() => _idScanType = v);
                                  },
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                flex: 3,
                                child: TextField(
                                  controller: _idNumberController,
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
                          const SizedBox(height: 12),
                          // Direct ID Upload Boxes (Front & Back)
                          LayoutBuilder(
                            builder: (context, constraints) {
                              final isDualCol = constraints.maxWidth > 520;
                              final frontCard = _buildIdUploadCard(
                                title: 'ID Front Side (Photo & Details) *',
                                subtitle: 'Mandatory: Photo, Name & ID Number',
                                fileName: _uploadedFileName,
                                fileUrl: _idScanUrl,
                                fileBytes: _uploadedFileBytes,
                                isLoading: _uploadingId,
                                hasError: _idUploadError,
                                isBack: false,
                              );
                              final backCard = _buildIdUploadCard(
                                title: 'ID Back Side (Address / QR Code)',
                                subtitle: 'Optional: Address & QR Code details',
                                fileName: _uploadedBackFileName,
                                fileUrl: _idScanBackUrl,
                                fileBytes: _uploadedBackFileBytes,
                                isLoading: _uploadingBackId,
                                hasError: false,
                                isBack: true,
                              );

                              if (isDualCol) {
                                return Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(child: frontCard),
                                    const SizedBox(width: 12),
                                    Expanded(child: backCard),
                                  ],
                                );
                              } else {
                                return Column(
                                  children: [
                                    frontCard,
                                    const SizedBox(height: 10),
                                    backCard,
                                  ],
                                );
                              }
                            },
                          ),
                          const SizedBox(height: 14),
                          const Divider(height: 1, color: Color(0xFFE2E8F0)),
                          const SizedBox(height: 12),

                          // GROUP / ADDITIONAL GUEST IDS (For Group Bookings)
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Row(
                                children: [
                                  const Icon(Icons.group_outlined, size: 16, color: Color(0xFF2563EB)),
                                  const SizedBox(width: 6),
                                  const Text(
                                    'Group / Additional Guest IDs',
                                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF1E293B)),
                                  ),
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: _additionalGuests.isNotEmpty ? const Color(0xFFDBEAFE) : const Color(0xFFF1F5F9),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      '${_additionalGuests.length} ADDED',
                                      style: TextStyle(
                                        fontSize: 9,
                                        fontWeight: FontWeight.bold,
                                        color: _additionalGuests.isNotEmpty ? const Color(0xFF1D4ED8) : const Color(0xFF64748B),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              OutlinedButton.icon(
                                onPressed: _addAdditionalGuest,
                                icon: const Icon(Icons.person_add_alt_1, size: 13, color: Color(0xFF2563EB)),
                                label: const Text('+ Add Guest Aadhaar / ID', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF2563EB))),
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                  side: const BorderSide(color: Color(0xFF93C5FD)),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Group Bookings: Add separate Aadhaar / ID documents (front & back) for additional group members staying in this booking.',
                            style: TextStyle(fontSize: 10.5, color: Color(0xFF64748B)),
                          ),
                          if (_additionalGuests.isNotEmpty) ...[
                            ...List.generate(_additionalGuests.length, (idx) {
                              final guest = _additionalGuests[idx];
                              return _buildAdditionalGuestCard(guest, idx);
                            }),
                          ],
                          const SizedBox(height: 12),
                          // Optional Client Portrait Photo
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: const Color(0xFFE2E8F0)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Row(
                                      children: [
                                        const Icon(Icons.account_box_outlined, size: 16, color: Color(0xFF2563EB)),
                                        const SizedBox(width: 6),
                                        const Text(
                                          'Client Photo / Avatar',
                                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF1E293B)),
                                        ),
                                        const SizedBox(width: 8),
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFF1F5F9),
                                            borderRadius: BorderRadius.circular(4),
                                          ),
                                          child: const Text('OPTIONAL - CAN SKIP', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: Color(0xFF64748B))),
                                        ),
                                      ],
                                    ),
                                    if (_guestPhotoUrl != null || _photoFileBytes != null)
                                      TextButton.icon(
                                        onPressed: _clearUploadedPhoto,
                                        icon: const Icon(Icons.delete_outline, size: 14, color: Color(0xFFDC2626)),
                                        label: const Text('Remove', style: TextStyle(fontSize: 11, color: Color(0xFFDC2626))),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                if (_guestPhotoUrl == null && _photoFileBytes == null) ...[
                                  // BOTH OPTIONS VISIBLE: Camera & File Upload
                                  Row(
                                    children: [
                                      // Option 1: Take Photo with Camera
                                      Expanded(
                                        child: ElevatedButton.icon(
                                          onPressed: _uploadingPhoto ? null : _capturePhotoWithCamera,
                                          icon: const Icon(Icons.photo_camera, size: 15, color: Colors.white),
                                          label: const Text(
                                            'Take Photo with Camera',
                                            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold),
                                          ),
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: const Color(0xFF2563EB),
                                            foregroundColor: Colors.white,
                                            padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 10),
                                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      // Option 2: Upload from Device
                                      Expanded(
                                        child: OutlinedButton.icon(
                                          onPressed: _uploadingPhoto ? null : _pickAndUploadPhotoFile,
                                          icon: const Icon(Icons.file_upload_outlined, size: 16, color: Color(0xFF1D4ED8)),
                                          label: const Text(
                                            'Upload from Device',
                                            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Color(0xFF1D4ED8)),
                                          ),
                                          style: OutlinedButton.styleFrom(
                                            side: const BorderSide(color: Color(0xFF93C5FD)),
                                            backgroundColor: const Color(0xFFEFF6FF),
                                            padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 10),
                                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  const Text(
                                    'Take a live client headshot with camera or upload existing photo. Can be skipped if guest declines.',
                                    style: TextStyle(fontSize: 10.5, color: Color(0xFF64748B)),
                                  ),
                                ] else ...[
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFF0FDF4),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(color: const Color(0xFFBBF7D0)),
                                    ),
                                    child: Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Row(
                                          children: [
                                            GuestAvatar(
                                              photoUrl: _guestPhotoUrl,
                                              guestName: _nameController.text.trim().isNotEmpty ? _nameController.text.trim() : 'Guest',
                                              size: 44,
                                              canEnlarge: true,
                                            ),
                                            const SizedBox(width: 10),
                                            Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  _photoFileName ?? 'Client Portrait Attached',
                                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Color(0xFF14532D)),
                                                ),
                                                const SizedBox(height: 2),
                                                const Text(
                                                  'Tap photo to enlarge • Profile picture saved',
                                                  style: TextStyle(fontSize: 10, color: Color(0xFF15803D)),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                        Row(
                                          children: [
                                            TextButton.icon(
                                              onPressed: _capturePhotoWithCamera,
                                              icon: const Icon(Icons.photo_camera, size: 13, color: Color(0xFF2563EB)),
                                              label: const Text('Retake (Camera)', style: TextStyle(fontSize: 11, color: Color(0xFF2563EB), fontWeight: FontWeight.bold)),
                                            ),
                                            const SizedBox(width: 4),
                                            TextButton.icon(
                                              onPressed: _pickAndUploadPhotoFile,
                                              icon: const Icon(Icons.file_upload_outlined, size: 14, color: Color(0xFF475569)),
                                              label: const Text('Upload File', style: TextStyle(fontSize: 11, color: Color(0xFF475569), fontWeight: FontWeight.bold)),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 20),

                    // Section 6: Payment Collection
                    const Text('6. PAYMENT COLLECTION STATUS', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF727875), letterSpacing: 0.5)),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        _buildPaymentRadio('PAID', 'Paid in Full', Icons.check_circle_outline),
                        const SizedBox(width: 10),
                        _buildPaymentRadio('PENDING', 'Pay at Counter', Icons.schedule),
                        const SizedBox(width: 10),
                        _buildPaymentRadio('HOLD', 'Hold Deposit', Icons.shield_outlined),
                      ],
                    ),
                  ],
                ),
              ),
            ),

            // Modal Footer: Itemized Breakdown & Confirm
            Container(
              padding: EdgeInsets.symmetric(horizontal: isMobile ? 14 : 24, vertical: 12),
              decoration: const BoxDecoration(
                color: Color(0xFFF2F3FF),
                border: Border(top: BorderSide(color: Color(0x33C2C8C4))),
                borderRadius: BorderRadius.only(
                  bottomLeft: Radius.circular(20),
                  bottomRight: Radius.circular(20),
                ),
              ),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 10,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'Tariff: ₹${_customNightlyRate.toInt()} × $_nightsCount N = ₹${(_customNightlyRate * _nightsCount).toInt()}',
                            style: const TextStyle(fontSize: 10, color: Color(0xFF727875), fontWeight: FontWeight.w600),
                          ),
                          if (_extraSurcharge > 0) ...[
                            Text(
                              ' | Extra: +₹${_extraSurcharge.toInt()}',
                              style: const TextStyle(fontSize: 10, color: Color(0xFFB45309), fontWeight: FontWeight.bold),
                            ),
                          ],
                          Text(
                            ' | GST: ₹${gst.toInt()}',
                            style: const TextStyle(fontSize: 10, color: Color(0xFF727875)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('TOTAL: ', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF727875))),
                          Text(
                            '₹${total.toInt().toString().replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (m) => '${m[1]},')}',
                            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Color(0xFF2563EB)),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                            decoration: BoxDecoration(
                              color: const Color(0xFFDCFCE7),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: const Text('ALL TAXES INCLUDED', style: TextStyle(fontSize: 8, fontWeight: FontWeight.bold, color: Color(0xFF15803D))),
                          ),
                        ],
                      ),
                    ],
                  ),

                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('Cancel', style: TextStyle(color: Color(0xFF727875))),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton.icon(
                        onPressed: _saving ? null : _handleConfirm,
                        icon: _saving
                            ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                            : const Icon(Icons.check, size: 16),
                        label: Text(_saving
                            ? 'Broadcasting...'
                            : (widget.isWalkIn ? 'Confirm & Check-In Walk-In' : 'Confirm & Save Booking')),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF2563EB),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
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
    );
      },
    );
  }

  Widget _buildClickableDateTile({
    required String title,
    required String displayDate,
    required String sub,
    required IconData icon,
    required double width,
    required VoidCallback onTap,
    required Color color,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: width,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.4), width: 1.5),
          boxShadow: const [BoxShadow(color: Color(0x06000000), blurRadius: 4, offset: Offset(0, 1))],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 11, color: color),
                const SizedBox(width: 4),
                Text(title, style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: color)),
              ],
            ),
            const SizedBox(height: 4),
            Text(displayDate, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF131B2E))),
            const SizedBox(height: 2),
            Text(sub, style: const TextStyle(fontSize: 8.5, color: Color(0xFF727875))),
          ],
        ),
      ),
    );
  }

  Widget _presetSurchargeBtn(String label, double amount, String reason) {
    final enabled = _canEditBookingRate;
    return InkWell(
      onTap: enabled
          ? () {
              setState(() {
                _extraSurcharge += amount;
                _surchargeController.text = _extraSurcharge.toInt().toString();
                _surchargeReason = reason;
              });
            }
          : null,
      borderRadius: BorderRadius.circular(6),
      child: Opacity(
        opacity: enabled ? 1.0 : 0.4,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: const Color(0xFFF2F3FF),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: const Color(0x4DC2C8C4)),
          ),
          child: Text(
            label,
            style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: Color(0xFF004AC6)),
          ),
        ),
      ),
    );
  }

  Widget _buildPaymentRadio(String value, String label, IconData icon) {
    final isSel = _paymentStatus == value;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _paymentStatus = value),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: isSel ? const Color(0xFF2563EB).withValues(alpha: 0.08) : Colors.white,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: isSel ? const Color(0xFF2563EB) : const Color(0x4DC3C6D7),
              width: isSel ? 1.5 : 1,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 14, color: isSel ? const Color(0xFF2563EB) : const Color(0xFF727875)),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: isSel ? FontWeight.bold : FontWeight.w500,
                    color: isSel ? const Color(0xFF131B2E) : const Color(0xFF727875),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
