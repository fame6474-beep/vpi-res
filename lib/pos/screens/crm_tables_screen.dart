import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../services/api_service.dart';
import '../../services/config_service.dart';
import '../models/models.dart';
import '../services/download_helper.dart' as dl;
import '../services/pdf_export_service.dart';
import '../state/pos_store.dart';
import 'public_menu_screen.dart';

class CrmTablesScreen extends StatelessWidget {
  const CrmTablesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.watch<POSStore>();
    final showCoupons =
        (store.currentUser?.role.canManageDiscounts ?? true) &&
        store.storeProfile.discountsEnabled;
    const restRed = Color(0xFFC62828);

    return DefaultTabController(
      length: showCoupons ? 4 : 3,
      child: Column(
        children: [
          Container(
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(
                bottom: BorderSide(color: Color(0xFFCBD5E1), width: 1.5),
              ),
            ),
            child: TabBar(
              indicatorColor: restRed,
              indicatorWeight: 3,
              labelColor: restRed,
              labelStyle:
                  const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              unselectedLabelColor: const Color(0xFF374151),
              unselectedLabelStyle:
                  const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              isScrollable: true,
              tabs: [
                const Tab(
                    icon: Icon(Icons.qr_code_2, size: 22),
                    text: 'Table & Room QR Codes'),
                Tab(
                    icon: const Icon(Icons.people, size: 22),
                    text: 'Regular Guests (${store.customers.length})'),
                Tab(
                    icon: const Icon(Icons.event_seat, size: 22),
                    text: 'Table Bookings (${store.reservations.length})'),
                if (showCoupons)
                  Tab(
                      icon: const Icon(Icons.local_offer, size: 22),
                      text: 'Discount Codes (${store.coupons.length})'),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              children: [
                const _TableQrTab(),
                const _GuestCrmTab(),
                const _ReservationsTab(),
                if (showCoupons) const _CouponsTab(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TableQrTab extends StatefulWidget {
  const _TableQrTab();

  @override
  State<_TableQrTab> createState() => _TableQrTabState();
}

class _TableQrTabState extends State<_TableQrTab> {
  String _qrFilter = 'all'; // 'all' | 'tables' | 'rooms'

  List<String> _resolveHotelRooms() {
    final cfgRooms = ConfigService().rooms.isNotEmpty
        ? ConfigService().rooms
        : ApiService.fallbackRooms;
    final nums = cfgRooms
        .map((r) => r.roomNumber.trim())
        .where((n) => n.isNotEmpty)
        .toSet()
        .toList()
      ..sort((a, b) => (int.tryParse(a) ?? 9999).compareTo(int.tryParse(b) ?? 9999));
    return nums.map((n) => 'Room $n').toList();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<POSStore>();
    const barGold = Color(0xFFFFC107);
    const barDarkGold = Color(0xFFB45309);
    const restRed = Color(0xFFC62828);
    const roomBlue = Color(0xFF1D4ED8);
    final role = store.currentUser?.role;
    final canBar = role?.canAccessBar ?? true;
    final canRest = role?.canAccessRestaurant ?? true;
    final allTables = [
      if (canBar) ...store.barTables,
      if (canRest) ...store.restaurantTables,
    ];
    final hotelRooms = _resolveHotelRooms();
    final combinedTargets = [...allTables, ...hotelRooms];
    final shownTargets = _qrFilter == 'tables'
        ? allTables
        : (_qrFilter == 'rooms' ? hotelRooms : combinedTargets);

    final qrOrigin = (kIsWeb && Uri.base.scheme.startsWith('http'))
        ? Uri.base.origin
        : 'https://hotel-varkala-park-pms.web.app';
    return Padding(
      padding: const EdgeInsets.all(24),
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
                  Text('Table & Hotel Room Service QR Codes',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF111827),
                      )),
                  Text(
                      'Print QR posters for Bar/Dining Tables & Hotel Rooms (Menu & Rates Only)',
                      style: TextStyle(color: Color(0xFF374151), fontSize: 15)),
                ],
              ),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'all', label: Text('All')),
                      ButtonSegment(value: 'tables', label: Text('Tables')),
                      ButtonSegment(value: 'rooms', label: Text('Rooms (15)')),
                    ],
                    selected: {_qrFilter},
                    onSelectionChanged: (s) =>
                        setState(() => _qrFilter = s.first),
                  ),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: barGold,
                      foregroundColor: const Color(0xFF111827),
                      minimumSize: const Size(0, 48),
                    ),
                    onPressed: () => PdfExportService.downloadQRPosterPdf(
                      shownTargets,
                      store.storeProfile,
                      qrOrigin,
                    ),
                    icon: const Icon(Icons.picture_as_pdf),
                    label: const Text('Download QR Poster PDF',
                        style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 18),
          Expanded(
            child: GridView.builder(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 245,
                childAspectRatio: 0.82,
                crossAxisSpacing: 14,
                mainAxisSpacing: 14,
              ),
              itemCount: shownTargets.length,
              itemBuilder: (context, idx) {
                final t = shownTargets[idx];
                final isRoom = t.startsWith('Room ');
                final isExec = !isRoom &&
                    (t.toUpperCase().startsWith('EB-') ||
                        t.toLowerCase().contains('exec'));
                final isBar = !isRoom && !isExec && store.barTables.contains(t);
                final accent = isRoom ? roomBlue : (isBar ? barDarkGold : restRed);
                final qrData = isRoom
                    ? '$qrOrigin/?menu=1&room=${Uri.encodeComponent(t.replaceFirst('Room ', ''))}'
                    : '$qrOrigin/?menu=1&table=${Uri.encodeComponent(t)}';

                return Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border:
                        Border.all(color: const Color(0xFFCBD5E1), width: 1.5),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(t,
                              style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: accent,
                                  fontSize: 16)),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: isRoom
                                  ? const Color(0xFFDBEAFE)
                                  : (isBar
                                      ? const Color(0xFFFEF3C7)
                                      : const Color(0xFFFEE2E2)),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                                isRoom
                                    ? 'ROOM'
                                    : (isExec
                                        ? 'EXE BAR'
                                        : (isBar ? 'REG BAR' : 'DINING')),
                                style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: accent)),
                          ),
                        ],
                      ),
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: QrImageView(
                          data: qrData,
                          size: 105,
                        ),
                      ),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: isRoom
                                ? roomBlue
                                : (isBar ? barGold : restRed),
                            foregroundColor: isRoom
                                ? Colors.white
                                : (isBar ? const Color(0xFF111827) : Colors.white),
                            minimumSize: const Size(0, 42),
                          ),
                          onPressed: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => PublicMenuScreen(
                                  tableName: isRoom ? null : t,
                                  roomNumber: isRoom
                                      ? t.replaceFirst('Room ', '')
                                      : null,
                                  onClose: () => Navigator.of(context).pop(),
                                ),
                              ),
                            );
                          },
                          child: const Text('View Menu & Rates',
                              style: TextStyle(
                                  fontSize: 13.5, fontWeight: FontWeight.w800)),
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
    );
  }
}

