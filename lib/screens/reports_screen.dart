import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../models/models.dart';
import '../pos/models/models.dart' as pos_models;
import '../pos/pos_app.dart';
import '../pos/screens/inventory_screen.dart';
import '../pos/screens/settlement_screen.dart';
import '../pos/state/pos_store.dart';
import '../pos/widgets/menu_manager_dialog.dart';
import '../services/api_service.dart';
import '../services/config_service.dart';
import '../services/pdf_service.dart';
import '../theme/app_theme.dart';
import '../utils/csv_exporter.dart';

enum _ReportScope {
  combined('Combined (All)', 'Rooms + Bar + Restaurant'),
  rooms('Hotel Rooms', 'Accommodation Only'),
  bar('Bar Counter', 'Bar Sales Only'),
  restaurant('Restaurant', 'Dining & Kitchen Only'),
  posCombined('Bar + Restaurant', 'All POS Outlets Combined');

  final String label;
  final String shortDesc;
  const _ReportScope(this.label, this.shortDesc);
}

enum _DateRangeFilter {
  all('All Time'),
  today('Today'),
  week('7 Days'),
  month('This Month'),
  custom('Custom Dates');

  final String label;
  const _DateRangeFilter(this.label);
}

class _AuditRow {
  final String source; // 'ROOM' | 'BAR' | 'RESTAURANT'
  final String ref;
  final String? reservationId;
  final String party;
  final String dateLabel;
  final DateTime sortDate;
  final int stayDays;
  final String methodOrChannel;
  final String checkoutPayMode;
  final String itemsDetail;
  final double netAmount;
  final double taxAmount;
  final double totalAmount;
  final String status;

  const _AuditRow({
    required this.source,
    required this.ref,
    this.reservationId,
    required this.party,
    required this.dateLabel,
    required this.sortDate,
    this.stayDays = 1,
    required this.methodOrChannel,
    required this.checkoutPayMode,
    required this.itemsDetail,
    required this.netAmount,
    required this.taxAmount,
    required this.totalAmount,
    required this.status,
  });
}

class _ReportDataset {
  final _ReportScope scope;
  final String title;
  final String subtitle;
  final String filePrefix;
  final double grossRevenue;
  final double taxAmount;
  final double netAmount;
  final List<_AuditRow> rows;
  final Map<String, double> methodBreakdown;
  final List<MapEntry<String, int>> topItems;
  final double roomsGross;
  final double roomsTax;
  final int roomsCount;
  final int roomNights;
  final int distinctRoomsCount;
  final List<GuestOccupancySummary> occupancySummaries;
  final double barGross;
  final double barTax;
  final int barCount;
  final double restaurantGross;
  final double restaurantTax;
  final int restaurantCount;

