import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/models.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart';
import '../services/config_service.dart';
import '../services/pdf_service.dart';
import '../theme/app_theme.dart';
import '../utils/csv_exporter.dart';
import '../utils/url_launcher_helper.dart';
import '../widgets/new_reservation_dialog.dart';
import '../widgets/reservation_detail_dialog.dart';

class DashboardScreen extends StatefulWidget {
  final Function(int) onNavigate;
  const DashboardScreen({super.key, required this.onNavigate});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final ApiService _api = ApiService();
  final AuthService _auth = AuthService();
  final ConfigService _config = ConfigService();
  List<Room> _rooms = [];
  List<Reservation> _reservations = [];
  double _monthlyRevenueTarget = 300000.0;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _loading = true);
    final rooms = await _api.getRooms();
    final reservations = await _api.getReservations();
    final settings = await _api.getSettings();
    final target = (settings['monthlyRevenueTarget'] as num?)?.toDouble() ?? 300000.0;
    if (!mounted) return;
    setState(() {
      _rooms = rooms;
      _reservations = reservations;
      _monthlyRevenueTarget = target;
      _loading = false;
    });
  }

  Future<void> _showSetRevenueTargetDialog() async {
    final controller = TextEditingController(text: _monthlyRevenueTarget.toStringAsFixed(0));
    try {
      await showDialog(
        context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppTheme.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(Icons.track_changes, color: AppTheme.primary, size: 20),
              ),
              const SizedBox(width: 12),
              const Text('Monthly Revenue Target', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Configure your monthly target for Hotel Varkala Park. Progress and pacing will update across all administrative devices.',
                style: TextStyle(fontSize: 13, color: AppTheme.textSecondary),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: controller,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Target Amount (₹)',
                  prefixText: '₹ ',
                  border: OutlineInputBorder(),
                  hintText: 'e.g. 300000',
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [
                  ActionChip(
                    label: const Text('₹2,50,000'),
                    onPressed: () => setDState(() => controller.text = '250000'),
                  ),
                  ActionChip(
                    label: const Text('₹3,00,000'),
                    onPressed: () => setDState(() => controller.text = '300000'),
                  ),
                  ActionChip(
                    label: const Text('₹5,00,000'),
                    onPressed: () => setDState(() => controller.text = '500000'),
                  ),
                  ActionChip(
                    label: const Text('₹10,00,000'),
                    onPressed: () => setDState(() => controller.text = '1000000'),
                  ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogCtx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                final val = double.tryParse(controller.text.trim()) ?? _monthlyRevenueTarget;
                setState(() => _monthlyRevenueTarget = val);
                Navigator.pop(dialogCtx);
                await _api.saveSettings({'monthlyRevenueTarget': val});
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Monthly Revenue Target updated to ₹${NumberFormat('#,##,###').format(val)}')),
                  );
                }
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primary,
                foregroundColor: Colors.white,
              ),
              child: const Text('Save Target'),
            ),
          ],
        ),
      ),
    );
    } finally {
      controller.dispose();
    }
  }

  void _openReservationDetail(Reservation res) {
    showDialog(
      context: context,
      builder: (_) => ReservationDetailDialog(
        reservation: res,
        onRefresh: _loadData,
      ),
    );
  }

  // Arrivals table filtering and sorting
  String _arrivalsDateFilter = 'ALL'; // ALL, TODAY, UPCOMING, IN_HOUSE
  String _arrivalsSortColumn = 'checkInDate'; // checkInDate, guestName, roomNumber, totalAmount
  bool _arrivalsSortAscending = true;
  String _arrivalsSearchQuery = '';
  final TextEditingController _arrivalsSearchCtrl = TextEditingController();

  @override
  void dispose() {
    _arrivalsSearchCtrl.dispose();
    super.dispose();
  }

  List<Reservation> _getSortedAndFilteredArrivals() {
    var list = List<Reservation>.from(_reservations);
    final now = DateTime.now();
    final todayStr = DateFormat('yyyy-MM-dd').format(now);

    if (_arrivalsDateFilter == 'TODAY') {
      list = list.where((r) => r.status != 'CANCELLED' && (r.checkInDate == todayStr || r.checkOutDate == todayStr)).toList();
    } else if (_arrivalsDateFilter == 'UPCOMING') {
      list = list.where((r) => r.status != 'CANCELLED' && r.status != 'CHECKED_OUT' && r.checkInDate.compareTo(todayStr) >= 0).toList();
    } else if (_arrivalsDateFilter == 'IN_HOUSE') {
      list = list.where((r) => r.status == 'CHECKED_IN' || r.status == 'IN_HOUSE').toList();
    }

    if (_arrivalsSearchQuery.trim().isNotEmpty) {
      final q = _arrivalsSearchQuery.trim().toLowerCase();
      final qNoHash = q.startsWith('#') ? q.substring(1) : q;
      list = list.where((r) =>
        r.guestName.toLowerCase().contains(q) ||
        (r.guestPhone ?? '').toLowerCase().contains(q) ||
        r.guestEmail.toLowerCase().contains(q) ||
        r.roomNumber.toLowerCase().contains(q) ||
        r.channelName.toLowerCase().contains(q) ||
        r.reservationNumber.toLowerCase().contains(qNoHash),
      ).toList();
    }

    list.sort((a, b) {
      int cmp = 0;
      switch (_arrivalsSortColumn) {
        case 'guestName':
          cmp = a.guestName.toLowerCase().compareTo(b.guestName.toLowerCase());
          break;
        case 'roomNumber':
          final rA = int.tryParse(a.roomNumber) ?? 0;
          final rB = int.tryParse(b.roomNumber) ?? 0;
          cmp = rA.compareTo(rB);
          break;
        case 'checkInDate':
          cmp = a.checkInDate.compareTo(b.checkInDate);
          break;
        case 'totalAmount':
          cmp = a.grandTotal.compareTo(b.grandTotal);
          break;
        default:
          cmp = a.checkInDate.compareTo(b.checkInDate);
      }
      return _arrivalsSortAscending ? cmp : -cmp;
    });

    return list;
  }

  void _toggleArrivalsSort(String column) {
    setState(() {
      if (_arrivalsSortColumn == column) {
        _arrivalsSortAscending = !_arrivalsSortAscending;
      } else {
        _arrivalsSortColumn = column;
        _arrivalsSortAscending = true;
      }
    });
  }

  String _getSortLabel() {
    switch (_arrivalsSortColumn) {
      case 'checkInDate':
        return _arrivalsSortAscending ? 'Date (Earliest)' : 'Date (Latest)';
      case 'guestName':
        return _arrivalsSortAscending ? 'Guest Name (A-Z)' : 'Guest Name (Z-A)';
      case 'roomNumber':
        return _arrivalsSortAscending ? 'Room (Asc)' : 'Room (Desc)';
      case 'totalAmount':
        return _arrivalsSortAscending ? 'Folio (Low-High)' : 'Folio (High-Low)';
      default:
        return 'Date';
    }
  }

  Widget _buildScopePill(String label, String value, String current, Function(String) onSelect) {
    final active = current == value;
    return InkWell(
      onTap: () => onSelect(value),
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: active ? AppTheme.primary : Colors.white,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: active ? AppTheme.primary : AppTheme.borderStrong),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: active ? FontWeight.bold : FontWeight.w500,
            color: active ? Colors.white : AppTheme.textPrimary,
          ),
        ),
      ),
    );
  }

  Widget _filterPill(String label, String value) {
    final active = _arrivalsDateFilter == value;
    return InkWell(
      onTap: () => setState(() => _arrivalsDateFilter = value),
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: active ? AppTheme.primary : AppTheme.surfaceLow,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: active ? AppTheme.primary : AppTheme.borderStrong),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: active ? FontWeight.bold : FontWeight.w600,
            color: active ? Colors.white : AppTheme.textPrimary,
          ),
        ),
      ),
    );
  }

  void _exportFinancialCsv({List<Reservation>? customReservations, String? sortDescription}) {
    if (!_auth.canViewRevenue) return;
    final list = customReservations ?? _reservations;
    final buffer = StringBuffer();
    final gstPct = _config.gstPercent;
    final totalRev = list.fold<double>(0.0, (sum, r) => sum + r.grandTotal);
    final effectiveRev = totalRev;
    final baseAccommodation = _config.extractNetPortion(effectiveRev);
    final gstTax = _config.extractTaxPortion(effectiveRev);

    final occupancySummaries = Reservation.summarizeOccupancy(list);
    final distinctRooms = list
        .where((r) => r.status.trim().toUpperCase() != 'CANCELLED')
        .map((r) => r.roomNumber.trim())
        .where((rm) => rm.isNotEmpty)
        .toSet()
        .length;
    final totalRoomDays =
        occupancySummaries.fold<int>(0, (sum, o) => sum + o.totalRoomDays);

    buffer.writeln(
      'Folio #,Guest Name,Phone,Email,Room Number,Room Type,Check-in Date,Check-out Date,Days Occupied,Booking Channel,Checkout Payment Mode,Base Tariff (INR),GST (${gstPct.toStringAsFixed(1)}% INR),Total Folio (INR),Payment Status,Stay Status',
    );

    for (final r in list) {
      final base = _config.extractNetPortion(r.grandTotal);
      final gst = _config.extractTaxPortion(r.grandTotal);
      buffer.writeln(
        '"#${r.reservationNumber}","${r.effectiveInvoiceGuestName.replaceAll('"', '""')}","${(r.guestPhone ?? "").replaceAll('"', '""')}","${r.guestEmail.replaceAll('"', '""')}","${r.roomNumber}","${r.roomTypeName.replaceAll('"', '""')}","${r.checkInDate}","${r.checkOutDate}","${r.stayDays}","${r.channelName}","${r.effectiveCheckoutPaymentMethod}","${base.toStringAsFixed(2)}","${gst.toStringAsFixed(2)}","${r.grandTotal.toStringAsFixed(2)}","${r.paymentStatus}","${r.status}"',
      );
    }

    buffer.writeln('');
    buffer.writeln('ROOM OCCUPANCY SUMMARY');
    buffer.writeln('Guest / Group,Rooms Occupied Count,Room Numbers,Stay Dates,Days / Stay,Total Room-Days,Checkout Payment Mode,Total Billing (INR)');
    for (final o in occupancySummaries) {
      buffer.writeln(
        '"${o.guestName.replaceAll('"', '""')}","${o.roomsOccupiedCount}","${o.roomNumbers.join(', ')}","${o.dateRangeLabel}","${o.daysPerStay}","${o.totalRoomDays}","${o.checkoutPaymentMode.replaceAll('"', '""')}","${o.totalBilling.toStringAsFixed(2)}"',
      );
    }

    buffer.writeln('');
    buffer.writeln('FINANCIAL SUMMARY AUDIT');
    buffer.writeln('Metric,Amount (INR)');
    buffer.writeln('"Distinct Rooms Occupied","$distinctRooms"');
    buffer.writeln('"Total Occupied Room-Days","$totalRoomDays"');
    buffer.writeln('"Total Realized Revenue","${effectiveRev.toStringAsFixed(2)}"');
    buffer.writeln('"Hospitality GST ($gstPct%)","${gstTax.toStringAsFixed(2)}"');
    buffer.writeln('"Net Accommodation Payout","${baseAccommodation.toStringAsFixed(2)}"');
    buffer.writeln('"Exported Records Count","${list.length}"');
    if (sortDescription != null) {
      buffer.writeln('"Sorting Order","$sortDescription"');
    }

    final dateStr = DateFormat('yyyy-MM-dd').format(DateTime.now());
    final fileName = 'Varkala_Park_Detailed_Ledger_$dateStr.csv';

    CsvExporter.exportCsv(content: buffer.toString(), fileName: fileName);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.check_circle, color: Colors.white, size: 16),
            const SizedBox(width: 8),
            Expanded(child: Text('Downloaded $fileName (${list.length} records) successfully!')),
          ],
        ),
        backgroundColor: const Color(0xFF166534),
        duration: const Duration(seconds: 4),
      ),
    );
  }

  void _showDownloadReportsModal() {
    if (!_auth.canViewRevenue) return;
    final totalRev = _reservations.fold<double>(0.0, (sum, r) => sum + r.grandTotal);
    final effectiveRev = totalRev;
    final occupiedCount = _rooms.where((r) => r.status == 'OCCUPIED').length;
    final totalRooms = _rooms.isNotEmpty ? _rooms.length : 12;
    final occupancyPct = totalRooms > 0 ? ((occupiedCount / totalRooms) * 100).round().clamp(0, 100) : 0;
    final arrivals = _reservations.where((r) => r.status == 'CONFIRMED').length;
    final inHouse = _reservations.where((r) => r.status == 'CHECKED_IN').length;
    final departures = _reservations.where((r) => r.status == 'CHECKED_OUT').length;

    showDialog(
      context: context,
      builder: (ctx) {
        String reportDateFilter = 'ALL'; // ALL, TODAY, WEEK, MONTH, CUSTOM
        String reportSortOrder = 'DATE_ASC'; // DATE_ASC, DATE_DESC, NAME_ASC, FOLIO_DESC, ROOM_ASC
        DateTimeRange? customRange;

        return StatefulBuilder(
          builder: (dialogCtx, setDialogState) {
            List<Reservation> targetReservations = List<Reservation>.from(_reservations);
            final now = DateTime.now();
            final todayStr = DateFormat('yyyy-MM-dd').format(now);

            if (reportDateFilter == 'TODAY') {
              targetReservations = targetReservations.where((r) => r.checkInDate == todayStr || r.checkOutDate == todayStr).toList();
            } else if (reportDateFilter == 'WEEK') {
              final weekStart = now.subtract(Duration(days: now.weekday - 1));
              final weekEnd = weekStart.add(const Duration(days: 6));
              targetReservations = targetReservations.where((r) {
                try {
                  final d = DateTime.parse(r.checkInDate);
                  return !d.isBefore(weekStart.subtract(const Duration(days: 1))) && !d.isAfter(weekEnd.add(const Duration(days: 1)));
                } catch (_) {
                  return true;
                }
              }).toList();
            } else if (reportDateFilter == 'MONTH') {
              final monthStr = DateFormat('yyyy-MM').format(now);
              targetReservations = targetReservations.where((r) => r.checkInDate.startsWith(monthStr)).toList();
            } else if (reportDateFilter == 'CUSTOM' && customRange != null) {
              targetReservations = targetReservations.where((r) {
                try {
                  final d = DateTime.parse(r.checkInDate);
                  return !d.isBefore(customRange!.start.subtract(const Duration(days: 1))) && !d.isAfter(customRange!.end.add(const Duration(days: 1)));
                } catch (_) {
                  return true;
                }
              }).toList();
            }

            // Sort
            if (reportSortOrder == 'DATE_ASC') {
              targetReservations.sort((a, b) => a.checkInDate.compareTo(b.checkInDate));
            } else if (reportSortOrder == 'DATE_DESC') {
              targetReservations.sort((a, b) => b.checkInDate.compareTo(a.checkInDate));
            } else if (reportSortOrder == 'NAME_ASC') {
              targetReservations.sort((a, b) => a.guestName.toLowerCase().compareTo(b.guestName.toLowerCase()));
            } else if (reportSortOrder == 'FOLIO_DESC') {
              targetReservations.sort((a, b) => b.grandTotal.compareTo(a.grandTotal));
            } else if (reportSortOrder == 'ROOM_ASC') {
              targetReservations.sort((a, b) => (int.tryParse(a.roomNumber) ?? 0).compareTo(int.tryParse(b.roomNumber) ?? 0));
            }

            final reportRev = targetReservations.fold<double>(0.0, (sum, r) => sum + r.grandTotal);
            final effectiveRevForReport = reportRev > 0 ? reportRev : effectiveRev;
            final baseAccomForReport = _config.extractNetPortion(effectiveRevForReport);
            final gstTaxForReport = _config.extractTaxPortion(effectiveRevForReport);

            return AlertDialog(
              backgroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              title: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFCBD5E1)),
                    ),
                    child: const Icon(Icons.description_outlined, color: AppTheme.primary, size: 20),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Download Detailed Reports',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                        ),
                        Text(
                          'Official PDF and CSV management reports & audits with date range & sorting',
                          style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 600,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Scope & Date Sorting Options Container
                      Container(
                        padding: const EdgeInsets.all(12),
                        margin: const EdgeInsets.only(bottom: 14),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFCBD5E1)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Row(
                                  children: [
                                    Icon(Icons.filter_list, size: 14, color: AppTheme.primary),
                                    SizedBox(width: 6),
                                    Text(
                                      'Report Data Scope & Date Sorting',
                                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: AppTheme.textPrimary),
                                    ),
                                  ],
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: AppTheme.primaryContainer.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: AppTheme.primaryContainer.withValues(alpha: 0.3)),
                                  ),
                                  child: Text(
                                    '${targetReservations.length} of ${_reservations.length} records selected',
                                    style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: AppTheme.primary),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            // Date Range Row
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                const Text('Date Range: ', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppTheme.textSecondary)),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Wrap(
                                    spacing: 5,
                                    runSpacing: 5,
                                    children: [
                                      _buildScopePill('All Records', 'ALL', reportDateFilter, (val) => setDialogState(() => reportDateFilter = val)),
                                      _buildScopePill('Today', 'TODAY', reportDateFilter, (val) => setDialogState(() => reportDateFilter = val)),
                                      _buildScopePill('This Week', 'WEEK', reportDateFilter, (val) => setDialogState(() => reportDateFilter = val)),
                                      _buildScopePill('This Month', 'MONTH', reportDateFilter, (val) => setDialogState(() => reportDateFilter = val)),
                                      InkWell(
                                        onTap: () async {
                                          final picked = await showDateRangePicker(
                                            context: dialogCtx,
                                            firstDate: DateTime(2025),
                                            lastDate: DateTime(2028),
                                            initialDateRange: customRange ?? DateTimeRange(
                                              start: DateTime.now().subtract(const Duration(days: 7)),
                                              end: DateTime.now(),
                                            ),
                                          );
                                          if (picked != null) {
                                            setDialogState(() {
                                              customRange = picked;
                                              reportDateFilter = 'CUSTOM';
                                            });
                                          }
                                        },
                                        borderRadius: BorderRadius.circular(6),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                          decoration: BoxDecoration(
                                            color: reportDateFilter == 'CUSTOM' ? AppTheme.primary : Colors.white,
                                            borderRadius: BorderRadius.circular(6),
                                            border: Border.all(color: reportDateFilter == 'CUSTOM' ? AppTheme.primary : AppTheme.borderStrong),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(Icons.date_range, size: 12, color: reportDateFilter == 'CUSTOM' ? Colors.white : AppTheme.textPrimary),
                                              const SizedBox(width: 4),
                                              Text(
                                                customRange == null
                                                    ? 'Custom Range...'
                                                    : '${DateFormat('dd MMM').format(customRange!.start)} - ${DateFormat('dd MMM').format(customRange!.end)}',
                                                style: TextStyle(
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w600,
                                                  color: reportDateFilter == 'CUSTOM' ? Colors.white : AppTheme.textPrimary,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            // Sort Order Row
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                const Text('Sort By: ', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppTheme.textSecondary)),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Wrap(
                                    spacing: 5,
                                    runSpacing: 5,
                                    children: [
                                      _buildScopePill('Date: Earliest First', 'DATE_ASC', reportSortOrder, (val) => setDialogState(() => reportSortOrder = val)),
                                      _buildScopePill('Date: Latest First', 'DATE_DESC', reportSortOrder, (val) => setDialogState(() => reportSortOrder = val)),
                                      _buildScopePill('Guest Name (A-Z)', 'NAME_ASC', reportSortOrder, (val) => setDialogState(() => reportSortOrder = val)),
                                      _buildScopePill('Folio (High-Low)', 'FOLIO_DESC', reportSortOrder, (val) => setDialogState(() => reportSortOrder = val)),
                                      _buildScopePill('Room #', 'ROOM_ASC', reportSortOrder, (val) => setDialogState(() => reportSortOrder = val)),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),

                      _reportOptionCard(
                        icon: Icons.picture_as_pdf,
                        iconColor: const Color(0xFFDC2626),
                        title: 'Detailed Operations & Arrivals Report (PDF)',
                        subtitle: 'Comprehensive multi-page manifest with guest names, phones, rooms, stay dates, channels, folios, payment & KYC status (${targetReservations.length} records).',
                        buttonLabel: 'Download PDF',
                        onPressed: () {
                          final periodLabel = switch (reportDateFilter) {
                            'TODAY' => 'Today',
                            'WEEK' => 'This Week',
                            'MONTH' => 'This Month (1 Month)',
                            'CUSTOM' when customRange != null =>
                              '${DateFormat('dd MMM').format(customRange!.start)} - ${DateFormat('dd MMM yyyy').format(customRange!.end)}',
                            _ => 'All Records',
                          };
                          Navigator.pop(ctx);
                          PdfService.generateAndPrintDetailedOperationsReport(
                            property: _config.property,
                            reservations: targetReservations,
                            rooms: _rooms,
                            occupancyPct: occupancyPct,
                            arrivalsCount: arrivals,
                            inHouseCount: inHouse,
                            departuresCount: departures,
                            totalRevenue: effectiveRevForReport,
                            periodLabel: periodLabel,
                          );
                        },
                      ),
                      const SizedBox(height: 10),
                      _reportOptionCard(
                        icon: Icons.table_view_outlined,
                        iconColor: const Color(0xFF059669),
                        title: 'Financial & Guest Ledger (CSV / Excel)',
                        subtitle: 'Itemized raw booking spreadsheet with breakdown of net tariffs, 5% GST, totals, and guest details ready for Excel (${targetReservations.length} records).',
                        buttonLabel: 'Export CSV',
                        onPressed: () {
                          Navigator.pop(ctx);
                          _exportFinancialCsv(
                            customReservations: targetReservations,
                            sortDescription: reportSortOrder,
                          );
                        },
                      ),
                      const SizedBox(height: 10),
                      _reportOptionCard(
                        icon: Icons.account_balance_outlined,
                        iconColor: const Color(0xFF004AC6),
                        title: 'Financial & Hospitality GST Audit Report (PDF)',
                        subtitle: 'Formal financial report with Gross Realized Revenue, CGST + SGST tax collections, ADR, and RevPAR breakdown (${targetReservations.length} records).',
                        buttonLabel: 'Download PDF',
                        onPressed: () {
                          Navigator.pop(ctx);
                          PdfService.generateAndPrintFinancialReport(
                            property: _config.property,
                            reservations: targetReservations,
                            totalRevenue: effectiveRevForReport,
                            gstTax: gstTaxForReport,
                            baseAccommodation: baseAccomForReport,
                          );
                        },
                      ),
                      const SizedBox(height: 10),
                      _reportOptionCard(
                        icon: Icons.receipt_long_outlined,
                        iconColor: const Color(0xFF0284C7),
                        title: 'All Guest Invoices - Batch Tax Invoices (PDF)',
                        subtitle: 'Individual GST Tax Invoices for every registered guest formatted exactly like the official resort template (${targetReservations.length} invoices).',
                        buttonLabel: 'Download All Invoices',
                        onPressed: () {
                          Navigator.pop(ctx);
                          PdfService.generateAndPrintAllInvoicesBatch(
                            reservations: targetReservations,
                            property: _config.property,
                          );
                        },
                      ),
                      const SizedBox(height: 10),
                      _reportOptionCard(
                        icon: Icons.menu_book_outlined,
                        iconColor: const Color(0xFF475569),
                        title: 'Hotel PMS Comprehensive User Manual (PDF)',
                        subtitle: 'Official guide covering all PMS modules, roles, billing, OTA connections, and staff access controls.',
                        buttonLabel: 'Download Guide',
                        onPressed: () {
                          Navigator.pop(ctx);
                          UrlLauncherHelper.openUrl('/Hotel_Varkala_Park_PMS_User_Manual.pdf');
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Downloading Hotel PMS User Manual PDF...')),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Close', style: TextStyle(color: Color(0xFF64748B), fontWeight: FontWeight.w600)),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _reportOptionCard({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required String buttonLabel,
    required VoidCallback onPressed,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, color: iconColor, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: Color(0xFF0F172A))),
                const SizedBox(height: 2),
                Text(subtitle, style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                const SizedBox(height: 8),
                ElevatedButton.icon(
                  onPressed: onPressed,
                  icon: const Icon(Icons.download, size: 14, color: Colors.white),
                  label: Text(buttonLabel, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF004AC6),
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator(color: AppTheme.primaryContainer));
    }

    final todayStr = DateFormat('yyyy-MM-dd').format(DateTime.now());
    final inHouseGuests = _reservations.where((r) => r.status == 'CHECKED_IN' || r.status == 'IN_HOUSE').length;
    final activeInHouseRooms = _reservations
        .where((r) => r.status == 'CHECKED_IN' || r.status == 'IN_HOUSE')
        .map((r) => r.roomNumber)
        .toSet()
        .length;
    final totalRooms = _rooms.isNotEmpty ? _rooms.length : 15;
    final arrivalsTodayList = _reservations
        .where((r) => r.status != 'CANCELLED' && r.checkInDate == todayStr)
        .toList();
    final arrivals = arrivalsTodayList.length;
    final checkedInToday = arrivalsTodayList
        .where((r) => r.status == 'CHECKED_IN' || r.status == 'IN_HOUSE' || r.status == 'CHECKED_OUT')
        .length;
    final pendingArrivalsToday = arrivalsTodayList
        .where((r) => r.status == 'CONFIRMED' || r.status == 'PENDING')
        .length;
    final departuresTodayList = _reservations
        .where((r) => r.status != 'CANCELLED' && r.checkOutDate == todayStr)
        .toList();
    final departuresToday = departuresTodayList.length;
    final checkedOutToday =
        departuresTodayList.where((r) => r.status == 'CHECKED_OUT').length;
    final pendingDeparturesToday = departuresTodayList
        .where((r) => r.status == 'CHECKED_IN' || r.status == 'IN_HOUSE')
        .length;
    final totalRevenue = _reservations
        .where((r) => r.status != 'CANCELLED')
        .fold<double>(0.0, (sum, r) => sum + r.grandTotal);

    final filled = activeInHouseRooms > 0 ? activeInHouseRooms : inHouseGuests;
    final occupancyPct = totalRooms > 0 ? ((filled / totalRooms) * 100).round().clamp(0, 100) : 0;

    final currencyFormat = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);
    final todayFormatted = DateFormat('EEEE, MMMM d, y').format(DateTime.now());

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
                  // Top Command & Greeting Bar (Matched with Stitch Dashboard)
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    runSpacing: 10,
                    spacing: 12,
                    children: [
                      SizedBox(
                        width: isMobile ? constraints.maxWidth : 620,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Welcome, ${_auth.currentUser.name}',
                              style: TextStyle(
                                fontSize: isMobile ? 20 : 26,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.textPrimary,
                                letterSpacing: -0.5,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 8,
                              children: [
                                Text('Today is $todayFormatted', style: TextStyle(fontSize: isMobile ? 11.5 : 13, color: AppTheme.textSecondary)),
                                Container(width: 4, height: 4, decoration: const BoxDecoration(color: AppTheme.outlineVariant, shape: BoxShape.circle)),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                                  decoration: BoxDecoration(
                                    color: AppTheme.secondaryContainer.withValues(alpha: 0.6),
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      CircleAvatar(radius: 3.5, backgroundColor: AppTheme.primaryContainer),
                                      SizedBox(width: 5),
                                      Text('All systems operational', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: AppTheme.onSecondaryContainer)),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          if (_auth.canViewRevenue)
                            OutlinedButton.icon(
                              onPressed: _showDownloadReportsModal,
                              icon: const Icon(Icons.description_outlined, size: 16, color: AppTheme.primary),
                              label: Text(
                                isMobile ? 'Reports' : 'Download Detailed Report',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppTheme.primary),
                              ),
                              style: OutlinedButton.styleFrom(
                                backgroundColor: Colors.white,
                                side: const BorderSide(color: AppTheme.borderStrong),
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                              ),
                            ),
                          ElevatedButton.icon(
                            onPressed: () {
                              showDialog(
                                context: context,
                                builder: (_) => NewReservationDialog(onBookingCreated: _loadData),
                              );
                            },
                            icon: const Icon(Icons.add, size: 16, color: Colors.white),
                            label: Text(
                              isMobile ? 'Book' : 'New Reservation',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.white),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppTheme.primaryContainer,
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),

                  // 4 Stitch KPI Cards (2x2 Grid on Mobile, 4 in a row on Desktop)
                  Builder(
                    builder: (context) {
                      final isWide = constraints.maxWidth > 860;

                      final card1 = _stitchKpiCard(
                        label: 'Occupancy Rate',
                        value: '$occupancyPct%',
                        subtitle: '$filled of $totalRooms rooms filled',
                        icon: Icons.bed,
                        iconBg: AppTheme.primaryFixed.withValues(alpha: 0.6),
                        iconColor: AppTheme.primary,
                        isMobile: isMobile,
                        footerWidget: ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: (occupancyPct / 100).clamp(0.0, 1.0),
                            backgroundColor: AppTheme.surfaceContainer,
                            valueColor: const AlwaysStoppedAnimation<Color>(AppTheme.primaryContainer),
                            minHeight: 6,
                          ),
                        ),
                      );

                      final card2 = _stitchKpiCard(
                        label: "Today's Check-ins",
                        value: '$arrivals ${arrivals == 1 ? 'Guest' : 'Guests'}',
                        subtitle: '$checkedInToday checked in · $pendingArrivalsToday pending',
                        icon: Icons.login,
                        iconBg: AppTheme.secondaryContainer.withValues(alpha: 0.55),
                        iconColor: AppTheme.secondary,
                        isMobile: isMobile,
                        onTap: () => widget.onNavigate(2),
                        footerWidget: Row(
                          children: [
                            Expanded(child: Container(height: 6, decoration: BoxDecoration(color: AppTheme.primaryContainer, borderRadius: BorderRadius.circular(4)))),
                            const SizedBox(width: 4),
                            Expanded(child: Container(height: 6, decoration: BoxDecoration(color: AppTheme.surfaceContainer, borderRadius: BorderRadius.circular(4)))),
                            const SizedBox(width: 4),
                            Expanded(child: Container(height: 6, decoration: BoxDecoration(color: AppTheme.surfaceContainer, borderRadius: BorderRadius.circular(4)))),
                          ],
                        ),
                      );

                      final card3 = _stitchKpiCard(
                        label: "Today's Check-outs",
                        value: '$departuresToday ${departuresToday == 1 ? 'Guest' : 'Guests'}',
                        subtitle: '$checkedOutToday departed · $pendingDeparturesToday due out ($inHouseGuests in-house)',
                        icon: Icons.logout,
                        iconBg: AppTheme.surfaceContainer,
                        iconColor: AppTheme.textSecondary,
                        isMobile: isMobile,
                        onTap: () => widget.onNavigate(2),
                        footerWidget: Row(
                          children: [
                            Expanded(child: Container(height: 6, decoration: BoxDecoration(color: AppTheme.secondary, borderRadius: BorderRadius.circular(4)))),
                            const SizedBox(width: 4),
                            Expanded(child: Container(height: 6, decoration: BoxDecoration(color: AppTheme.surfaceContainer, borderRadius: BorderRadius.circular(4)))),
                          ],
                        ),
                      );

                      final showRevenue = _auth.canViewRevenue;
                      final canEditTarget = _auth.currentUser.role == UserRole.managerAdmin ||
                          _auth.currentUser.role == UserRole.superAdmin;
                      final double progressPercent = _monthlyRevenueTarget > 0
                          ? ((totalRevenue / _monthlyRevenueTarget) * 100).clamp(0, 100)
                          : 0;

                      final card4 = showRevenue
                          ? _stitchKpiCard(
                        label: 'Monthly Revenue',
                        value: currencyFormat.format(totalRevenue),
                        subtitle: 'Incl. ${AppTheme.gstPercent}% GST tax',
                        icon: Icons.payments,
                        iconBg: AppTheme.secondaryFixed.withValues(alpha: 0.6),
                        iconColor: AppTheme.onSecondaryFixed,
                        isMobile: isMobile,
                        onTap: () => widget.onNavigate(5),
                        footerWidget: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 6,
                              runSpacing: 4,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.track_changes, size: 13, color: AppTheme.primary),
                                    const SizedBox(width: 4),
                                    ConstrainedBox(
                                      constraints: BoxConstraints(maxWidth: isMobile ? 130 : 220),
                                      child: Text(
                                        'Target: ₹${NumberFormat('#,##,###').format(_monthlyRevenueTarget)} (${progressPercent.toStringAsFixed(0)}%)',
                                        style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: AppTheme.textSecondary),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                                if (canEditTarget)
                                  InkWell(
                                    onTap: _showSetRevenueTargetDialog,
                                    borderRadius: BorderRadius.circular(4),
                                    child: const Padding(
                                      padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(Icons.edit, size: 11, color: AppTheme.primary),
                                          SizedBox(width: 2),
                                          Text('Set Target', style: TextStyle(fontSize: 10, color: AppTheme.primary, fontWeight: FontWeight.bold)),
                                        ],
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(3),
                              child: LinearProgressIndicator(
                                value: _monthlyRevenueTarget > 0 ? (totalRevenue / _monthlyRevenueTarget).clamp(0.0, 1.0) : 0.0,
                                minHeight: 4,
                                backgroundColor: AppTheme.surfaceContainer,
                                valueColor: const AlwaysStoppedAnimation<Color>(AppTheme.primary),
                              ),
                            ),
                          ],
                        ),
                      )
                          : null;

                      if (isWide) {
                        return IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(child: card1),
                              const SizedBox(width: 12),
                              Expanded(child: card2),
                              const SizedBox(width: 12),
                              Expanded(child: card3),
                              if (card4 != null) ...[
                                const SizedBox(width: 12),
                                Expanded(child: card4),
                              ],
                            ],
                          ),
                        );
                      }

                      // 2 Columns on Mobile / Tablet
                      return Column(
                        children: [
                          IntrinsicHeight(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(child: card1),
                                const SizedBox(width: 10),
                                Expanded(child: card2),
                              ],
                            ),
                          ),
                          const SizedBox(height: 10),
                          if (card4 != null)
                            IntrinsicHeight(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Expanded(child: card3),
                                  const SizedBox(width: 10),
                                  Expanded(child: card4),
                                ],
                              ),
                            )
                          else
                            card3,
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 20),

                  // Today's Guest Arrivals Card (Table on Desktop, Mobile Cards on Phone)
                  Container(
                    decoration: BoxDecoration(
                      color: AppTheme.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppTheme.border),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Builder(
                      builder: (context) {
                        final displayedArrivals = _getSortedAndFilteredArrivals();

                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: EdgeInsets.fromLTRB(isMobile ? 14 : 24, 16, isMobile ? 14 : 24, 12),
                              child: Column(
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
                                          const Text("Today's Guest Arrivals", style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.textPrimary)),
                                          Text(
                                            '${displayedArrivals.length} reservations matching filters (Total: ${_reservations.length})',
                                            style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                                          ),
                                        ],
                                      ),
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 8,
                                        crossAxisAlignment: WrapCrossAlignment.center,
                                        children: [
                                          SizedBox(
                                            width: isMobile ? 200 : 210,
                                            height: 34,
                                          child: TextField(
                                            controller: _arrivalsSearchCtrl,
                                            style: const TextStyle(fontSize: 12),
                                            decoration: InputDecoration(
                                              hintText: 'Search guest, room...',
                                              prefixIcon: const Icon(Icons.search, size: 15),
                                              suffixIcon: _arrivalsSearchQuery.isNotEmpty
                                                  ? IconButton(
                                                      icon: const Icon(Icons.close, size: 14),
                                                      onPressed: () {
                                                        _arrivalsSearchCtrl.clear();
                                                        setState(() => _arrivalsSearchQuery = '');
                                                      },
                                                    )
                                                  : null,
                                              contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 0),
                                              isDense: true,
                                              filled: true,
                                              fillColor: AppTheme.background,
                                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: AppTheme.border)),
                                              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: AppTheme.border)),
                                            ),
                                            onChanged: (v) => setState(() => _arrivalsSearchQuery = v),
                                            onSubmitted: (v) => setState(() => _arrivalsSearchQuery = v),
                                          ),
                                          ),
                                          if (_auth.canViewRevenue)
                                            OutlinedButton.icon(
                                              onPressed: _showDownloadReportsModal,
                                              icon: const Icon(Icons.file_download_outlined, size: 14, color: AppTheme.primary),
                                              label: Text(
                                                isMobile ? 'Export' : 'Download Arrivals Report',
                                                style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: AppTheme.primary),
                                              ),
                                              style: OutlinedButton.styleFrom(
                                                backgroundColor: Colors.white,
                                                side: const BorderSide(color: AppTheme.borderStrong),
                                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 12),
                                  // Filter Pills and Sort Dropdown
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    children: [
                                      _filterPill('All Arrivals', 'ALL'),
                                      _filterPill('Today', 'TODAY'),
                                      _filterPill('Upcoming', 'UPCOMING'),
                                      _filterPill('In-House', 'IN_HOUSE'),
                                      const SizedBox(width: 4),
                                      PopupMenuButton<String>(
                                        tooltip: 'Sort by Date or Column',
                                        onSelected: (val) {
                                          if (val == 'date_asc') {
                                            setState(() { _arrivalsSortColumn = 'checkInDate'; _arrivalsSortAscending = true; });
                                          } else if (val == 'date_desc') {
                                            setState(() { _arrivalsSortColumn = 'checkInDate'; _arrivalsSortAscending = false; });
                                          } else if (val == 'name_asc') {
                                            setState(() { _arrivalsSortColumn = 'guestName'; _arrivalsSortAscending = true; });
                                          } else if (val == 'room_asc') {
                                            setState(() { _arrivalsSortColumn = 'roomNumber'; _arrivalsSortAscending = true; });
                                          } else if (val == 'folio_desc') {
                                            setState(() { _arrivalsSortColumn = 'totalAmount'; _arrivalsSortAscending = false; });
                                          }
                                        },
                                        itemBuilder: (_) => [
                                          const PopupMenuItem(value: 'date_asc', child: Text('Sort by Check-in Date (Earliest First)')),
                                          const PopupMenuItem(value: 'date_desc', child: Text('Sort by Check-in Date (Latest First)')),
                                          const PopupMenuItem(value: 'name_asc', child: Text('Sort by Guest Name (A-Z)')),
                                          const PopupMenuItem(value: 'room_asc', child: Text('Sort by Room Number (Ascending)')),
                                          if (_auth.canViewRevenue)
                                            const PopupMenuItem(value: 'folio_desc', child: Text('Sort by Folio Amount (High to Low)')),
                                        ],
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFF1F5F9),
                                            borderRadius: BorderRadius.circular(6),
                                            border: Border.all(color: const Color(0xFFCBD5E1)),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const Icon(Icons.sort, size: 14, color: AppTheme.primary),
                                              const SizedBox(width: 6),
                                              Text(
                                                'Sort: ${_getSortLabel()}',
                                                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppTheme.textPrimary),
                                              ),
                                              const SizedBox(width: 4),
                                              const Icon(Icons.arrow_drop_down, size: 14, color: AppTheme.textSecondary),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),

                            if (isMobile)
                              // Mobile Responsive Reservation Cards
                              displayedArrivals.isEmpty
                                  ? const Padding(
                                      padding: EdgeInsets.all(24),
                                      child: Center(child: Text('No reservations found matching the filters.')),
                                    )
                                  : Column(
                                      children: displayedArrivals.map((res) => _buildMobileArrivalsCard(res, currencyFormat)).toList(),
                                    )
                            else ...[
                              // Desktop Table Header Row with Sort Toggles (Horizontally scrollable on split screen)
                              LayoutBuilder(
                                builder: (context, tableConstraints) {
                                  final tableWidth = tableConstraints.maxWidth >= 700 ? tableConstraints.maxWidth : 700.0;
                                  return SingleChildScrollView(
                                    scrollDirection: Axis.horizontal,
                                    child: SizedBox(
                                      width: tableWidth,
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Container(
                                            color: AppTheme.surfaceLow,
                                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                                child: Row(
                                  children: [
                                    Expanded(
                                      flex: 3,
                                      child: InkWell(
                                        onTap: () => _toggleArrivalsSort('guestName'),
                                        child: Row(
                                          children: [
                                            const Text('GUEST NAME', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppTheme.textSecondary, letterSpacing: 0.5)),
                                            const SizedBox(width: 4),
                                            Icon(
                                              _arrivalsSortColumn == 'guestName'
                                                  ? (_arrivalsSortAscending ? Icons.arrow_upward : Icons.arrow_downward)
                                                  : Icons.unfold_more,
                                              size: 13,
                                              color: _arrivalsSortColumn == 'guestName' ? AppTheme.primary : AppTheme.textMuted,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    Expanded(
                                      flex: 3,
                                      child: InkWell(
                                        onTap: () => _toggleArrivalsSort('roomNumber'),
                                        child: Row(
                                          children: [
                                            const Text('ROOM #', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppTheme.textSecondary, letterSpacing: 0.5)),
                                            const SizedBox(width: 4),
                                            Icon(
                                              _arrivalsSortColumn == 'roomNumber'
                                                  ? (_arrivalsSortAscending ? Icons.arrow_upward : Icons.arrow_downward)
                                              : Icons.unfold_more,
                                              size: 13,
                                              color: _arrivalsSortColumn == 'roomNumber' ? AppTheme.primary : AppTheme.textMuted,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    Expanded(
                                      flex: 3,
                                      child: InkWell(
                                        onTap: () => _toggleArrivalsSort('checkInDate'),
                                        child: Row(
                                          children: [
                                            const Text('CHECK-IN DATE & STAY', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppTheme.textSecondary, letterSpacing: 0.5)),
                                            const SizedBox(width: 4),
                                            Icon(
                                              _arrivalsSortColumn == 'checkInDate'
                                                  ? (_arrivalsSortAscending ? Icons.arrow_upward : Icons.arrow_downward)
                                                  : Icons.unfold_more,
                                              size: 13,
                                              color: _arrivalsSortColumn == 'checkInDate' ? AppTheme.primary : AppTheme.textMuted,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    Expanded(
                                      flex: 2,
                                      child: InkWell(
                                        onTap: () => _toggleArrivalsSort('totalAmount'),
                                        child: Row(
                                          children: [
                                            const Text('FOLIO & STATUS', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppTheme.textSecondary, letterSpacing: 0.5)),
                                            const SizedBox(width: 4),
                                            Icon(
                                              _arrivalsSortColumn == 'totalAmount'
                                                  ? (_arrivalsSortAscending ? Icons.arrow_upward : Icons.arrow_downward)
                                                  : Icons.unfold_more,
                                              size: 13,
                                              color: _arrivalsSortColumn == 'totalAmount' ? AppTheme.primary : AppTheme.textMuted,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    const Expanded(
                                      flex: 2,
                                      child: Text('ACTION', textAlign: TextAlign.right, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppTheme.textSecondary, letterSpacing: 0.5)),
                                    ),
                                  ],
                                ),
                              ),
                              displayedArrivals.isEmpty
                                  ? const Padding(
                                      padding: EdgeInsets.all(32),
                                      child: Center(child: Text('No reservations found matching the filters.')),
                                    )
                                  : ListView.separated(
                                      shrinkWrap: true,
                                      physics: const NeverScrollableScrollPhysics(),
                                      itemCount: displayedArrivals.length,
                                      separatorBuilder: (_, __) => const Divider(height: 1, color: Color(0x1AC3C6D7)),
                                      itemBuilder: (context, index) {
                                        final res = displayedArrivals[index];
                              final parts = res.guestName.trim().split(' ');
                              final initials = parts.length > 1
                                  ? '${parts[0][0]}${parts[1][0]}'.toUpperCase()
                                  : (res.guestName.isNotEmpty ? res.guestName[0].toUpperCase() : 'G');
                              final isPaid = res.paymentStatus == 'PAID';

                                return Material(
                                color: Colors.transparent,
                                child: InkWell(
                                  onTap: () => _openReservationDetail(res),
                                  hoverColor: const Color(0x08000000),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          flex: 3,
                                          child: Row(
                                            children: [
                                              CircleAvatar(
                                                radius: 17,
                                                backgroundColor: AppTheme.secondaryFixed,
                                                child: Text(initials, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AppTheme.onSecondaryFixed)),
                                              ),
                                              const SizedBox(width: 10),
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                  children: [
                                                    Text(res.guestName, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: AppTheme.textPrimary), overflow: TextOverflow.ellipsis),
                                                    Text('#${res.reservationNumber}${res.guestPhone != null && res.guestPhone!.isNotEmpty ? " · ${res.guestPhone}" : ""}', style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary), overflow: TextOverflow.ellipsis),
                                                  ],
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        Expanded(
                                          flex: 3,
                                          child: Row(
                                            children: [
                                              Container(
                                                width: 32,
                                                height: 32,
                                                alignment: Alignment.center,
                                                decoration: BoxDecoration(
                                                  color: AppTheme.surfaceHigh,
                                                  borderRadius: BorderRadius.circular(8),
                                                ),
                                                child: Text(res.roomNumber, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppTheme.primary)),
                                              ),
                                              const SizedBox(width: 8),
                                              Expanded(
                                                child: Text(res.roomTypeName, style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary), overflow: TextOverflow.ellipsis),
                                              ),
                                            ],
                                          ),
                                        ),
                                        Expanded(
                                          flex: 3,
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text('${res.checkInDate} → ${res.checkOutDate}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppTheme.textPrimary)),
                                              Text('${res.adults} Adults${res.children > 0 ? ", ${res.children} Child" : ""}', style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
                                            ],
                                          ),
                                        ),
                                        Expanded(
                                          flex: 2,
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(currencyFormat.format(res.grandTotal), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppTheme.textPrimary)),
                                              if (res.extraChargesTotal > 0)
                                                Text(
                                                  '+ ${currencyFormat.format(res.extraChargesTotal)} POS${res.hasUnpaidExtras ? ' Due' : ' Paid'}',
                                                  style: TextStyle(
                                                    fontSize: 9.5,
                                                    fontWeight: FontWeight.w700,
                                                    color: res.hasUnpaidExtras ? const Color(0xFFC2410C) : const Color(0xFF047857),
                                                  ),
                                                ),
                                              const SizedBox(height: 3),
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: (isPaid && !res.hasUnpaidExtras)
                                                      ? AppTheme.secondaryContainer.withValues(alpha: 0.7)
                                                      : const Color(0xFFFEF3C7),
                                                  borderRadius: BorderRadius.circular(12),
                                                ),
                                                child: Row(
                                                  mainAxisSize: MainAxisSize.min,
                                                  children: [
                                                    Icon(
                                                      (isPaid && !res.hasUnpaidExtras) ? Icons.check_circle : Icons.schedule,
                                                      size: 11,
                                                      color: (isPaid && !res.hasUnpaidExtras) ? AppTheme.primaryContainer : const Color(0xFFD97706),
                                                    ),
                                                    const SizedBox(width: 3),
                                                    Text(
                                                      (isPaid && res.hasUnpaidExtras)
                                                          ? 'POS DUE'
                                                          : res.paymentStatus,
                                                      style: TextStyle(
                                                        fontSize: 9.5,
                                                        fontWeight: FontWeight.w700,
                                                        color: (isPaid && !res.hasUnpaidExtras) ? AppTheme.primaryContainer : const Color(0xFFD97706),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        Expanded(
                                          flex: 2,
                                          child: Align(
                                            alignment: Alignment.centerRight,
                                            child: ElevatedButton(
                                              onPressed: () => _openReservationDetail(res),
                                              style: ElevatedButton.styleFrom(
                                                backgroundColor: AppTheme.primary,
                                                foregroundColor: Colors.white,
                                                elevation: 0,
                                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                              ),
                                              child: Text(res.status == 'CONFIRMED' ? 'Check In' : 'View Folio', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                        ],
                      ],
                    );
                  },
                ),
              ),
                  const SizedBox(height: 18),

                  // Bottom Quick Navigation Tiles (Compact Toolbar on Mobile)
                  Builder(
                    builder: (context) {
                      final cols = isMobile ? 3 : 3;
                      final cardW = (constraints.maxWidth - (12 * (cols - 1))) / cols;
                      return Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          _quickNavTile(cardW, Icons.calendar_month, 'Calendar', isMobile ? 'Visuals' : 'Live Room Visuals', () => widget.onNavigate(1), isCompact: isMobile),
                          _quickNavTile(cardW, Icons.how_to_reg, 'Front Desk', isMobile ? 'Check-ins' : 'Rapid Check-in & Keys', () => widget.onNavigate(2), isCompact: isMobile),
                          _quickNavTile(cardW, Icons.assessment, 'Finance', isMobile ? 'Reports' : 'Audit & Tax Ledgers', () => widget.onNavigate(5), isCompact: isMobile),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _stitchKpiCard({
    double? width,
    required String label,
    required String value,
    String? badge,
    required String subtitle,
    required IconData icon,
    required Color iconBg,
    required Color iconColor,
    required Widget footerWidget,
    VoidCallback? onTap,
    bool isMobile = false,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        width: width,
        padding: EdgeInsets.all(isMobile ? 12 : 20),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppTheme.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: isMobile ? 11 : 12,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textSecondary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Container(
                  padding: EdgeInsets.all(isMobile ? 6 : 8),
                  decoration: BoxDecoration(color: iconBg, borderRadius: BorderRadius.circular(8)),
                  child: Icon(icon, color: iconColor, size: isMobile ? 16 : 19),
                ),
              ],
            ),
            SizedBox(height: isMobile ? 8 : 14),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  value,
                  style: TextStyle(
                    fontSize: isMobile ? 18 : 26,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPrimary,
                    letterSpacing: -0.5,
                  ),
                ),
                if (badge != null) ...[
                  const SizedBox(width: 4),
                  Text(
                    badge,
                    style: TextStyle(
                      fontSize: isMobile ? 10 : 11.5,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.primaryContainer,
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 3),
            Text(
              subtitle,
              style: TextStyle(fontSize: isMobile ? 10 : 11.5, color: AppTheme.textSecondary),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            SizedBox(height: isMobile ? 8 : 12),
            footerWidget,
          ],
        ),
      ),
    );
  }

  Widget _buildMobileArrivalsCard(Reservation res, NumberFormat currencyFormat) {
    final parts = res.guestName.trim().split(' ');
    final initials = parts.length > 1
        ? '${parts[0][0]}${parts[1][0]}'.toUpperCase()
        : (res.guestName.isNotEmpty ? res.guestName[0].toUpperCase() : 'G');
    final isPaid = res.paymentStatus == 'PAID';

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _openReservationDetail(res),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: Color(0x1AC3C6D7))),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Top Row: Avatar + Name + Room Badge
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(
                    radius: 18,
                    backgroundColor: AppTheme.secondaryFixed,
                    child: Text(initials, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppTheme.onSecondaryFixed)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(res.guestName, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: AppTheme.textPrimary)),
                        const SizedBox(height: 2),
                        Text('#${res.reservationNumber} · ${res.guestPhone ?? "+91 98201 44810"}', style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary)),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppTheme.primaryFixed.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppTheme.primary.withValues(alpha: 0.2)),
                    ),
                    child: Text('Room ${res.roomNumber}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppTheme.primary)),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Middle Box: Room Category + Dates + Price & Payment Status
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: AppTheme.surfaceLow,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(res.roomTypeName, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: AppTheme.textPrimary)),
                          const SizedBox(height: 2),
                          Text('${res.checkInDate} → ${res.checkOutDate} · ${res.adults} Adults', style: const TextStyle(fontSize: 10.5, color: AppTheme.textSecondary)),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(currencyFormat.format(res.grandTotal), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppTheme.textPrimary)),
                        if (res.extraChargesTotal > 0)
                          Text(
                            '+ ${currencyFormat.format(res.extraChargesTotal)} POS${res.hasUnpaidExtras ? ' Due' : ' Paid'}',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: res.hasUnpaidExtras ? const Color(0xFFC2410C) : const Color(0xFF047857),
                            ),
                          ),
                        const SizedBox(height: 2),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: res.unpaidBalanceTotal <= 0.01
                                ? const Color(0xFFDCFCE7)
                                : (res.effectivePaidTotal > 0.01
                                    ? const Color(0xFFDBEAFE)
                                    : const Color(0xFFFEF3C7)),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            res.unpaidBalanceTotal <= 0.01
                                ? 'PAID'
                                : (res.effectivePaidTotal > 0.01
                                    ? 'PARTIAL'
                                    : (isPaid ? 'POS DUE' : 'DUE AT DESK')),
                            style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                              color: res.unpaidBalanceTotal <= 0.01
                                  ? const Color(0xFF16A34A)
                                  : (res.effectivePaidTotal > 0.01
                                      ? const Color(0xFF1D4ED8)
                                      : const Color(0xFFD97706)),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),

              // Bottom Actions: View Folio + Check In
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => _openReservationDetail(res),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        side: const BorderSide(color: AppTheme.borderStrong),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      child: const Text('View Folio', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: AppTheme.textPrimary)),
                    ),
                  ),
                  if (res.status == 'CONFIRMED') ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: () => _openReservationDetail(res),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.primaryContainer,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                        child: const Text('Check In', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _quickNavTile(double width, IconData icon, String title, String subtitle, VoidCallback onTap, {bool isCompact = false}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        width: width,
        padding: EdgeInsets.all(isCompact ? 10 : 16),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppTheme.border),
        ),
        child: Column(
          children: [
            Container(
              width: isCompact ? 32 : 38,
              height: isCompact ? 32 : 38,
              decoration: BoxDecoration(
                color: AppTheme.surfaceLow,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: AppTheme.primary, size: isCompact ? 17 : 20),
            ),
            const SizedBox(height: 6),
            Text(title, textAlign: TextAlign.center, style: TextStyle(fontSize: isCompact ? 11 : 12, fontWeight: FontWeight.w600, color: AppTheme.textPrimary)),
            if (!isCompact) ...[
              const SizedBox(height: 2),
              Text(subtitle, textAlign: TextAlign.center, style: const TextStyle(fontSize: 10, color: AppTheme.textSecondary)),
            ],
          ],
        ),
      ),
    );
  }
}