class _GuestCrmTab extends StatelessWidget {
  const _GuestCrmTab();

  Future<void> _openAddGuestDialog(BuildContext context, POSStore store) async {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();

    try {
      await showDialog(
        context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Guest Profile'),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Guest Name'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: phoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Phone Number'),
              ),
            ],
          ),
        ),
        actions: [
          OutlinedButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFC62828),
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              if (nameCtrl.text.trim().isEmpty ||
                  phoneCtrl.text.trim().isEmpty) {
                return;
              }
              store.addCustomer(nameCtrl.text, phoneCtrl.text);
              Navigator.pop(ctx);
            },
            child: const Text('Save Guest'),
          ),
        ],
      ),
    );
    } finally {
      nameCtrl.dispose();
      phoneCtrl.dispose();
    }
  }

  Future<void> _openEditGuestDialog(
      BuildContext context, POSStore store, CustomerProfile customer) async {
    final nameCtrl = TextEditingController(text: customer.name);
    final phoneCtrl = TextEditingController(text: customer.phone);
    try {
      await showDialog(
        context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit Regular Guest'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Guest Name',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: phoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Phone Number',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          OutlinedButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFC62828),
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              if (nameCtrl.text.trim().isEmpty || phoneCtrl.text.trim().isEmpty) {
                return;
              }
              store.updateCustomer(
                customer.id,
                name: nameCtrl.text,
                phone: phoneCtrl.text,
              );
              Navigator.pop(ctx);
            },
            child: const Text('Save Changes'),
          ),
        ],
      ),
    );
    } finally {
      nameCtrl.dispose();
      phoneCtrl.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<POSStore>();
    const barGold = Color(0xFFFFC107);
    const barDarkGold = Color(0xFFB45309);

    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            runSpacing: 10,
            children: [
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Regular Guests & Loyalty Points',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF111827),
                      )),
                  Text(
                      'Keep guest phone numbers, visit counts, and loyalty points',
                      style:
                          TextStyle(color: Color(0xFF374151), fontSize: 15)),
                ],
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: barGold,
                  foregroundColor: const Color(0xFF111827),
                  minimumSize: const Size(0, 48),
                ),
                onPressed: () => _openAddGuestDialog(context, store),
                icon: const Icon(Icons.person_add),
                label: const Text('Add Guest',
                    style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: ListView.separated(
              itemCount: store.customers.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, idx) {
                final c = store.customers[idx];
                return Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border:
                        Border.all(color: const Color(0xFFCBD5E1), width: 1.5),
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 22,
                        backgroundColor: const Color(0xFFFEF3C7),
                        child: Text(
                          c.name.isNotEmpty ? c.name[0].toUpperCase() : 'G',
                          style: const TextStyle(
                            color: barDarkGold,
                            fontWeight: FontWeight.w800,
                            fontSize: 18,
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(c.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 17,
                                  color: Color(0xFF111827),
                                )),
                            Text(
                              '${c.phone} • ${c.visits} visits • Total ₹${c.totalSpend.toStringAsFixed(0)}',
                              style: const TextStyle(
                                  color: Color(0xFF374151), fontSize: 14),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF3C7),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: barDarkGold),
                        ),
                        child: Text('${c.loyaltyPoints} pts',
                            style: const TextStyle(
                              color: Color(0xFF92400E),
                              fontWeight: FontWeight.w800,
                              fontSize: 14,
                            )),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        tooltip: 'Edit Guest',
                        icon: const Icon(Icons.edit_outlined,
                            size: 20, color: Color(0xFF1D4ED8)),
                        onPressed: () =>
                            _openEditGuestDialog(context, store, c),
                      ),
                      IconButton(
                        tooltip: 'Delete Guest',
                        icon: const Icon(Icons.delete_outline,
                            size: 20, color: Color(0xFFC62828)),
                        onPressed: () => store.deleteCustomer(c.id),
                      ),
                    ],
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