  const _ReportDataset({
    required this.scope,
    required this.title,
    required this.subtitle,
    required this.filePrefix,
    required this.grossRevenue,
    required this.taxAmount,
    required this.netAmount,
    required this.rows,
    required this.methodBreakdown,
    required this.topItems,
    required this.roomsGross,
    required this.roomsTax,
    required this.roomsCount,
    required this.roomNights,
    required this.distinctRoomsCount,
    required this.occupancySummaries,
    required this.barGross,
    required this.barTax,
    required this.barCount,
    required this.restaurantGross,
    required this.restaurantTax,
    required this.restaurantCount,
  });
}

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  final ApiService _api = ApiService();
  final ConfigService _config = ConfigService();
  List<Reservation> _reservations = [];
  bool _loading = true;
  String _searchQuery = '';
  String _payModeFilter = 'All';
  _ReportScope _scope = _ReportScope.combined;
  _DateRangeFilter _range = _DateRangeFilter.all;
  DateTimeRange? _customRange;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    if (mounted) setState(() => _loading = true);
    await _config.refresh();
    final res = await _api.getReservations();
    if (mounted) {
      await context.read<POSStore>().refreshBillHistory();
    }
    if (!mounted) return;
    setState(() {
      _reservations = res;
      _loading = false;
    });
  }

  bool _matchesRange(DateTime dt) {
    final now = DateTime.now();
    switch (_range) {
      case _DateRangeFilter.all:
        return true;
      case _DateRangeFilter.today:
        return dt.year == now.year && dt.month == now.month && dt.day == now.day;
      case _DateRangeFilter.week:
        final cutoff = DateTime(now.year, now.month, now.day).subtract(const Duration(days: 6));
        return !dt.isBefore(cutoff);
      case _DateRangeFilter.month:
        return dt.year == now.year && dt.month == now.month;
      case _DateRangeFilter.custom:
        if (_customRange == null) return true;
        final s = DateTime(_customRange!.start.year, _customRange!.start.month, _customRange!.start.day);
        final e = DateTime(_customRange!.end.year, _customRange!.end.month, _customRange!.end.day, 23, 59, 59);
        return !dt.isBefore(s) && !dt.isAfter(e);
    }
  }

  bool _reservationMatchesRange(Reservation r) {
    if (_range == _DateRangeFilter.all) return true;
    final inDt = DateTime.tryParse(r.checkInDate);
    final outDt = DateTime.tryParse(r.checkOutDate);
    if (inDt != null && _matchesRange(inDt)) return true;
    if (outDt != null && _matchesRange(outDt)) return true;
    return false;
  }

  _ReportDataset _buildDataset(_ReportScope scope, POSStore posStore) {
    final settledRooms = _reservations
        .where((r) =>
            r.status != 'CANCELLED' &&
            r.paymentStatus.toUpperCase() == 'PAID' &&
            _reservationMatchesRange(r))
        .toList();

    final settledRoomChargeOrderIds = <String>{};
    for (final r in settledRooms) {
      final isCheckedOut = r.status.trim().toUpperCase() == 'CHECKED_OUT';
      for (final c in r.extraCharges) {
        final isItemSettled = c['settled'] == true;
        if (!isCheckedOut && !isItemSettled) continue;
        final oid = c['orderId']?.toString().trim() ?? '';
        if (oid.isNotEmpty) settledRoomChargeOrderIds.add(oid);
      }
    }

    final settledOrders = posStore.orders
        .where((o) {
          if (!o.isPaid || !_matchesRange(o.createdAt)) return false;
          if ((o.total - o.refundedAmount) <= 0.01) return false;
          if (o.paymentMethod == 'Room Charge' &&
              !settledRoomChargeOrderIds.contains(o.id)) {
            return false;
          }
          return true;
        })
        .toList();

    double roomsGross = 0;
    double roomsTax = 0;
    int roomNights = 0;
    final List<_AuditRow> roomRows = [];

    for (final r in settledRooms) {
      final base = _config.extractNetPortion(r.totalAmount);
      final gst = _config.extractTaxPortion(r.totalAmount);
      final inDt = DateTime.tryParse(r.checkInDate);
      final outDt = DateTime.tryParse(r.checkOutDate);
      final nights = r.stayDays;
      roomNights += nights;
      roomsGross += r.totalAmount;
      roomsTax += gst;
      final payMode = r.effectiveCheckoutPaymentMethod;

      roomRows.add(_AuditRow(
        source: 'ROOM',
        ref: '#${r.reservationNumber}',
        reservationId: r.id,
        party: '${r.effectiveInvoiceGuestName} (Rm ${r.roomNumber})',
        dateLabel: '${r.checkInDate} -> ${r.checkOutDate}',
        sortDate: outDt ?? inDt ?? DateTime.now(),
        stayDays: nights,
        methodOrChannel: r.channelName,
        checkoutPayMode: payMode,
        itemsDetail: '${r.roomTypeName} • $nights day(s)',
        netAmount: base,
        taxAmount: gst,
        totalAmount: r.totalAmount,
        status: r.status,
      ));
    }

    final occupancySummaries = Reservation.summarizeOccupancy(settledRooms);
    final distinctRoomsCount = settledRooms
        .map((r) => r.roomNumber.trim())
        .where((rm) => rm.isNotEmpty)
        .toSet()
        .length;

    double barGross = 0;
    double barTax = 0;
    int barBills = 0;
    double restGross = 0;
    double restTax = 0;
    int restBills = 0;
    final List<_AuditRow> barRows = [];
    final List<_AuditRow> restRows = [];
    final List<_AuditRow> posCombinedRows = [];
    final Map<String, int> barTop = {};
    final Map<String, int> restTop = {};
    final Map<String, int> allPosTop = {};

    for (final pos_models.BillOrder o in settledOrders) {
      final split = posStore.computeSectionBreakdown(o);
      final dateStr = DateFormat('dd MMM yyyy, hh:mm a').format(o.createdAt);

      final barNames = <String>[];
      final restNames = <String>[];
      for (final item in o.items) {
        final name = (item['name'] ?? 'Item').toString();
        final qty = (item['quantity'] as num?)?.toInt() ?? 1;
        allPosTop[name] = (allPosTop[name] ?? 0) + qty;
        if (posStore.isBarOrderItem(item, o.section)) {
          barNames.add('${qty}x $name');
          barTop[name] = (barTop[name] ?? 0) + qty;
        } else {
          restNames.add('${qty}x $name');
          restTop[name] = (restTop[name] ?? 0) + qty;
        }
      }

      if (split.barTotal > 0) {
        barBills++;
        barGross += split.barTotal;
        barTax += split.barTax;
        barRows.add(_AuditRow(
          source: 'BAR',
          ref: o.id,
          party: o.guestName.isNotEmpty
              ? '${o.tableNumber} • ${o.guestName}'
              : (o.roomNumber.isNotEmpty ? '${o.tableNumber} (${o.roomNumber})' : o.tableNumber),
          dateLabel: dateStr,
          sortDate: o.createdAt,
          methodOrChannel: o.paymentMethod,
          checkoutPayMode: o.paymentMethod,
          itemsDetail: barNames.isNotEmpty ? barNames.join(', ') : '${o.items.length} bar item(s)',
          netAmount: (split.barTotal - split.barTax).clamp(0.0, split.barTotal),
          taxAmount: split.barTax,
          totalAmount: split.barTotal,
          status: o.status.toUpperCase(),
        ));
      }

      if (split.kitchenTotal > 0) {
        restBills++;
        restGross += split.kitchenTotal;
        restTax += split.kitchenTax;
        restRows.add(_AuditRow(
          source: 'RESTAURANT',
          ref: o.id,
          party: o.guestName.isNotEmpty
              ? '${o.tableNumber} • ${o.guestName}'
              : (o.roomNumber.isNotEmpty ? '${o.tableNumber} (${o.roomNumber})' : o.tableNumber),
          dateLabel: dateStr,
          sortDate: o.createdAt,
          methodOrChannel: o.paymentMethod,
          checkoutPayMode: o.paymentMethod,
          itemsDetail: restNames.isNotEmpty ? restNames.join(', ') : '${o.items.length} food item(s)',
          netAmount: (split.kitchenTotal - split.kitchenTax).clamp(0.0, split.kitchenTotal),
          taxAmount: split.kitchenTax,
          totalAmount: split.kitchenTotal,
          status: o.status.toUpperCase(),
        ));
      }

      final netOrderTotal = (o.total - o.refundedAmount).clamp(0.0, o.total);
      final netRatio = o.total > 0 ? (netOrderTotal / o.total) : 1.0;
      final posTax = (o.cgst + o.sgst + o.liquorTax) * netRatio;
      final bool hasBarSide = barNames.isNotEmpty || split.barTotal > 0 || (o.section == 'bar' && restNames.isEmpty);
      final bool hasRestSide = restNames.isNotEmpty || split.kitchenTotal > 0;
      final srcLabel = (hasBarSide && hasRestSide)
          ? 'BAR+REST'
          : (hasBarSide ? 'BAR' : 'RESTAURANT');
      posCombinedRows.add(_AuditRow(
        source: srcLabel,
        ref: o.id,
        party: o.guestName.isNotEmpty
            ? '${o.tableNumber} • ${o.guestName}'
            : (o.roomNumber.isNotEmpty ? '${o.tableNumber} (${o.roomNumber})' : o.tableNumber),
        dateLabel: dateStr,
        sortDate: o.createdAt,
        methodOrChannel: o.paymentMethod,
        checkoutPayMode: o.paymentMethod,
        itemsDetail: [...barNames, ...restNames].join(', '),
        netAmount: (netOrderTotal - posTax).clamp(0.0, netOrderTotal),
        taxAmount: posTax,
        totalAmount: netOrderTotal,
        status: o.refundedAmount > 0.001
            ? (o.refundedAmount >= o.total - 0.01 ? 'REFUNDED' : 'PARTIAL REFUND')
            : o.status.toUpperCase(),
      ));
    }

    late final List<_AuditRow> selectedRows;
    late final double gross;
    late final double tax;
    late final String title;
    late final String filePrefix;
    late final List<MapEntry<String, int>> topItems;

    switch (scope) {
      case _ReportScope.combined:
        selectedRows = [...roomRows, ...posCombinedRows]
          ..sort((a, b) => b.sortDate.compareTo(a.sortDate));
        gross = roomsGross + barGross + restGross;
        tax = roomsTax + barTax + restTax;
        title = 'Combined Financial Audit (Rooms + Bar + Restaurant)';
        filePrefix = 'Varkala_Park_Combined_Report';
        topItems = allPosTop.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
        break;
      case _ReportScope.rooms:
        selectedRows = roomRows..sort((a, b) => b.sortDate.compareTo(a.sortDate));
        gross = roomsGross;
        tax = roomsTax;
        title = 'Hotel Rooms Financial & GST Audit';
        filePrefix = 'Varkala_Park_Rooms_Only_Report';
        topItems = const [];
        break;
      case _ReportScope.bar:
        selectedRows = barRows..sort((a, b) => b.sortDate.compareTo(a.sortDate));
        gross = barGross;
        tax = barTax;
        title = 'Bar Counter Sales & Tax Report';
        filePrefix = 'Varkala_Park_Bar_Only_Report';
        topItems = barTop.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
        break;
      case _ReportScope.restaurant:
        selectedRows = restRows..sort((a, b) => b.sortDate.compareTo(a.sortDate));
        gross = restGross;
        tax = restTax;
        title = 'Restaurant Dining Sales & GST Report';
        filePrefix = 'Varkala_Park_Restaurant_Only_Report';
        topItems = restTop.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
        break;
      case _ReportScope.posCombined:
        selectedRows = posCombinedRows..sort((a, b) => b.sortDate.compareTo(a.sortDate));
        gross = barGross + restGross;
        tax = barTax + restTax;
        title = 'Bar & Restaurant (POS Combined) Sales Report';
        filePrefix = 'Varkala_Park_Bar_Restaurant_POS_Report';
        topItems = allPosTop.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
        break;
    }

    final Map<String, double> methodMap = {};
    for (final row in selectedRows) {
      methodMap[row.checkoutPayMode] =
          (methodMap[row.checkoutPayMode] ?? 0.0) + row.totalAmount;
    }

    return _ReportDataset(
      scope: scope,
      title: title,
      subtitle: 'Period: ${_range.label}',
      filePrefix: filePrefix,
      grossRevenue: gross,
      taxAmount: tax,
      netAmount: (gross - tax).clamp(0.0, gross),
      rows: selectedRows,
      methodBreakdown: methodMap,
      topItems: topItems.take(8).toList(),
      roomsGross: roomsGross,
      roomsTax: roomsTax,
      roomsCount: settledRooms.length,
      roomNights: roomNights,
      distinctRoomsCount: distinctRoomsCount,
      occupancySummaries: (scope == _ReportScope.rooms || scope == _ReportScope.combined)
          ? occupancySummaries
          : const [],
      barGross: barGross,
      barTax: barTax,
      barCount: barBills,
      restaurantGross: restGross,
      restaurantTax: restTax,
      restaurantCount: restBills,
    );
  }

  List<_AuditRow> _filterRows(List<_AuditRow> rows) {
    return rows.where((r) {
      if (_payModeFilter != 'All' &&
          r.checkoutPayMode.toLowerCase() != _payModeFilter.toLowerCase()) {
        return false;
      }
      if (_searchQuery.trim().isEmpty) return true;
      final q = _searchQuery.toLowerCase().trim();
      return r.source.toLowerCase().contains(q) ||
          r.ref.toLowerCase().contains(q) ||
          r.party.toLowerCase().contains(q) ||
          r.methodOrChannel.toLowerCase().contains(q) ||
          r.checkoutPayMode.toLowerCase().contains(q) ||
          r.itemsDetail.toLowerCase().contains(q);
    }).toList();
  }

  Future<void> _updateRoomCheckoutPayMode(String reservationId, String newMethod) async {
    setState(() {
      final idx = _reservations.indexWhere((r) => r.id == reservationId);
      if (idx != -1) {
        _reservations[idx] = _reservations[idx].copyWith(
          checkoutPaymentMethod: newMethod,
        );
      }
    });
    final ok = await _api.updateReservationCheckoutPaymentMethod(reservationId, newMethod);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Updated room checkout payment mode to $newMethod'
              : 'Saved locally (offline sync queued) for $newMethod',
        ),
        backgroundColor: ok ? const Color(0xFF166534) : const Color(0xFFB45309),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _exportDatasetPdf(_ReportScope targetScope, POSStore posStore) async {
    final ds = _buildDataset(targetScope, posStore);
    final rows = _filterRows(ds.rows);

    if (targetScope == _ReportScope.rooms && _range == _DateRangeFilter.all) {
      final settledRooms = _reservations
          .where((r) => r.status != 'CANCELLED' && r.paymentStatus.toUpperCase() == 'PAID')
          .toList();
      await PdfService.generateAndPrintFinancialReport(
        property: _config.property,
        reservations: settledRooms,
        totalRevenue: ds.grossRevenue,
        gstTax: ds.taxAmount,
        baseAccommodation: ds.netAmount,
        context: context,
      );
      return;
    }

    final List<Map<String, dynamic>> sectionSummaries = [];
    if (targetScope == _ReportScope.combined) {
      final totalG = ds.grossRevenue > 0 ? ds.grossRevenue : 1.0;
      sectionSummaries.addAll([
        {
          'department': 'Hotel Rooms (Accommodation)',
          'count': '${ds.roomsCount} Folios',
          'net': 'Rs. ${(ds.roomsGross - ds.roomsTax).toStringAsFixed(0)}',
          'tax': 'Rs. ${ds.roomsTax.toStringAsFixed(0)}',
          'gross': 'Rs. ${ds.roomsGross.toStringAsFixed(0)}',
          'share': '${((ds.roomsGross / totalG) * 100).toStringAsFixed(1)}%',
        },
        {
          'department': 'Bar Counter',
          'count': '${ds.barCount} Bills',
          'net': 'Rs. ${(ds.barGross - ds.barTax).toStringAsFixed(0)}',
          'tax': 'Rs. ${ds.barTax.toStringAsFixed(0)}',
          'gross': 'Rs. ${ds.barGross.toStringAsFixed(0)}',
          'share': '${((ds.barGross / totalG) * 100).toStringAsFixed(1)}%',
        },
        {
          'department': 'Restaurant Dining',
          'count': '${ds.restaurantCount} Bills',
          'net': 'Rs. ${(ds.restaurantGross - ds.restaurantTax).toStringAsFixed(0)}',
          'tax': 'Rs. ${ds.restaurantTax.toStringAsFixed(0)}',
          'gross': 'Rs. ${ds.restaurantGross.toStringAsFixed(0)}',
          'share': '${((ds.restaurantGross / totalG) * 100).toStringAsFixed(1)}%',
        },
      ]);
    } else if (targetScope == _ReportScope.posCombined) {
      final posG = ds.grossRevenue > 0 ? ds.grossRevenue : 1.0;
      sectionSummaries.addAll([
        {
          'department': 'Bar Counter',
          'count': '${ds.barCount} Bills',
          'net': 'Rs. ${(ds.barGross - ds.barTax).toStringAsFixed(0)}',
          'tax': 'Rs. ${ds.barTax.toStringAsFixed(0)}',
          'gross': 'Rs. ${ds.barGross.toStringAsFixed(0)}',
          'share': '${((ds.barGross / posG) * 100).toStringAsFixed(1)}%',
        },
        {
          'department': 'Restaurant Dining',
          'count': '${ds.restaurantCount} Bills',
          'net': 'Rs. ${(ds.restaurantGross - ds.restaurantTax).toStringAsFixed(0)}',
          'tax': 'Rs. ${ds.restaurantTax.toStringAsFixed(0)}',
          'gross': 'Rs. ${ds.restaurantGross.toStringAsFixed(0)}',
          'share': '${((ds.restaurantGross / posG) * 100).toStringAsFixed(1)}%',
        },
      ]);
    }

    final dateStr = DateFormat('yyyy-MM-dd').format(DateTime.now());
    await PdfService.generateAndPrintSectionOrCombinedReport(
      property: _config.property,
      reportTitle: ds.title,
      subtitle: ds.subtitle,
      fileName: '${ds.filePrefix}_$dateStr.pdf',
      summaryBoxes: [
        {'label': 'Gross Revenue', 'value': 'Rs. ${ds.grossRevenue.toStringAsFixed(0)}'},
        {'label': 'Tax / GST', 'value': 'Rs. ${ds.taxAmount.toStringAsFixed(0)}'},
        {'label': 'Net Earnings', 'value': 'Rs. ${ds.netAmount.toStringAsFixed(0)}'},
        {'label': 'Entries', 'value': '${rows.length}'},
      ],
      sectionSummaries: sectionSummaries,
      ledgerRows: rows
          .map((r) => {
                'source': r.source,
                'ref': r.ref,
                'party': r.party,
                'date': r.dateLabel,
                'days': r.source == 'ROOM' ? '${r.stayDays}' : '-',
                'channel': r.methodOrChannel,
                'payMode': r.checkoutPayMode,
                'net': r.netAmount.toStringAsFixed(2),
                'tax': r.taxAmount.toStringAsFixed(2),
                'total': r.totalAmount.toStringAsFixed(2),
              })
          .toList(),
      occupancySummaries: ds.occupancySummaries,
      distinctRoomsCount: ds.distinctRoomsCount,
      totalRoomDays: ds.roomNights,
      context: context,
    );
  }

  void _exportDatasetCsv(_ReportScope targetScope, POSStore posStore) {
    final ds = _buildDataset(targetScope, posStore);
    final rows = _filterRows(ds.rows);
    final buffer = StringBuffer();

    buffer.writeln('${ds.title} (${ds.subtitle})');
    buffer.writeln('Source,Ref #,Guest / Table,Date,Days,Channel,Checkout Payment Mode,Items / Details,Net (INR),Tax / GST (INR),Total (INR),Status');

    String esc(String s) => '"${s.replaceAll('"', '""')}"';

    for (final r in rows) {
      buffer.writeln(
        '${esc(r.source)},${esc(r.ref)},${esc(r.party)},${esc(r.dateLabel)},${r.source == 'ROOM' ? r.stayDays : '-'},${esc(r.methodOrChannel)},${esc(r.checkoutPayMode)},${esc(r.itemsDetail)},"${r.netAmount.toStringAsFixed(2)}","${r.taxAmount.toStringAsFixed(2)}","${r.totalAmount.toStringAsFixed(2)}",${esc(r.status)}',
      );
    }

    if (ds.occupancySummaries.isNotEmpty) {
      buffer.writeln('');
      buffer.writeln('ROOM OCCUPANCY SUMMARY');
      buffer.writeln('Guest / Group,Rooms Occupied Count,Room Numbers,Stay Dates,Days / Stay,Total Room-Days,Checkout Payment Mode,Total Billing (INR)');
      for (final o in ds.occupancySummaries) {
        buffer.writeln(
          '${esc(o.guestName)},"${o.roomsOccupiedCount}",${esc(o.roomNumbers.join(', '))},${esc(o.dateRangeLabel)},"${o.daysPerStay}","${o.totalRoomDays}",${esc(o.checkoutPaymentMode)},"${o.totalBilling.toStringAsFixed(2)}"',
        );
      }
      buffer.writeln('"Distinct Rooms Occupied","${ds.distinctRoomsCount}"');
      buffer.writeln('"Total Occupied Room-Days","${ds.roomNights}"');
    }

    buffer.writeln('');
    buffer.writeln('SUMMARY');
    buffer.writeln('Metric,Amount (INR)');
    buffer.writeln('"Total Gross Revenue","${ds.grossRevenue.toStringAsFixed(2)}"');
    buffer.writeln('"Total Tax / GST","${ds.taxAmount.toStringAsFixed(2)}"');
    buffer.writeln('"Net Revenue","${ds.netAmount.toStringAsFixed(2)}"');
    buffer.writeln('"Record Count","${rows.length}"');

    if (targetScope == _ReportScope.combined || targetScope == _ReportScope.posCombined) {
      buffer.writeln('');
      buffer.writeln('DEPARTMENT BREAKDOWN');
      buffer.writeln('Department,Count,Net (INR),Tax / GST (INR),Gross Total (INR)');
      if (targetScope == _ReportScope.combined) {
        buffer.writeln('"Hotel Rooms","${ds.roomsCount}","${(ds.roomsGross - ds.roomsTax).toStringAsFixed(2)}","${ds.roomsTax.toStringAsFixed(2)}","${ds.roomsGross.toStringAsFixed(2)}"');
      }
      buffer.writeln('"Bar Counter","${ds.barCount}","${(ds.barGross - ds.barTax).toStringAsFixed(2)}","${ds.barTax.toStringAsFixed(2)}","${ds.barGross.toStringAsFixed(2)}"');
      buffer.writeln('"Restaurant Dining","${ds.restaurantCount}","${(ds.restaurantGross - ds.restaurantTax).toStringAsFixed(2)}","${ds.restaurantTax.toStringAsFixed(2)}","${ds.restaurantGross.toStringAsFixed(2)}"');
    }

    final dateStr = DateFormat('yyyy-MM-dd').format(DateTime.now());
    final fileName = '${ds.filePrefix}_$dateStr.csv';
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

  void _handleMenuExport(String choice, POSStore posStore) {
    final parts = choice.split(':');
    if (parts.length != 2) return;
    final scope = _ReportScope.values
        .where((s) => s.name == parts[0])
        .firstOrNull;
    if (scope == null) return;
    if (parts[1] == 'pdf') {
      _exportDatasetPdf(scope, posStore);
    } else {
      _exportDatasetCsv(scope, posStore);
    }
  }

  @override
  Widget build(BuildContext context) {
    final posStore = context.watch<POSStore>();

    if (_loading) {
      return const Center(child: CircularProgressIndicator(color: AppTheme.primaryContainer));
    }

    final ds = _buildDataset(_scope, posStore);
    final filtered = _filterRows(ds.rows);
    final currency = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);
    final gstPct = _config.gstPercent;
    final gstStr = gstPct.toStringAsFixed(gstPct % 1 == 0 ? 0 : 1);
    final numberedRooms = _config.rooms
        .where((r) =>
            r.roomNumber.trim().isNotEmpty &&
            RegExp(r'^\d+$').hasMatch(r.roomNumber.trim()))
        .length;
    final roomCount = numberedRooms > 0
        ? numberedRooms
        : (_config.rooms.isNotEmpty ? _config.rooms.length : 15);
    final int periodDays = _range == _DateRangeFilter.today
        ? 1
        : (_range == _DateRangeFilter.week
            ? 7
            : (_range == _DateRangeFilter.custom && _customRange != null
                ? (_customRange!.end.difference(_customRange!.start).inDays + 1)
                    .clamp(1, 365)
                : 30));
    final adr = ds.roomNights > 0 ? (ds.roomsGross / ds.roomNights).round() : 0;
    final revPar = (ds.roomsGross / (roomCount * periodDays)).round();

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1280),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header + Exports
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 16,
                runSpacing: 12,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 10,
                        runSpacing: 6,
                        children: [
                          const Text(
                            'Reports & Financial Summary',
                            style: TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.textPrimary,
                              letterSpacing: -0.5,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: AppTheme.secondaryContainer,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.verified, size: 14, color: AppTheme.primary),
                                const SizedBox(width: 5),
                                Text(
                                  '${_scope.label} • ${_range.label}',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: AppTheme.onSecondaryContainer,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'View Combined (Rooms + Bar + Restaurant) or Separated reports & download any PDF/CSV.',
                        style: const TextStyle(fontSize: 12.5, color: AppTheme.textSecondary),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      IconButton(
                        onPressed: _loadData,
                        tooltip: 'Refresh Live Revenue & POS Orders',
                        icon: const Icon(Icons.refresh, size: 19),
                      ),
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
                                      title: const Text(
                                        'Menu, Pricing, COGS & Combo Builder',
                                        style: TextStyle(fontWeight: FontWeight.w800),
                                      ),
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
                        icon: const Icon(Icons.menu_book_outlined, size: 16),
                        label: const Text(
                          'Menu & Combos',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFC62828),
                          backgroundColor: const Color(0xFFFEE2E2),
                          side: const BorderSide(color: Color(0xFFC62828)),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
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
                                      title: const Text(
                                        'Bar & Kitchen Stock, Wastage & POs',
                                        style: TextStyle(
                                            fontWeight: FontWeight.w800),
                                      ),
                                      actions: [
                                        IconButton(
                                          icon: const Icon(Icons.close),
                                          onPressed: () =>
                                              Navigator.pop(context),
                                        ),
                                      ],
                                    ),
                                    body: const InventoryScreen(),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                        icon: const Icon(Icons.inventory_2_outlined, size: 16),
                        label: const Text(
                          'Bar/Kitchen Stock',
                          style: TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFB45309),
                          backgroundColor: const Color(0xFFFEF3C7),
                          side: const BorderSide(color: Color(0xFFB45309)),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => SettlementScreen.showShiftDrawerDialog(
                          context,
                          initialSectionFilter: _scope == _ReportScope.bar
                              ? 'bar'
                              : (_scope == _ReportScope.restaurant
                                  ? 'restaurant'
                                  : 'all'),
                        ),
                        icon: const Icon(Icons.point_of_sale, size: 16),
                        label: const Text(
                          'Shift Drawer / Z-Report',
                          style: TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF15803D),
                          backgroundColor: const Color(0xFFDCFCE7),
                          side: const BorderSide(color: Color(0xFF15803D)),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => _exportDatasetPdf(_scope, posStore),
                        icon: const Icon(Icons.picture_as_pdf, size: 16),
                        label: Text(
                          'Export ${_scope.label} PDF',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppTheme.textPrimary,
                          backgroundColor: AppTheme.surface,
                          side: const BorderSide(color: AppTheme.border),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                      ElevatedButton.icon(
                        onPressed: () => _exportDatasetCsv(_scope, posStore),
                        icon: const Icon(Icons.file_download, size: 16),
                        label: Text(
                          'Export ${_scope.label} CSV',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.primaryContainer,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                      PopupMenuButton<String>(
                        tooltip: 'Download Combined or Individual Section Reports',
                        onSelected: (choice) => _handleMenuExport(choice, posStore),
                        itemBuilder: (_) => [
                          const PopupMenuItem(
                            enabled: false,
                            child: Text('COMBINED REPORTS', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800)),
                          ),
                          const PopupMenuItem(value: 'combined:pdf', child: Text('Download Combined (All) — PDF')),
                          const PopupMenuItem(value: 'combined:csv', child: Text('Download Combined (All) — CSV')),
                          const PopupMenuItem(value: 'posCombined:pdf', child: Text('Download Bar + Restaurant — PDF')),
                          const PopupMenuItem(value: 'posCombined:csv', child: Text('Download Bar + Restaurant — CSV')),
                          const PopupMenuDivider(),
                          const PopupMenuItem(
                            enabled: false,
                            child: Text('SEPARATED DEPARTMENT REPORTS', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800)),
                          ),
                          const PopupMenuItem(value: 'rooms:pdf', child: Text('Hotel Rooms Only — PDF')),
                          const PopupMenuItem(value: 'rooms:csv', child: Text('Hotel Rooms Only — CSV')),
                          const PopupMenuItem(value: 'bar:pdf', child: Text('Bar Counter Only — PDF')),
                          const PopupMenuItem(value: 'bar:csv', child: Text('Bar Counter Only — CSV')),
                          const PopupMenuItem(value: 'restaurant:pdf', child: Text('Restaurant Only — PDF')),
                          const PopupMenuItem(value: 'restaurant:csv', child: Text('Restaurant Only — CSV')),
                        ],
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: AppTheme.border),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.download_for_offline_outlined, size: 16, color: AppTheme.textPrimary),
                              SizedBox(width: 6),
                              Text('All / Separate Downloads', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppTheme.textPrimary)),
                              SizedBox(width: 4),
                              Icon(Icons.arrow_drop_down, size: 18, color: AppTheme.textPrimary),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Report View Switcher + Period Filter
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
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
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: _ReportScope.values.map((s) {
                        final selected = _scope == s;
                        return ChoiceChip(
                          selected: selected,
                          selectedColor: AppTheme.primaryContainer,
                          backgroundColor: const Color(0xFFF8FAFC),
                          side: BorderSide(
                            color: selected ? AppTheme.primaryContainer : AppTheme.border,
                          ),
                          label: Text(
                            s.label,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: selected ? Colors.white : AppTheme.textPrimary,
                            ),
                          ),
                          onSelected: (_) => setState(() => _scope = s),
                        );
                      }).toList(),
                    ),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: _DateRangeFilter.values.map((r) {
                        final selected = _range == r;
                        final label = r == _DateRangeFilter.custom && _customRange != null
                            ? '${DateFormat('dd MMM').format(_customRange!.start)}-${DateFormat('dd MMM').format(_customRange!.end)}'
                            : r.label;
                        return ChoiceChip(
                          selected: selected,
                          selectedColor: AppTheme.secondaryContainer,
                          backgroundColor: Colors.white,
                          side: BorderSide(
                            color: selected ? AppTheme.primary : AppTheme.border,
                          ),
                          label: Text(
                            label,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: selected ? AppTheme.primary : AppTheme.textSecondary,
                            ),
                          ),
                          onSelected: (_) async {
                            if (r == _DateRangeFilter.custom) {
                              final now = DateTime.now();
                              final picked = await showDateRangePicker(
                                context: context,
                                firstDate: DateTime(2024),
                                lastDate: now.add(const Duration(days: 1)),
                                initialDateRange: _customRange ??
                                    DateTimeRange(
                                      start: now.subtract(const Duration(days: 7)),
                                      end: now,
                                    ),
                              );
                              if (picked != null && mounted) {
                                setState(() {
                                  _customRange = picked;
                                  _range = _DateRangeFilter.custom;
                                });
                              }
                            } else {
                              setState(() => _range = r);
                            }
                          },
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // 4 KPI Cards for Active View
              LayoutBuilder(
                builder: (context, constraints) {
                  final cols = constraints.maxWidth > 860 ? 4 : 2;
                  final cardW = (constraints.maxWidth - (16 * (cols - 1))) / cols;
                  return Wrap(
                    spacing: 16,
                    runSpacing: 16,
                    children: [
                      _stitchFinanceCard(
                        cardW,
                        label: '${_scope.label} Revenue',
                        value: currency.format(ds.grossRevenue),
                        sub: _scope.shortDesc,
                        icon: Icons.account_balance_wallet,
                        footerLeft: _scope == _ReportScope.rooms ? 'Average Daily Rate' : 'Average Entry',
                        footerRight: _scope == _ReportScope.rooms
                            ? '${currency.format(adr)} / night'
                            : currency.format(ds.rows.isNotEmpty ? (ds.grossRevenue / ds.rows.length).round() : 0),
                      ),
                      _stitchFinanceCard(
                        cardW,
                        label: 'Tax & GST Collected',
                        value: currency.format(ds.taxAmount),
                        sub: _scope == _ReportScope.rooms
                            ? '$gstStr% Hospitality GST'
                            : (_scope == _ReportScope.bar
                                ? (ds.taxAmount <= 0.005
                                    ? 'Liquor (GST Exempt)'
                                    : 'Mixers GST / Liquor Tax')
                                : 'CGST + SGST Applied'),
                        icon: Icons.receipt_long,
                        iconColor: AppTheme.tertiary,
                        footerLeft: 'Tax Audit',
                        footerRight: '100% Reconciled',
                      ),
                      _stitchFinanceCard(
                        cardW,
                        label: 'Net Earnings (Excl. Tax)',
                        value: currency.format(ds.netAmount),
                        sub: 'Gross revenue minus statutory taxes',
                        icon: Icons.account_balance,
                        iconColor: AppTheme.secondary,
                        footerLeft: _scope == _ReportScope.rooms ? 'RevPAR' : 'Net-of-Tax Ratio',
                        footerRight: _scope == _ReportScope.rooms
                            ? '${currency.format(revPar)} / room'
                            : '${ds.grossRevenue > 0 ? ((ds.netAmount / ds.grossRevenue) * 100).toStringAsFixed(1) : '0.0'}%',
                      ),
                      _stitchFinanceCard(
                        cardW,
                        label: 'Settled Entries',
                        value: '${ds.rows.length}',
                        sub: _scope == _ReportScope.combined
                            ? '${ds.roomsCount} Rooms • ${ds.rows.length - ds.roomsCount} POS (${ds.barCount} Bar / ${ds.restaurantCount} Rest.)'
                            : 'Settled ${_scope.label} records',
                        icon: Icons.insights,
                        iconColor: AppTheme.primaryContainer,
                        footerLeft: 'Period Scope',
                        footerRight: _range.label,
                      ),
                    ],
                  );
                },
              ),

              // Separated Department Comparison Strip when viewing Combined or POS Combined
              if (_scope == _ReportScope.combined || _scope == _ReportScope.posCombined) ...[
                const SizedBox(height: 20),
                _buildDepartmentSplitStrip(ds, posStore, currency),
              ],

              // Payment / Channel Split + Top Items for POS / Combined Views
              if (ds.methodBreakdown.isNotEmpty || ds.topItems.isNotEmpty) ...[
                const SizedBox(height: 20),
                _buildBreakdownRow(ds, currency),
              ],

              if (_scope == _ReportScope.rooms || _scope == _ReportScope.combined) ...[
                const SizedBox(height: 20),
                _buildRoomOccupancySummaryCard(ds, currency),
              ],

              if (_scope != _ReportScope.rooms) ...[
                const SizedBox(height: 20),
                _buildGranularPosReportCard(posStore, currency),
              ],

              const SizedBox(height: 24),

              // Unified or Separated Ledger Table
              Container(
                decoration: BoxDecoration(
                  color: AppTheme.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppTheme.border),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(20),
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 12,
                        runSpacing: 10,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${ds.title} — Itemized Ledger (${filtered.length})',
                                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppTheme.textPrimary),
                              ),
                              const Text(
                                'Includes exact source tag, channel/payment mode, net, tax/GST, and settled total',
                                style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                              ),
                            ],
                          ),
                          Wrap(
                            spacing: 10,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Container(
                                height: 36,
                                padding: const EdgeInsets.symmetric(horizontal: 10),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: AppTheme.borderStrong),
                                ),
                                child: DropdownButtonHideUnderline(
                                  child: DropdownButton<String>(
                                    value: _payModeFilter,
                                    isDense: true,
                                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppTheme.textPrimary),
                                    items: const [
                                      DropdownMenuItem(value: 'All', child: Text('Pay Mode: All')),
                                      DropdownMenuItem(value: 'UPI', child: Text('Pay Mode: UPI')),
                                      DropdownMenuItem(value: 'Cash', child: Text('Pay Mode: Cash')),
                                      DropdownMenuItem(value: 'Card', child: Text('Pay Mode: Card')),
                                      DropdownMenuItem(value: 'Bank Transfer', child: Text('Pay Mode: Bank Transfer')),
                                      DropdownMenuItem(value: 'Pre-Paid', child: Text('Pay Mode: Pre-Paid')),
                                      DropdownMenuItem(value: 'Pending', child: Text('Pay Mode: Pending')),
                                    ],
                                    onChanged: (v) {
                                      if (v != null) setState(() => _payModeFilter = v);
                                    },
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: 220,
                                height: 36,
                                child: TextField(
                                  onChanged: (v) => setState(() => _searchQuery = v),
                                  style: const TextStyle(fontSize: 12),
                                  decoration: const InputDecoration(
                                    prefixIcon: Icon(Icons.search, size: 17, color: AppTheme.secondary),
                                    hintText: 'Filter rows, room, bill, pay...',
                                    contentPadding: EdgeInsets.symmetric(horizontal: 10),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    LayoutBuilder(
                      builder: (ctx, boxConstraints) {
                        final tableWidth = boxConstraints.maxWidth < 1060 ? 1060.0 : boxConstraints.maxWidth;
                        return Scrollbar(
                          thumbVisibility: boxConstraints.maxWidth < 1060,
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: SizedBox(
                            width: tableWidth,
                            child: Column(
                              children: [
                                Container(
                                  color: AppTheme.surfaceLow,
                                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
                                  child: const Row(
                                    children: [
                                      Expanded(flex: 2, child: Text('SOURCE', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: AppTheme.textSecondary))),
                                      Expanded(flex: 2, child: Text('REF #', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: AppTheme.textSecondary))),
                                      Expanded(flex: 3, child: Text('GUEST / TABLE', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: AppTheme.textSecondary))),
                                      Expanded(flex: 3, child: Text('ITEMS / STAY', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: AppTheme.textSecondary))),
                                      Expanded(flex: 1, child: Text('DAYS', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: AppTheme.textSecondary))),
                                      Expanded(flex: 2, child: Text('CHANNEL / INFO', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: AppTheme.textSecondary))),
                                      Expanded(flex: 3, child: Text('CHECKOUT PAY MODE', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: AppTheme.textSecondary))),
                                      Expanded(flex: 2, child: Text('NET', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: AppTheme.textSecondary))),
                                      Expanded(flex: 2, child: Text('TAX / GST', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: AppTheme.textSecondary))),
                                      Expanded(flex: 2, child: Text('TOTAL', textAlign: TextAlign.right, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: AppTheme.textSecondary))),
                                    ],
                                  ),
                                ),
                                if (filtered.isEmpty)
                                  const Padding(
                                    padding: EdgeInsets.symmetric(vertical: 36, horizontal: 20),
                                    child: Center(
                                      child: Text(
                                        'No settled records found for this section and period.',
                                        style: TextStyle(fontSize: 13, color: AppTheme.textSecondary),
                                      ),
                                    ),
                                  )
                                else
                                  ListView.separated(
                                    shrinkWrap: true,
                                    physics: const NeverScrollableScrollPhysics(),
                                    itemCount: filtered.length,
                                    separatorBuilder: (_, __) => const Divider(height: 1, color: Color(0x1AC3C6D7)),
                                    itemBuilder: (context, idx) {
                                      final r = filtered[idx];
                                      final badgeColor = r.source == 'ROOM'
                                          ? const Color(0xFFDBEAFE)
                                          : (r.source == 'BAR' ? const Color(0xFFFEF3C7) : const Color(0xFFFEE2E2));
                                      final badgeText = r.source == 'ROOM'
                                          ? const Color(0xFF1D4ED8)
                                          : (r.source == 'BAR' ? const Color(0xFF92400E) : const Color(0xFFB91C1C));

                                      return Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                                        child: Row(
                                          children: [
                                            Expanded(
                                              flex: 2,
                                              child: Align(
                                                alignment: Alignment.centerLeft,
                                                child: Container(
                                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                                  decoration: BoxDecoration(
                                                    color: badgeColor,
                                                    borderRadius: BorderRadius.circular(12),
                                                  ),
                                                  child: Text(
                                                    r.source,
                                                    maxLines: 1,
                                                    softWrap: false,
                                                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: badgeText),
                                                  ),
                                                ),
                                              ),
                                            ),
                                            Expanded(
                                              flex: 2,
                                              child: Text(
                                                r.ref,
                                                style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AppTheme.primary),
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                            Expanded(
                                              flex: 3,
                                              child: Column(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  Text(r.party, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppTheme.textPrimary), overflow: TextOverflow.ellipsis),
                                                  Text(r.dateLabel, style: const TextStyle(fontSize: 10.5, color: AppTheme.textSecondary), overflow: TextOverflow.ellipsis),
                                                ],
                                              ),
                                            ),
                                            Expanded(
                                              flex: 3,
                                              child: Text(r.itemsDetail, style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary), maxLines: 2, overflow: TextOverflow.ellipsis),
                                            ),
                                            Expanded(
                                              flex: 1,
                                              child: Text(
                                                r.source == 'ROOM' ? '${r.stayDays}d' : '-',
                                                style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AppTheme.textPrimary),
                                              ),
                                            ),
                                            Expanded(
                                              flex: 2,
                                              child: Align(
                                                alignment: Alignment.centerLeft,
                                                child: Container(
                                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                                  decoration: BoxDecoration(color: AppTheme.secondaryContainer, borderRadius: BorderRadius.circular(12)),
                                                  child: Text(r.methodOrChannel, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: AppTheme.onSecondaryFixed), overflow: TextOverflow.ellipsis),
                                                ),
                                              ),
                                            ),
                                            Expanded(
                                              flex: 3,
                                              child: r.source == 'ROOM' && r.reservationId != null && r.reservationId!.isNotEmpty
                                                  ? Align(
                                                      alignment: Alignment.centerLeft,
                                                      child: Container(
                                                        height: 28,
                                                        padding: const EdgeInsets.symmetric(horizontal: 8),
                                                        decoration: BoxDecoration(
                                                          color: const Color(0xFFF8FAFC),
                                                          borderRadius: BorderRadius.circular(8),
                                                          border: Border.all(color: const Color(0xFFCBD5E1)),
                                                        ),
                                                        child: DropdownButtonHideUnderline(
                                                          child: DropdownButton<String>(
                                                            value: const ['UPI', 'Cash', 'Card', 'Bank Transfer', 'Pre-Paid', 'Pending']
                                                                    .contains(r.checkoutPayMode)
                                                                ? r.checkoutPayMode
                                                                : null,
                                                            hint: Text(
                                                              r.checkoutPayMode,
                                                              style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: AppTheme.textPrimary),
                                                            ),
                                                            isDense: true,
                                                            style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: AppTheme.textPrimary),
                                                            items: const ['UPI', 'Cash', 'Card', 'Bank Transfer', 'Pre-Paid', 'Pending']
                                                                .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                                                                .toList(),
                                                            onChanged: (newMode) {
                                                              if (newMode != null && newMode != r.checkoutPayMode) {
                                                                _updateRoomCheckoutPayMode(r.reservationId!, newMode);
                                                              }
                                                            },
                                                          ),
                                                        ),
                                                      ),
                                                    )
                                                  : Align(
                                                      alignment: Alignment.centerLeft,
                                                      child: Container(
                                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                                        decoration: BoxDecoration(color: const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(12)),
                                                        child: Text(r.checkoutPayMode, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppTheme.textPrimary), overflow: TextOverflow.ellipsis),
                                                      ),
                                                    ),
                                            ),
                                            Expanded(flex: 2, child: Text(currency.format(r.netAmount), style: const TextStyle(fontSize: 12, color: AppTheme.textPrimary))),
                                            Expanded(flex: 2, child: Text(currency.format(r.taxAmount), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppTheme.tertiary))),
                                            Expanded(flex: 2, child: Text(currency.format(r.totalAmount), textAlign: TextAlign.right, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppTheme.textPrimary))),
                                          ],
                                        ),
                                      );
                                    },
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
              const SizedBox(height: 20),

              // Accounting Guide Card
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: AppTheme.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppTheme.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.info_outline, color: AppTheme.primaryContainer, size: 20),
                        SizedBox(width: 8),
                        Text('Combined & Separated Revenue Accounting Guide', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: AppTheme.textPrimary)),
                      ],
                    ),
                    const Divider(color: AppTheme.surfaceContainer, height: 22),
                    _explanationItem(
                      'Statutory Hospitality & F&B Taxes = ${currency.format(ds.taxAmount)}',
                      'Hotel Room tariffs apply $gstStr% Hospitality GST. Restaurant food bills apply 5% GST (2.5% CGST + 2.5% SGST), while FL-3 alcoholic beverages remain GST-exempt per Kerala excise rules.',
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

  Widget _buildRoomOccupancySummaryCard(_ReportDataset ds, NumberFormat currency) {
    return Container(
      padding: const EdgeInsets.all(18),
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
                    'Room Occupancy Summary (Rooms Occupied & Stay Days)',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppTheme.textPrimary),
                  ),
                  Text(
                    'Number of rooms occupied by each guest/group and total days stayed during selected period',
                    style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: const Color(0xFFDBEAFE),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      '${ds.distinctRoomsCount} Distinct Room(s) Occupied',
                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF1D4ED8)),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: const Color(0xFFDCFCE7),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      '${ds.roomNights} Total Occupied Day(s)',
                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF166534)),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (ds.occupancySummaries.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Text(
                'No settled room occupancy records found in this date range.',
                style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary),
              ),
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final w = constraints.maxWidth < 860 ? 860.0 : constraints.maxWidth;
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: w,
                    child: Column(
                      children: [
                        Container(
                          color: AppTheme.surfaceLow,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                          child: const Row(
                            children: [
                              Expanded(flex: 3, child: Text('GUEST / GROUP', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppTheme.textSecondary))),
                              Expanded(flex: 2, child: Text('ROOMS OCCUPIED', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppTheme.textSecondary))),
                              Expanded(flex: 2, child: Text('ROOM NOS.', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppTheme.textSecondary))),
                              Expanded(flex: 3, child: Text('STAY DATES', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppTheme.textSecondary))),
                              Expanded(flex: 2, child: Text('DAYS / STAY', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppTheme.textSecondary))),
                              Expanded(flex: 2, child: Text('ROOM-DAYS', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppTheme.textSecondary))),
                              Expanded(flex: 2, child: Text('CHECKOUT PAY MODE', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppTheme.textSecondary))),
                              Expanded(flex: 2, child: Text('BILLING', textAlign: TextAlign.right, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppTheme.textSecondary))),
                            ],
                          ),
                        ),
                        ...ds.occupancySummaries.map((o) => Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                              decoration: const BoxDecoration(
                                border: Border(bottom: BorderSide(color: Color(0x1AC3C6D7))),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    flex: 3,
                                    child: Text(o.guestName, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppTheme.textPrimary), overflow: TextOverflow.ellipsis),
                                  ),
                                  Expanded(
                                    flex: 2,
                                    child: Text('${o.roomsOccupiedCount} room(s)', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AppTheme.primary)),
                                  ),
                                  Expanded(
                                    flex: 2,
                                    child: Text(o.roomNumbers.join(', '), style: const TextStyle(fontSize: 11.5, color: AppTheme.textPrimary), overflow: TextOverflow.ellipsis),
                                  ),
                                  Expanded(
                                    flex: 3,
                                    child: Text(o.dateRangeLabel, style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary), overflow: TextOverflow.ellipsis),
                                  ),
                                  Expanded(
                                    flex: 2,
                                    child: Text('${o.daysPerStay} day(s)', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: AppTheme.textPrimary)),
                                  ),
                                  Expanded(
                                    flex: 2,
                                    child: Text('${o.totalRoomDays} day(s)', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF166534))),
                                  ),
                                  Expanded(
                                    flex: 2,
                                    child: Text(o.checkoutPaymentMode, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppTheme.textPrimary), overflow: TextOverflow.ellipsis),
                                  ),
                                  Expanded(
                                    flex: 2,
                                    child: Text(currency.format(o.totalBilling), textAlign: TextAlign.right, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppTheme.textPrimary)),
                                  ),
                                ],
                              ),
                            )),
                      ],
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _buildDepartmentSplitStrip(
    _ReportDataset ds,
    POSStore posStore,
    NumberFormat currency,
  ) {
    final total = ds.grossRevenue > 0 ? ds.grossRevenue : 1.0;
    final cards = <({
      _ReportScope scope,
      String title,
      IconData icon,
      Color accent,
      double gross,
      double tax,
      int count,
      String unitLabel,
    })>[
      if (_scope == _ReportScope.combined)
        (
          scope: _ReportScope.rooms,
          title: 'Hotel Rooms',
          icon: Icons.king_bed_outlined,
          accent: const Color(0xFF1D4ED8),
          gross: ds.roomsGross,
          tax: ds.roomsTax,
          count: ds.roomsCount,
          unitLabel: 'Folios',
        ),
      (
        scope: _ReportScope.bar,
        title: 'Bar Counter',
        icon: Icons.local_bar_outlined,
        accent: const Color(0xFFB45309),
        gross: ds.barGross,
        tax: ds.barTax,
        count: ds.barCount,
        unitLabel: 'Bills',
      ),
      (
        scope: _ReportScope.restaurant,
        title: 'Restaurant Dining',
        icon: Icons.restaurant_outlined,
        accent: const Color(0xFFC62828),
        gross: ds.restaurantGross,
        tax: ds.restaurantTax,
        count: ds.restaurantCount,
        unitLabel: 'Bills',
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth > 860 ? cards.length : 1;
        final cardW = (constraints.maxWidth - (16 * (cols - 1))) / cols;
        return Wrap(
          spacing: 16,
          runSpacing: 14,
          children: cards.map((c) {
            final pct = (c.gross / total).clamp(0.0, 1.0);
            return Container(
              width: cardW,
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
                    children: [
                      Icon(c.icon, size: 18, color: c.accent),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          c.title,
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppTheme.textPrimary),
                        ),
                      ),
                      Text(
                        '${(pct * 100).toStringAsFixed(1)}%',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: c.accent),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    currency.format(c.gross),
                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: AppTheme.textPrimary),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${c.count} ${c.unitLabel} • Net ${currency.format(c.gross - c.tax)} • Tax ${currency.format(c.tax)}',
                    style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                  ),
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: pct,
                      minHeight: 6,
                      backgroundColor: const Color(0xFFE2E8F0),
                      color: c.accent,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => setState(() => _scope = c.scope),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 32),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            side: BorderSide(color: c.accent.withValues(alpha: 0.45)),
                            foregroundColor: c.accent,
                          ),
                          child: const Text('View Separate', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                        ),
                      ),
                      const SizedBox(width: 6),
                      IconButton(
                        tooltip: 'Download ${c.title} PDF',
                        icon: Icon(Icons.picture_as_pdf_outlined, size: 18, color: c.accent),
                        onPressed: () => _exportDatasetPdf(c.scope, posStore),
                      ),
                      IconButton(
                        tooltip: 'Download ${c.title} CSV',
                        icon: Icon(Icons.file_download_outlined, size: 18, color: c.accent),
                        onPressed: () => _exportDatasetCsv(c.scope, posStore),
                      ),
                    ],
                  ),
                ],
              ),
            );
          }).toList(),
        );
      },
    );
  }

  Widget _buildBreakdownRow(_ReportDataset ds, NumberFormat currency) {
    final sortedMethods = ds.methodBreakdown.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 780 && ds.topItems.isNotEmpty;
        final methodCard = Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppTheme.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Channel & Payment Mode Split', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppTheme.textPrimary)),
              const SizedBox(height: 10),
              if (sortedMethods.isEmpty)
                const Text('No settled collections yet.', style: TextStyle(fontSize: 12, color: AppTheme.textSecondary))
              else
                ...sortedMethods.map((e) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(e.key, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppTheme.textPrimary)),
                          Text(currency.format(e.value), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppTheme.primary)),
                        ],
                      ),
                    )),
            ],
          ),
        );

        if (ds.topItems.isEmpty) {
          return methodCard;
        }

        final topCard = Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppTheme.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Top Selling ${_scope.label} Items', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppTheme.textPrimary)),
              const SizedBox(height: 10),
              ...ds.topItems.map((e) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(child: Text(e.key, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppTheme.textPrimary), overflow: TextOverflow.ellipsis)),
                        Text('${e.value} sold', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF0F766E))),
                      ],
                    ),
                  )),
            ],
          ),
        );

        if (wide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: methodCard),
              const SizedBox(width: 16),
              Expanded(child: topCard),
            ],
          );
        }
        return Column(
          children: [
            methodCard,
            const SizedBox(height: 14),
            topCard,
          ],
        );
      },
    );
  }

  Widget _stitchFinanceCard(
    double width, {
    required String label,
    required String value,
    required String sub,
    required IconData icon,
    Color iconColor = AppTheme.primary,
    required String footerLeft,
    required String footerRight,
  }) {
    return Container(
      width: width,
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
              Expanded(child: Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppTheme.textSecondary), overflow: TextOverflow.ellipsis)),
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(color: AppTheme.surfaceLow, borderRadius: BorderRadius.circular(8)),
                child: Icon(icon, size: 17, color: iconColor),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(value, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700, color: AppTheme.textPrimary)),
          const SizedBox(height: 2),
          Text(sub, style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary), maxLines: 1, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(color: AppTheme.surfaceLow, borderRadius: BorderRadius.circular(8)),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(footerLeft, style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
                Text(footerRight, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppTheme.primary)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _explanationItem(String title, String body) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: AppTheme.surfaceLow, borderRadius: BorderRadius.circular(10)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppTheme.textPrimary)),
          const SizedBox(height: 4),
          Text(body, style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary, height: 1.4)),
        ],
      ),
    );
  }

  Widget _buildGranularPosReportCard(POSStore posStore, NumberFormat currency) {
    final settledRooms = _reservations
        .where((r) =>
            r.status != 'CANCELLED' &&
            r.paymentStatus.toUpperCase() == 'PAID' &&
            _reservationMatchesRange(r))
        .toList();
    final settledRoomChargeOrderIds = <String>{};
    for (final r in settledRooms) {
      final isCheckedOut = r.status.trim().toUpperCase() == 'CHECKED_OUT';
      for (final c in r.extraCharges) {
        final isItemSettled = c['settled'] == true;
        if (!isCheckedOut && !isItemSettled) continue;
        final oid = c['orderId']?.toString().trim() ?? '';
        if (oid.isNotEmpty) settledRoomChargeOrderIds.add(oid);
      }
    }

    final orders = posStore.orders.where((o) => _matchesRange(o.createdAt)).toList();
    final paid = orders.where((o) {
      if (!o.isPaid) return false;
      if ((o.total - o.refundedAmount) <= 0.01) return false;
      if (o.paymentMethod == 'Room Charge' &&
          !settledRoomChargeOrderIds.contains(o.id)) {
        return false;
      }
      final split = posStore.computeSectionBreakdown(o);
      if (_scope == _ReportScope.bar) {
        return split.barTotal > 0 ||
            o.items.any((i) => posStore.isBarOrderItem(i, o.section));
      }
      if (_scope == _ReportScope.restaurant) {
        return split.kitchenTotal > 0 ||
            o.items.any((i) => !posStore.isBarOrderItem(i, o.section));
      }
      return true;
    }).toList();
    final cancelled = orders.where((o) {
      if (!o.isCancelled) return false;
      if (_scope == _ReportScope.bar && o.section != 'bar') return false;
      if (_scope == _ReportScope.restaurant && o.section != 'restaurant') return false;
      return true;
    }).toList();

    final Map<String, double> catSales = {};
    final Map<String, double> staffSales = {};
    double cogs = 0.0;
    double rev = 0.0;
    double cgstSgst = 0.0;
    double liquorTax = 0.0;
    double svc = 0.0;
    double roundOff = 0.0;
    double discounts = 0.0;
    double refunds = 0.0;

    for (final o in paid) {
      final netFull = (o.total - o.refundedAmount).clamp(0.0, o.total);
      final netRatio = o.total > 0 ? (netFull / o.total) : 1.0;
      final split = posStore.computeSectionBreakdown(o);
      final secRev = _scope == _ReportScope.bar
          ? split.barTotal
          : (_scope == _ReportScope.restaurant ? split.kitchenTotal : netFull);
      final secShare = netFull > 0 ? (secRev / netFull) : 1.0;

      rev += secRev;
      if (_scope == _ReportScope.bar) {
        liquorTax += o.liquorTax * netRatio;
        cgstSgst += (split.barTax - (o.liquorTax * netRatio)).clamp(0.0, split.barTax);
      } else if (_scope == _ReportScope.restaurant) {
        cgstSgst += split.kitchenTax;
      } else {
        cgstSgst += (o.cgst + o.sgst) * netRatio;
        liquorTax += o.liquorTax * netRatio;
      }
      svc += o.serviceCharge * netRatio * secShare;
      roundOff += o.roundOff * netRatio * secShare;
      discounts += o.discount * netRatio * secShare;
      refunds += o.refundedAmount * secShare;
      staffSales[o.cashierName] = (staffSales[o.cashierName] ?? 0.0) + secRev;

      for (final item in o.items) {
        final isBarItm = posStore.isBarOrderItem(item, o.section);
        if (_scope == _ReportScope.bar && !isBarItm) continue;
        if (_scope == _ReportScope.restaurant && isBarItm) continue;

        final cat = item['category']?.toString() ?? 'General';
        final name = item['name']?.toString() ?? '';
        final qty = (item['quantity'] as num?)?.toInt() ?? 1;
        final price = (item['price'] as num?)?.toDouble() ?? 0.0;
        catSales[cat] = (catSales[cat] ?? 0.0) + (price * qty * netRatio);
        final prod = posStore.allProducts
            .where((p) => p.id == item['productId']?.toString() || p.name == name)
            .firstOrNull;
        cogs += (prod?.effectiveCostPrice ?? (price * 0.4)) * qty * netRatio;
      }
    }

    final netTaxablePos = (rev - cgstSgst - liquorTax - svc).clamp(0.0, rev);
    final grossProfit = (netTaxablePos - cogs).clamp(0.0, netTaxablePos);
    final marginPct = netTaxablePos > 0 ? (grossProfit / netTaxablePos * 100) : 0.0;
    final sortedCats = catSales.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final sortedStaff = staffSales.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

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
          const Text(
            'Granular POS Analytics — Categories, COGS/Margin, Tax Audit & Staff Leaderboard',
            style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: AppTheme.textPrimary),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 14,
            runSpacing: 14,
            children: [
              _explanationItem(
                'Category-Wise Sales (${sortedCats.length})',
                sortedCats.isEmpty
                    ? 'No POS category sales in range.'
                    : sortedCats
                        .take(5)
                        .map((e) => '${e.key}: ${currency.format(e.value.round())}')
                        .join('\n'),
              ),
              _explanationItem(
                'COGS & Gross Margin (${marginPct.toStringAsFixed(1)}%)',
                'Net Sales: ${currency.format(netTaxablePos.round())}\nEst. COGS: ${currency.format(cogs.round())}\nGross Profit: ${currency.format(grossProfit.round())}',
              ),
              _explanationItem(
                'Tax, Discounts & Voids Audit',
                'Food CGST+SGST: ₹${cgstSgst.toStringAsFixed(2)} | Liquor VAT: ₹${liquorTax.toStringAsFixed(2)}\nService Chg: ₹${svc.toStringAsFixed(0)} | Round-Off: ₹${roundOff.toStringAsFixed(2)}\nDiscounts: -₹${discounts.toStringAsFixed(0)} | Refunds: -₹${refunds.toStringAsFixed(0)} | Cancelled: ${cancelled.length}',
              ),
              _explanationItem(
                'Staff Performance (${sortedStaff.length})',
                sortedStaff.isEmpty
                    ? 'No POS staff activity in range.'
                    : sortedStaff
                        .take(5)
                        .map((e) => '${e.key}: ${currency.format(e.value.round())}')
                        .join('\n'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
