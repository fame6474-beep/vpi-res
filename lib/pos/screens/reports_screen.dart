import 'dart:convert';
import 'dart:typed_data';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../models/models.dart';
import '../services/download_helper.dart';
import '../services/pdf_export_service.dart';
import '../state/pos_store.dart';
import 'settlement_screen.dart';

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  String _sectionFilter = 'all'; // 'all' | 'bar' | 'restaurant'
  String _range = 'Today'; // 'Today' | '7 Days' | 'Month' | 'All Time' | 'Custom'

  @override
  Widget build(BuildContext context) {
    const restRed = Color(0xFFC62828);

    return DefaultTabController(
      length: 2,
      child: Column(
        children: [
          const DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border(
                bottom: BorderSide(color: Color(0xFFCBD5E1), width: 1.5),
              ),
            ),
            child: TabBar(
              indicatorColor: restRed,
              indicatorWeight: 3,
              labelColor: restRed,
              labelStyle: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              unselectedLabelColor: Color(0xFF374151),
              unselectedLabelStyle:
                  TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              tabs: [
                Tab(
                    icon: Icon(Icons.analytics, size: 22),
                    text: 'Sales Summary'),
                Tab(
                    icon: Icon(Icons.account_balance, size: 22),
                    text: 'Daily Cash Closing'),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              children: [
                _SalesAnalyticsTab(
                  sectionFilter: _sectionFilter,
                  onSectionChanged: (v) => setState(() => _sectionFilter = v),
                  range: _range,
                  onRangeChanged: (v) => setState(() => _range = v),
                ),
                SettlementScreen(
                  sectionFilter: _sectionFilter,
                  onSectionChanged: (v) => setState(() => _sectionFilter = v),
                  rangeFilter: _range == 'Custom' ? 'All Time' : _range,
                  onRangeChanged: (v) => setState(() => _range = v),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SalesAnalyticsTab extends StatefulWidget {
  final String sectionFilter;
  final ValueChanged<String> onSectionChanged;
  final String range;
  final ValueChanged<String> onRangeChanged;

  const _SalesAnalyticsTab({
    required this.sectionFilter,
    required this.onSectionChanged,
    required this.range,
    required this.onRangeChanged,
  });

  @override
  State<_SalesAnalyticsTab> createState() => _SalesAnalyticsTabState();
}

class _SalesAnalyticsTabState extends State<_SalesAnalyticsTab>
    with AutomaticKeepAliveClientMixin {
  DateTimeRange? _customRange;

  String get _sectionFilter => widget.sectionFilter;
  String get _range => widget.range;

  @override
  bool get wantKeepAlive => true;

  bool _inRange(DateTime dt) {
    final now = DateTime.now();
    if (_range == 'Custom' && _customRange != null) {
      final start = DateTime(_customRange!.start.year,
          _customRange!.start.month, _customRange!.start.day);
      final end = DateTime(_customRange!.end.year, _customRange!.end.month,
          _customRange!.end.day, 23, 59, 59);
      return !dt.isBefore(start) && !dt.isAfter(end);
    }
    if (_range == 'Today') {
      return dt.year == now.year && dt.month == now.month && dt.day == now.day;
    }
    if (_range == '7 Days') {
      return now.difference(dt).inDays <= 7;
    }
    if (_range == 'Month') {
      return dt.year == now.year && dt.month == now.month;
    }
    return true;
  }

  Future<void> _pickCustomRange() async {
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
      });
      widget.onRangeChanged('Custom');
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final store = context.watch<POSStore>();
    const barGold = Color(0xFFFFC107);
    const barDarkGold = Color(0xFFB45309);
    const restRed = Color(0xFFC62828);
    const darkGreen = Color(0xFF15803D);

    final ordersInRange =
        store.orders.where((o) => _inRange(o.createdAt)).toList();
    final settled = ordersInRange.where((o) => o.isPaid).toList();
    final activeSettled = settled.where((o) {
      if ((o.total - o.refundedAmount) <= 0.01) return false;
      if (_sectionFilter == 'all') return true;
      final hasBar = o.items.any((i) => store.isBarOrderItem(i, o.section));
      final hasRest = o.items.any((i) => !store.isBarOrderItem(i, o.section));
      return _sectionFilter == 'bar'
          ? (hasBar || (o.items.isEmpty && o.section == 'bar'))
          : (hasRest || (o.items.isEmpty && o.section == 'restaurant'));
    }).toList();
    final openTabs = ordersInRange.where((o) {
      if (!o.isOpen) return false;
      if (_sectionFilter == 'all') return true;
      final hasBar = o.items.any((i) => store.isBarOrderItem(i, o.section));
      final hasRest = o.items.any((i) => !store.isBarOrderItem(i, o.section));
      return _sectionFilter == 'bar'
          ? (hasBar || (o.items.isEmpty && o.section == 'bar'))
          : (hasRest || (o.items.isEmpty && o.section == 'restaurant'));
    }).toList();
    final cancelledBills = ordersInRange.where((o) => o.isCancelled).toList();

    double ratio(BillOrder o) => o.total > 0
        ? ((o.total - o.refundedAmount).clamp(0.0, o.total) / o.total)
        : 0.0;

    double orderRevForFilter(BillOrder o) {
      if (_sectionFilter == 'all') {
        return (o.total - o.refundedAmount).clamp(0.0, o.total);
      }
      final split = store.computeSectionBreakdown(o);
      return _sectionFilter == 'bar' ? split.barTotal : split.kitchenTotal;
    }

    final double grossRev =
        activeSettled.fold(0.0, (s, o) => s + orderRevForFilter(o));
    double totalGst = 0.0;
    double totalLiquorTax = 0.0;
    double totalRoundOff = 0.0;
    double totalSvc = 0.0;
    double totalDisc = 0.0;
    for (final o in activeSettled) {
      final nr = ratio(o);
      final netFull = (o.total - o.refundedAmount).clamp(0.0, o.total);
      final secRev = orderRevForFilter(o);
      final secShare = netFull > 0 ? (secRev / netFull) : 1.0;
      final split = store.computeSectionBreakdown(o);
      if (_sectionFilter == 'all') {
        totalGst += (o.cgst + o.sgst) * nr;
        totalLiquorTax += o.liquorTax * nr;
      } else if (_sectionFilter == 'bar') {
        totalLiquorTax += o.liquorTax * nr;
        totalGst += (split.barTax - (o.liquorTax * nr)).clamp(0.0, split.barTax);
      } else {
        totalGst += split.kitchenTax;
      }
      totalRoundOff += o.roundOff * nr * secShare;
      totalSvc += o.serviceCharge * nr * secShare;
      totalDisc += o.discount * nr * secShare;
    }
    final double totalRefunds =
        settled.fold(0.0, (s, o) => s + o.refundedAmount);
    final double cancelledTotal =
        cancelledBills.fold(0.0, (s, o) => s + o.total);
    final double netTaxable =
        (grossRev - totalGst - totalLiquorTax - totalSvc)
            .clamp(0.0, double.infinity);
    final double avgOrder =
        activeSettled.isNotEmpty ? grossRev / activeSettled.length : 0.0;
    final double openVal = openTabs.fold(0.0, (s, o) => s + orderRevForFilter(o));

    double barSales = 0.0;
    double restSales = 0.0;
    double totalCogs = 0.0;
    for (final o in settled.where((o) => (o.total - o.refundedAmount) > 0.01)) {
      final split = store.computeSectionRevenue(o);
      barSales += split.barTotal;
      restSales += split.kitchenTotal;
    }

    final Map<String, double> paymentBreakdown = {};
    final Map<String, double> staffBreakdown = {};
    final Map<String, double> categorySales = {};
    final Map<String, int> topItems = {};
    final Map<String, ({int qty, double rev, double cost})> itemMarginMap = {};

    for (final o in activeSettled) {
      final netRatio = ratio(o);
      final netFull = (o.total - o.refundedAmount).clamp(0.0, o.total);
      final secRev = orderRevForFilter(o);
      final secShare = netFull > 0 ? (secRev / netFull) : 1.0;

      if (o.paymentSplits.isNotEmpty) {
        for (final sp in o.paymentSplits.entries) {
          final payKey = sp.key == 'Room Charge' ? 'Room Charge (Folio)' : sp.key;
          paymentBreakdown[payKey] =
              (paymentBreakdown[payKey] ?? 0) + (sp.value * netRatio * secShare);
        }
      } else {
        final payKey =
            o.paymentMethod == 'Room Charge' ? 'Room Charge (Folio)' : o.paymentMethod;
        paymentBreakdown[payKey] = (paymentBreakdown[payKey] ?? 0) + secRev;
      }
      staffBreakdown[o.cashierName] =
          (staffBreakdown[o.cashierName] ?? 0) + secRev;
      for (final item in o.items) {
        final isBarItm = store.isBarOrderItem(item, o.section);
        if (_sectionFilter == 'bar' && !isBarItm) continue;
        if (_sectionFilter == 'restaurant' && isBarItm) continue;

        final name = item['name']?.toString() ?? 'Item';
        final cat = item['category']?.toString() ?? 'General';
        final qty = (item['quantity'] as num?)?.toInt() ?? 1;
        final lineRev =
            ((item['price'] as num?)?.toDouble() ?? 0.0) * qty * netRatio;
        final matchedProd = store.allProducts
            .where((p) => p.id == item['productId']?.toString() || name == p.name)
            .firstOrNull;
        final unitCost = matchedProd?.effectiveCostPrice ??
            (((item['price'] as num?)?.toDouble() ?? 0.0) * 0.4);
        final lineCost = unitCost * qty * netRatio;

        totalCogs += lineCost;
        topItems[name] = (topItems[name] ?? 0) + qty;
        categorySales[cat] = (categorySales[cat] ?? 0) + lineRev;
        final prev = itemMarginMap[name] ?? (qty: 0, rev: 0.0, cost: 0.0);
        itemMarginMap[name] = (
          qty: prev.qty + qty,
          rev: prev.rev + lineRev,
          cost: prev.cost + lineCost,
        );
      }
    }

    final sortedTopItems = topItems.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final sortedCategories = categorySales.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final sortedMarginItems = itemMarginMap.entries.toList()
      ..sort((a, b) => b.value.rev.compareTo(a.value.rev));
    final double grossProfit = (netTaxable - totalCogs).clamp(0.0, netTaxable);
    final double marginPct = netTaxable > 0 ? (grossProfit / netTaxable * 100) : 0.0;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 12,
            children: [
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Sales & Performance Reports',
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF111827),
                      )),
                  Text(
                      'See total Bar & Kitchen sales, cash/UPI totals, and most popular items',
                      style:
                          TextStyle(color: Color(0xFF374151), fontSize: 15)),
                ],
              ),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'all', label: Text('Combined POS')),
                      ButtonSegment(value: 'bar', label: Text('Bar Only')),
                      ButtonSegment(value: 'restaurant', label: Text('Restaurant Only')),
                    ],
                    selected: {_sectionFilter},
                    onSelectionChanged: (s) => widget.onSectionChanged(s.first),
                  ),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'Today', label: Text('Today')),
                      ButtonSegment(value: '7 Days', label: Text('7 Days')),
                      ButtonSegment(value: 'Month', label: Text('Month')),
                      ButtonSegment(value: 'All Time', label: Text('All')),
                    ],
                    selected: {_range == 'Custom' ? 'All Time' : _range},
                    onSelectionChanged: (s) => widget.onRangeChanged(s.first),
                  ),
                  OutlinedButton.icon(
                    onPressed: _pickCustomRange,
                    icon: const Icon(Icons.date_range, size: 18),
                    label: Text(
                      _range == 'Custom' && _customRange != null
                          ? '${DateFormat('dd MMM').format(_customRange!.start)} - ${DateFormat('dd MMM').format(_customRange!.end)}'
                          : 'Custom Dates',
                    ),
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF1E3A8A),
                      backgroundColor: const Color(0xFFEFF6FF),
                      side: const BorderSide(color: Color(0xFF2563EB)),
                      minimumSize: const Size(0, 44),
                    ),
                    onPressed: () {
                      final scopeName = _sectionFilter == 'bar'
                          ? 'Bar_Only'
                          : (_sectionFilter == 'restaurant'
                              ? 'Restaurant_Only'
                              : 'Combined_POS');
                      final buf = StringBuffer();
                      buf.writeln(
                          'Bill No,Date,Section Filter,Outlet,Table/Room,Payment Mode,Gross (INR),Tax (INR),Net Revenue (INR),Items');
                      String esc(String v) => '"${v.replaceAll('"', '""')}"';
                      for (final o in activeSettled) {
                        final netSec = orderRevForFilter(o);
                        final split = store.computeSectionBreakdown(o);
                        final taxSec = _sectionFilter == 'all'
                            ? (o.cgst + o.sgst + o.liquorTax) * ratio(o)
                            : (_sectionFilter == 'bar'
                                ? split.barTax
                                : split.kitchenTax);
                        final itemSummary = o.items
                            .where((i) {
                              if (_sectionFilter == 'all') return true;
                              final isB = store.isBarOrderItem(i, o.section);
                              return _sectionFilter == 'bar' ? isB : !isB;
                            })
                            .map((i) => '${i['quantity'] ?? 1}x ${i['name'] ?? ''}')
                            .join('; ');
                        buf.writeln([
                          esc(o.id),
                          esc(DateFormat('yyyy-MM-dd HH:mm').format(o.createdAt)),
                          esc(scopeName),
                          esc(o.venueName),
                          esc(o.tableNumber),
                          esc(o.paymentMethod),
                          netSec.toStringAsFixed(2),
                          taxSec.toStringAsFixed(2),
                          (netSec - taxSec).clamp(0.0, netSec).toStringAsFixed(2),
                          esc(itemSummary),
                        ].join(','));
                      }
                      final bytes = Uint8List.fromList(utf8.encode(buf.toString()));
                      final stamp = DateFormat('yyyyMMdd_HHmm').format(DateTime.now());
                      downloadBytes(bytes, 'VPI_POS_${scopeName}_$stamp.csv',
                          mimeType: 'text/csv');
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                              'Exported ${activeSettled.length} $scopeName bill(s) to CSV!'),
                        ),
                      );
                    },
                    icon: const Icon(Icons.download, size: 18),
                    label: const Text('Export CSV',
                        style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: barGold,
                      foregroundColor: const Color(0xFF111827),
                      minimumSize: const Size(0, 48),
                    ),
                    onPressed: () => PdfExportService.downloadSalesReportPdf(
                      profile: store.storeProfile,
                      rangeLabel: '${_sectionFilter == 'bar' ? 'Bar Only' : (_sectionFilter == 'restaurant' ? 'Restaurant Only' : 'Combined POS')} • ${_range == 'Custom' && _customRange != null ? '${DateFormat('dd MMM').format(_customRange!.start)} - ${DateFormat('dd MMM').format(_customRange!.end)}' : _range}',
                      grossRevenue: grossRev,
                      netTaxable: netTaxable,
                      totalGst: totalGst + totalLiquorTax,
                      totalDiscount: totalDisc,
                      settledCount: activeSettled.length,
                      openCount: openTabs.length,
                      paymentBreakdown: paymentBreakdown,
                      topItems: sortedTopItems.take(10).toList(),
                    ),
                    icon: const Icon(Icons.picture_as_pdf),
                    label: const Text('Download Report PDF',
                        style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 20),

          Wrap(
            spacing: 14,
            runSpacing: 14,
            children: [
              _statBox(
                  'Total Collected',
                  '₹${grossRev.toStringAsFixed(2)}',
                  (paymentBreakdown['Room Charge (Folio)'] ?? 0.0) > 0.01
                      ? '${activeSettled.length} bills (incl. ₹${(paymentBreakdown['Room Charge (Folio)'] ?? 0.0).toStringAsFixed(0)} Room Folio)'
                      : '${activeSettled.length} paid bills',
                  darkGreen),
              _statBox(
                  'Sales Before Tax',
                  '₹${netTaxable.toStringAsFixed(2)}',
                  'Tax ₹${(totalGst + totalLiquorTax).toStringAsFixed(2)} • Svc ₹${totalSvc.toStringAsFixed(0)} • Disc ₹${totalDisc.toStringAsFixed(0)}',
                  barDarkGold),
              _statBox('Average Bill', '₹${avgOrder.toStringAsFixed(2)}',
                  'Across ${activeSettled.length} paid bill(s)', restRed),
              _statBox('Unpaid Open Tables', '₹${openVal.toStringAsFixed(2)}',
                  '${openTabs.length} open tables', const Color(0xFFC2410C)),
              _statBox(
                  'Bar vs Restaurant',
                  '₹${barSales.toStringAsFixed(0)} / ₹${restSales.toStringAsFixed(0)}',
                  'Bar Sales / Kitchen Sales',
                  barDarkGold),
            ],
          ),
          const SizedBox(height: 24),

          // Charts Row
          LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 900;
              final barChart = Container(
                height: 270,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border:
                      Border.all(color: const Color(0xFFCBD5E1), width: 1.5),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Bar vs Restaurant Sales',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF111827),
                        )),
                    const SizedBox(height: 16),
                    Expanded(
                      child: BarChart(
                        BarChartData(
                          alignment: BarChartAlignment.spaceAround,
                          maxY: ((barSales > restSales ? barSales : restSales) *
                                  1.25)
                              .clamp(100, double.infinity),
                          titlesData: FlTitlesData(
                            bottomTitles: AxisTitles(
                              sideTitles: SideTitles(
                                showTitles: true,
                                reservedSize: 34,
                                getTitlesWidget: (v, _) => Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: Text(
                                    v == 0 ? 'Bar Drinks' : 'Restaurant Food',
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFF111827),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            leftTitles: AxisTitles(
                              sideTitles: SideTitles(
                                showTitles: true,
                                reservedSize: 56,
                                interval: ((((barSales > restSales
                                                    ? barSales
                                                    : restSales) *
                                                1.25)
                                            .clamp(100, double.infinity)) /
                                        4)
                                    .ceilToDouble(),
                                getTitlesWidget: (v, meta) {
                                  if ((meta.max - v).abs() < 2 &&
                                      v != meta.max) {
                                    return const SizedBox.shrink();
                                  }
                                  return Text(
                                    '₹${v.toInt()}',
                                    style: const TextStyle(
                                      color: Color(0xFF374151),
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  );
                                },
                              ),
                            ),
                            topTitles: const AxisTitles(
                                sideTitles: SideTitles(showTitles: false)),
                            rightTitles: const AxisTitles(
                                sideTitles: SideTitles(showTitles: false)),
                          ),
                          borderData: FlBorderData(show: false),
                          barGroups: [
                            BarChartGroupData(x: 0, barRods: [
                              BarChartRodData(
                                  toY: barSales,
                                  color: barGold,
                                  width: 52,
                                  borderRadius: BorderRadius.circular(6)),
                            ]),
                            BarChartGroupData(x: 1, barRods: [
                              BarChartRodData(
                                  toY: restSales,
                                  color: restRed,
                                  width: 52,
                                  borderRadius: BorderRadius.circular(6)),
                            ]),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              );

              final payCard = Container(
                height: 270,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border:
                      Border.all(color: const Color(0xFFCBD5E1), width: 1.5),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('How Customers Paid',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF111827),
                        )),
                    const Divider(height: 20),
                    if (paymentBreakdown.isEmpty)
                      const Expanded(
                        child: Center(
                          child: Text('No paid bills in this period yet.',
                              style: TextStyle(
                                color: Color(0xFF374151),
                                fontSize: 15,
                              )),
                        ),
                      )
                    else
                      Expanded(
                        child: ListView(
                          children: paymentBreakdown.entries
                              .map((e) => Padding(
                                    padding:
                                        const EdgeInsets.symmetric(vertical: 7),
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text(e.key,
                                            style: const TextStyle(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w700,
                                              color: Color(0xFF111827),
                                            )),
                                        Text('₹${e.value.toStringAsFixed(2)}',
                                            style: const TextStyle(
                                              fontSize: 16,
                                              fontWeight: FontWeight.w800,
                                              color: barDarkGold,
                                            )),
                                      ],
                                    ),
                                  ))
                              .toList(),
                        ),
                      ),
                  ],
                ),
              );

              if (wide) {
                return Row(
                  children: [
                    Expanded(flex: 3, child: barChart),
                    const SizedBox(width: 18),
                    Expanded(flex: 2, child: payCard),
                  ],
                );
              }
              return Column(
                children: [barChart, const SizedBox(height: 16), payCard],
              );
            },
          ),
          const SizedBox(height: 20),

          // Lower Breakdown: Top Selling + Staff Performance
          LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 900;
              final topCard = _breakdownCard(
                context,
                'Most Popular Drinks & Dishes',
                sortedTopItems
                    .take(8)
                    .map((e) => MapEntry(e.key, '${e.value} sold'))
                    .toList(),
                barDarkGold,
              );
              final staffCard = _breakdownCard(
                context,
                'Staff Sales Totals',
                staffBreakdown.entries
                    .map((e) =>
                        MapEntry(e.key, '₹${e.value.toStringAsFixed(2)}'))
                    .toList(),
                restRed,
              );
              if (wide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: topCard),
                    const SizedBox(width: 18),
                    Expanded(child: staffCard),
                  ],
                );
              }
              return Column(
                children: [topCard, const SizedBox(height: 16), staffCard],
              );
            },
          ),
          const SizedBox(height: 20),

          // Granular Analytics: Category Mix, COGS/Margin, Tax Reconciliation & Voids Audit
          LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 900;
              final catCard = _breakdownCard(
                context,
                'Category-Wise Sales Mix',
                sortedCategories
                    .map((e) =>
                        MapEntry(e.key, '₹${e.value.toStringAsFixed(0)}'))
                    .toList(),
                barDarkGold,
              );
              final marginCard = _breakdownCard(
                context,
                'Item COGS & Gross Margin (${marginPct.toStringAsFixed(1)}% Avg)',
                [
                  MapEntry(
                    'Total Net vs COGS',
                    '₹${netTaxable.toStringAsFixed(0)} - ₹${totalCogs.toStringAsFixed(0)} = ₹${grossProfit.toStringAsFixed(0)}',
                  ),
                  ...sortedMarginItems.take(6).map((e) {
                    final gp = e.value.rev - e.value.cost;
                    final mp =
                        e.value.rev > 0 ? (gp / e.value.rev * 100) : 0.0;
                    return MapEntry(
                      '${e.key} (${e.value.qty}x)',
                      '₹${gp.toStringAsFixed(0)} (${mp.toStringAsFixed(0)}%)',
                    );
                  }),
                ],
                darkGreen,
              );
              final taxAuditCard = _breakdownCard(
                context,
                'Tax, Round-Off, Voids & Discounts Audit',
                [
                  MapEntry('CGST + SGST (${store.storeProfile.foodGstPercent.toStringAsFixed(1)}%)', '₹${totalGst.toStringAsFixed(2)}'),
                  MapEntry('${store.storeProfile.liquorTaxLabel} (${store.storeProfile.liquorTaxPercent.toStringAsFixed(1)}%)', '₹${totalLiquorTax.toStringAsFixed(2)}'),
                  MapEntry('Service Charge (${store.storeProfile.serviceChargePercent.toStringAsFixed(1)}%)', '₹${totalSvc.toStringAsFixed(2)}'),
                  MapEntry('Round-Off Net', '₹${totalRoundOff.toStringAsFixed(2)}'),
                  MapEntry('Discounts & Comps', '-₹${totalDisc.toStringAsFixed(2)}'),
                  MapEntry('Refunds Issued', '-₹${totalRefunds.toStringAsFixed(2)}'),
                  MapEntry('Cancelled Bills (${cancelledBills.length})', '₹${cancelledTotal.toStringAsFixed(0)} voided'),
                ],
                restRed,
              );

              if (wide) {
                return Column(
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: catCard),
                        const SizedBox(width: 18),
                        Expanded(child: marginCard),
                      ],
                    ),
                    const SizedBox(height: 18),
                    taxAuditCard,
                  ],
                );
              }
              return Column(
                children: [
                  catCard,
                  const SizedBox(height: 16),
                  marginCard,
                  const SizedBox(height: 16),
                  taxAuditCard,
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _statBox(String title, String val, String sub, Color accent) {
    return Container(
      width: 235,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFCBD5E1), width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style: const TextStyle(
                color: Color(0xFF374151),
                fontSize: 14,
                fontWeight: FontWeight.w600,
              )),
          const SizedBox(height: 6),
          Text(val,
              style: TextStyle(
                  fontSize: 21, fontWeight: FontWeight.w800, color: accent)),
          const SizedBox(height: 4),
          Text(sub,
              style: const TextStyle(color: Color(0xFF374151), fontSize: 13)),
        ],
      ),
    );
  }

  Widget _breakdownCard(
    BuildContext context,
    String title,
    List<MapEntry<String, String>> rows,
    Color accent,
  ) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFCBD5E1), width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: Color(0xFF111827),
              )),
          const Divider(height: 20),
          if (rows.isEmpty)
            const Text('No data in selected period.',
                style: TextStyle(color: Color(0xFF374151), fontSize: 15))
          else
            ...rows.map(
              (r) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(r.key,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF111827),
                          )),
                    ),
                    Text(r.value,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: accent,
                        )),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