class _ReservationsTab extends StatefulWidget {
  const _ReservationsTab();

  @override
  State<_ReservationsTab> createState() => _ReservationsTabState();
}

class _ReservationsTabState extends State<_ReservationsTab> {
  String _statusFilter = 'All';

  static const _timeSlots = [
    '12:30 PM',
    '01:30 PM',
    '06:30 PM',
    '07:00 PM',
    '07:30 PM',
    '08:00 PM',
    '08:30 PM',
    '09:00 PM',
    '09:30 PM',
    '10:00 PM',
  ];

  Future<void> _openNewResDialog(BuildContext context, POSStore store) async {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final sizeCtrl = TextEditingController(text: '4');
    String selectedSlot = '08:30 PM';
    final waiterCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    final allTables = store.allTables;
    String table = allTables.first;
    DateTime pickedDate = DateTime.now();
    int durationMins = 90;
    String? errMsg;

    try {
      await showDialog(
        context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('New Table Reservation'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Guest Name', border: OutlineInputBorder())),
                  const SizedBox(height: 10),
                  TextField(
                      controller: phoneCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Phone Number', border: OutlineInputBorder())),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final d = await showDatePicker(
                              context: ctx,
                              initialDate: pickedDate,
                              firstDate: DateTime.now()
                                  .subtract(const Duration(days: 1)),
                              lastDate: DateTime.now()
                                  .add(const Duration(days: 180)),
                            );
                            if (d != null) setDlg(() => pickedDate = d);
                          },
                          icon: const Icon(Icons.calendar_today, size: 16),
                          label: Text(
                            DateFormat('dd MMM yyyy').format(pickedDate),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          initialValue: durationMins,
                          decoration: const InputDecoration(
                            labelText: 'Duration',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          items: const [
                            DropdownMenuItem(value: 60, child: Text('60 mins')),
                            DropdownMenuItem(value: 90, child: Text('90 mins')),
                            DropdownMenuItem(value: 120, child: Text('120 mins')),
                            DropdownMenuItem(value: 180, child: Text('180 mins')),
                          ],
                          onChanged: (v) {
                            if (v != null) setDlg(() => durationMins = v);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: sizeCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                              labelText: 'Guests',
                              border: OutlineInputBorder()),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: selectedSlot,
                          decoration: const InputDecoration(
                            labelText: 'Time Slot',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          items: _timeSlots
                              .map((s) =>
                                  DropdownMenuItem(value: s, child: Text(s)))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setDlg(() => selectedSlot = v);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: table,
                    decoration: const InputDecoration(
                      labelText: 'Assign Table',
                      border: OutlineInputBorder(),
                    ),
                    items: allTables
                        .map((t) => DropdownMenuItem(
                              value: t,
                              child: Text('$t (${store.tableCapacity(t)} seats)'),
                            ))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setDlg(() => table = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: waiterCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Assigned Waiter (Optional)',
                        border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: notesCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Special Request / Notes (Optional)',
                        border: OutlineInputBorder()),
                  ),
                  if (errMsg != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEE2E2),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFDC2626)),
                      ),
                      child: Text(
                        errMsg!,
                        style: const TextStyle(
                          color: Color(0xFFB91C1C),
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            OutlinedButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFC62828),
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                if (nameCtrl.text.trim().isEmpty) {
                  setDlg(() => errMsg = 'Guest name is required.');
                  return;
                }
                final party = int.tryParse(sizeCtrl.text.trim()) ?? 0;
                if (party <= 0) {
                  setDlg(() => errMsg = 'Party size must be at least 1 guest.');
                  return;
                }
                final cap = store.tableCapacity(table);
                if (party > cap) {
                  setDlg(() => errMsg =
                      '$table supports max $cap ${cap == 1 ? 'seat' : 'seats'} (requested $party guests). Please pick a larger table.');
                  return;
                }
                final candidate = TableReservation(
                  id: 'res_${DateTime.now().millisecondsSinceEpoch}',
                  guestName: nameCtrl.text.trim(),
                  phone: phoneCtrl.text.trim(),
                  partySize: party,
                  tableNumber: table,
                  reservationDate: DateFormat('yyyy-MM-dd').format(pickedDate),
                  timeSlot: selectedSlot,
                  durationMinutes: durationMins,
                  assignedWaiter: waiterCtrl.text.trim(),
                  notes: notesCtrl.text.trim(),
                  status: 'Confirmed',
                );
                final addErr = await store.addReservation(candidate);
                if (addErr != null) {
                  setDlg(() => errMsg = addErr);
                  return;
                }
                final waiterName = waiterCtrl.text.trim();
                if (waiterName.isNotEmpty) {
                  await store.assignTableWaiter(table, waiterName);
                }
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Confirm Booking'),
            ),
          ],
        ),
      ),
    );
    } finally {
      nameCtrl.dispose();
      phoneCtrl.dispose();
      sizeCtrl.dispose();
      waiterCtrl.dispose();
      notesCtrl.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<POSStore>();
    const barGold = Color(0xFFFFC107);
    const barDarkGold = Color(0xFFB45309);
    final waiting =
        store.reservations.where((r) => r.status == 'Waiting').length;
    final confirmed =
        store.reservations.where((r) => r.status == 'Confirmed').length;
    final seated =
        store.reservations.where((r) => r.status == 'Seated').length;
    final cancelled =
        store.reservations.where((r) => r.status == 'Cancelled').length;
    final filtered = _statusFilter == 'All'
        ? store.reservations
        : store.reservations
            .where((r) => r.status == _statusFilter)
            .toList();

    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            runSpacing: 10,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ('All', store.reservations.length),
                  ('Waiting', waiting),
                  ('Confirmed', confirmed),
                  ('Seated', seated),
                  ('No-Show',
                      store.reservations.where((r) => r.status == 'No-Show').length),
                  ('Cancelled', cancelled),
                ].map((entry) {
                  final status = entry.$1;
                  final count = entry.$2;
                  final sel = _statusFilter == status;
                  return ChoiceChip(
                    label: Text('$status ($count)'),
                    selected: sel,
                    showCheckmark: false,
                    selectedColor: barGold,
                    backgroundColor: Colors.white,
                    labelStyle: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                      color: sel
                          ? const Color(0xFF111827)
                          : const Color(0xFF374151),
                    ),
                    onSelected: (_) => setState(() => _statusFilter = status),
                  );
                }).toList(),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: barGold,
                  foregroundColor: const Color(0xFF111827),
                  minimumSize: const Size(0, 48),
                ),
                onPressed: () => _openNewResDialog(context, store),
                icon: const Icon(Icons.add),
                label: const Text('New Table Booking',
                    style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: filtered.isEmpty
                ? Center(
                    child: Text(
                      'No ${_statusFilter == 'All' ? '' : '$_statusFilter '}table bookings.',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  )
                : ListView.separated(
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, idx) {
                      final r = filtered[idx];
                return Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border:
                        Border.all(color: const Color(0xFFCBD5E1), width: 1.5),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF3C7),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: barDarkGold),
                        ),
                        child: Text('${r.partySize} ${r.partySize == 1 ? 'Guest' : 'Guests'}',
                            style: const TextStyle(
                              color: Color(0xFF92400E),
                              fontWeight: FontWeight.w800,
                              fontSize: 14,
                            )),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(r.guestName,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 17,
                                  color: Color(0xFF111827),
                                )),
                            Text(
                              '${r.tableNumber} • ${r.reservationDate.isNotEmpty ? '${r.reservationDate} • ' : ''}${r.timeSlot} (${r.durationMinutes}m) • Ph: ${r.phone}'
                              '${r.assignedWaiter.isNotEmpty ? ' • Waiter: ${r.assignedWaiter}' : ''}',
                              style: const TextStyle(
                                  color: Color(0xFF374151), fontSize: 13.5),
                            ),
                            if (r.notes.isNotEmpty)
                              Text('Note: ${r.notes}',
                                  style: const TextStyle(
                                      color: Color(0xFF64748B), fontSize: 12)),
                          ],
                        ),
                      ),
                      if (r.phone.trim().isNotEmpty)
                        IconButton(
                          tooltip: 'Send SMS Booking Confirmation',
                          icon: const Icon(Icons.sms_outlined,
                              size: 20, color: Color(0xFF1D4ED8)),
                          onPressed: () {
                            final msg = Uri.encodeComponent(
                                'Hello ${r.guestName}, your table reservation (${r.tableNumber}, ${r.partySize} guests) for ${r.reservationDate} ${r.timeSlot} at ${store.storeProfile.hotelName} is ${r.status}.');
                            dl.openExternalUrl('sms:${r.phone}?body=$msg');
                          },
                        ),
                      if (r.status == 'Waiting' || r.status == 'Confirmed')
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: OutlinedButton(
                            onPressed: () {
                              store.updateReservationStatus(r.id, 'Seated');
                              final isBar =
                                  store.barTables.contains(r.tableNumber);
                              store.setActiveSection(
                                  isBar ? 'bar' : 'restaurant');
                              store.setTable(r.tableNumber);
                              final canBothSections =
                                  (store.currentUser?.role.canAccessBar ??
                                          false) &&
                                      (store.currentUser?.role
                                              .canAccessRestaurant ??
                                          false) &&
                                      store.storeProfile.barBillingEnabled &&
                                      store.storeProfile.kitchenBillingEnabled;
                              store.setNavIndex(
                                  (!isBar && canBothSections) ? 1 : 0);
                            },
                            child: const Text('Seat Now'),
                          ),
                        ),
                      if (r.status != 'Cancelled')
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: TextButton(
                            style: TextButton.styleFrom(
                              foregroundColor: const Color(0xFFC62828),
                            ),
                            onPressed: () => store.updateReservationStatus(
                                r.id, 'Cancelled'),
                            child: const Text('Cancel'),
                          ),
                        ),
                      DropdownButton<String>(
                        value: const [
                          'Waiting',
                          'Confirmed',
                          'Seated',
                          'No-Show',
                          'Cancelled',
                        ].contains(r.status)
                            ? r.status
                            : 'Waiting',
                        dropdownColor: Colors.white,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF111827),
                        ),
                        items: const [
                          'Waiting',
                          'Confirmed',
                          'Seated',
                          'No-Show',
                          'Cancelled',
                        ]
                            .map((s) =>
                                DropdownMenuItem(value: s, child: Text(s)))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) {
                            store.updateReservationStatus(r.id, v);
                          }
                        },
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete_outline,
                            size: 22, color: Color(0xFFC62828)),
                        onPressed: () => store.deleteReservation(r.id),
                      ),
                    ],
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

class _CouponsTab extends StatelessWidget {
  const _CouponsTab();

  Future<void> _openAddCouponDialog(BuildContext context, POSStore store) async {
    final codeCtrl = TextEditingController();
    final valCtrl = TextEditingController(text: '10');
    final minCtrl = TextEditingController(text: '300');
    final maxCapCtrl = TextEditingController();
    final usageLimitCtrl = TextEditingController();
    String type = 'percent';
    bool excludeLiquor = false;
    DateTime? expiresAt;
    String? errorMsg;

    try {
      await showDialog(
        context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Add Discount Code'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: codeCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Discount Code (e.g. HAPPY20)',
                        border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 12),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'percent', label: Text('% Discount')),
                      ButtonSegment(value: 'flat', label: Text('Flat ₹ Off')),
                    ],
                    selected: {type},
                    onSelectionChanged: (s) => setDlg(() {
                      type = s.first;
                      errorMsg = null;
                    }),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: valCtrl,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText:
                                type == 'percent' ? 'Percent (%)' : 'Amount (₹)',
                            border: const OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: minCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Min Bill (₹)',
                            border: OutlineInputBorder(),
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
                          controller: maxCapCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Max Discount Cap (₹)',
                            hintText: 'No cap',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: usageLimitCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Usage Limit',
                            hintText: 'Unlimited',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final picked = await showDatePicker(
                              context: ctx,
                              initialDate: expiresAt ??
                                  DateTime.now().add(const Duration(days: 30)),
                              firstDate: DateTime.now(),
                              lastDate: DateTime.now()
                                  .add(const Duration(days: 730)),
                            );
                            if (picked != null) {
                              setDlg(() => expiresAt = picked);
                            }
                          },
                          icon: const Icon(Icons.event_available, size: 17),
                          label: Text(
                            expiresAt == null
                                ? 'Set Expiry Date (Optional)'
                                : 'Expires: ${DateFormat('dd MMM yyyy').format(expiresAt!)}',
                          ),
                        ),
                      ),
                      if (expiresAt != null)
                        IconButton(
                          tooltip: 'Clear Expiry',
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: () => setDlg(() => expiresAt = null),
                        ),
                    ],
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Exclude Liquor / Bar Alcohol Items',
                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                    value: excludeLiquor,
                    onChanged: (v) => setDlg(() => excludeLiquor = v),
                  ),
                  if (errorMsg != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      errorMsg!,
                      style: const TextStyle(
                        color: Color(0xFFC62828),
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            OutlinedButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFC62828),
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                final val = double.tryParse(valCtrl.text) ?? 0;
                final minO = double.tryParse(minCtrl.text) ?? 0;
                final cap = double.tryParse(maxCapCtrl.text);
                final limit = int.tryParse(usageLimitCtrl.text);
                final err = store.addCoupon(
                  codeCtrl.text,
                  type,
                  val,
                  minO,
                  expiresAt: expiresAt,
                  maxUses: limit,
                  maxDiscountCap: cap,
                  excludeLiquor: excludeLiquor,
                );
                if (err != null) {
                  setDlg(() => errorMsg = err);
                  return;
                }
                Navigator.pop(ctx);
              },
              child: const Text('Save Code'),
            ),
          ],
        ),
      ),
    );
    } finally {
      codeCtrl.dispose();
      valCtrl.dispose();
      minCtrl.dispose();
      maxCapCtrl.dispose();
      usageLimitCtrl.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<POSStore>();
    const barGold = Color(0xFFFFC107);
    const barDarkGold = Color(0xFFB45309);

    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            runSpacing: 10,
            children: [
              const Text('Active Discount Codes',
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF111827),
                  )),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: barGold,
                  foregroundColor: const Color(0xFF111827),
                  minimumSize: const Size(0, 48),
                ),
                onPressed: () => _openAddCouponDialog(context, store),
                icon: const Icon(Icons.add),
                label: const Text('Add Discount Code',
                    style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: ListView.separated(
              itemCount: store.coupons.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, idx) {
                final cp = store.coupons[idx];
                return Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border:
                        Border.all(color: const Color(0xFFCBD5E1), width: 1.5),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 7),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF3C7),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: barDarkGold),
                        ),
                        child: Text(cp.code,
                            style: const TextStyle(
                              color: Color(0xFF92400E),
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                            )),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${cp.type == 'percent' ? '${cp.value.toStringAsFixed(0)}% OFF' : '₹${cp.value.toStringAsFixed(0)} FLAT OFF'} • Min Bill ₹${cp.minOrder.toStringAsFixed(0)}'
                              '${cp.maxDiscountCap != null ? ' • Cap ₹${cp.maxDiscountCap!.toStringAsFixed(0)}' : ''}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                                color: Color(0xFF111827),
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              [
                                cp.maxUses != null
                                    ? 'Used ${cp.usedCount}/${cp.maxUses}'
                                    : 'Used ${cp.usedCount}x (Unlimited)',
                                if (cp.expiresAt != null)
                                  'Exp: ${DateFormat('dd MMM yyyy').format(cp.expiresAt!)}${cp.isExpired ? ' (EXPIRED)' : ''}',
                                if (cp.excludeLiquor) 'Excludes Liquor',
                              ].join(' • '),
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: (cp.isExpired || cp.isUsageExhausted)
                                    ? const Color(0xFFC62828)
                                    : const Color(0xFF475569),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Switch(
                        value: cp.isActive,
                        onChanged: (_) => store.toggleCoupon(cp.id),
                      ),
                      IconButton(
                        tooltip: 'Delete coupon ${cp.code}',
                        icon: const Icon(Icons.delete_outline,
                            size: 22, color: Color(0xFFC62828)),
                        onPressed: () => store.deleteCoupon(cp.id),
                      ),
                    ],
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
