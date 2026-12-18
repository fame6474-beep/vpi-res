import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../models/models.dart';
import '../services/download_helper.dart';
import '../services/pdf_export_service.dart';
import '../state/pos_store.dart';
import '../widgets/receipt_dialog.dart';

class BillingScreen extends StatefulWidget {
  const BillingScreen({super.key});

  @override
  State<BillingScreen> createState() => _BillingScreenState();
}

class _BillingScreenState extends State<BillingScreen> {
  String _sectionFilter = 'All'; // 'All' | 'bar' | 'restaurant'
  String _paymentFilter =
      'All'; // 'All' | 'Open Tabs' | 'UPI' | 'Cash' | 'Card' | 'Split'
  String _dateRangeFilter = 'All History'; // 'All History' | 'Today' | '7 Days' | 'Month' | 'Custom'
  DateTime? _customDate;
  String _searchQuery = '';
  String? _selectedOrderId;
  bool _refreshing = false;

  bool _matchesDate(DateTime dt) {
    final now = DateTime.now();
    if (_dateRangeFilter == 'Today') {
      return dt.year == now.year && dt.month == now.month && dt.day == now.day;
    }
    if (_dateRangeFilter == '7 Days') {
      final start = DateTime(now.year, now.month, now.day)
          .subtract(const Duration(days: 6));
      return !dt.isBefore(start);
    }
    if (_dateRangeFilter == 'Month') {
      return dt.year == now.year && dt.month == now.month;
    }
    if (_dateRangeFilter == 'Custom' && _customDate != null) {
      return dt.year == _customDate!.year &&
          dt.month == _customDate!.month &&
          dt.day == _customDate!.day;
    }
    return true;
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _customDate ?? DateTime.now(),
      firstDate: DateTime(2024),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (picked != null) {
      setState(() {
        _customDate = picked;
        _dateRangeFilter = 'Custom';
      });
    }
  }

  void _exportHistoryCsv(List<BillOrder> orders) {
    final buf = StringBuffer();
    buf.writeln(
        'Bill No,Date & Time,Section,Table/Room,Status,Payment Mode,Guest,Phone,Staff,Items Summary,Subtotal,Discount,CGST,SGST,Service Charge,Grand Total');
    String esc(String s) => '"${s.replaceAll('"', '""')}"';

    for (final o in orders) {
      final itemSummary = o.items
          .map((i) => '${i['quantity'] ?? 1}x ${i['name'] ?? ''}')
          .join('; ');
      buf.writeln([
        esc(o.id),
        esc(DateFormat('yyyy-MM-dd HH:mm').format(o.createdAt)),
        esc(o.section == 'bar' ? 'Bar' : 'Restaurant'),
        esc(o.tableNumber),
        esc(o.isCancelled ? 'Cancelled' : (o.isOpen ? 'Open Table' : 'Paid')),
        esc(o.paymentMethod),
        esc(o.guestName),
        esc(o.guestPhone),
        esc(o.cashierName),
        esc(itemSummary),
        o.subtotal.toStringAsFixed(2),
        o.discount.toStringAsFixed(2),
        o.cgst.toStringAsFixed(2),
        o.sgst.toStringAsFixed(2),
        o.serviceCharge.toStringAsFixed(2),
        o.total.toStringAsFixed(2),
      ].join(','));
    }

    final bytes = Uint8List.fromList(utf8.encode(buf.toString()));
    final stamp = DateFormat('yyyyMMdd_HHmm').format(DateTime.now());
    downloadBytes(bytes, 'Varkala_Park_Bills_History_$stamp.csv',
        mimeType: 'text/csv');
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Exported ${orders.length} bill(s) to CSV!'),
        backgroundColor: Colors.green[700],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<POSStore>();
    final role = store.currentUser?.role;
    final canBar = role?.canAccessBar ?? true;
    final canRest = role?.canAccessRestaurant ?? true;
    final effectiveSectionFilter = (canBar && canRest)
        ? _sectionFilter
        : (canBar ? 'bar' : 'restaurant');

    final filteredOrders = store.orders.where((o) {
      if (!_matchesDate(o.createdAt)) return false;
      if (effectiveSectionFilter != 'All') {
        final hasBar = o.items.any((i) => store.isBarOrderItem(i, o.section));
        final hasRest = o.items.any((i) => !store.isBarOrderItem(i, o.section));
        final bool match = effectiveSectionFilter == 'bar'
            ? (hasBar || (o.items.isEmpty && o.section == 'bar'))
            : (hasRest || (o.items.isEmpty && o.section == 'restaurant'));
        if (!match) return false;
      }
      if (_paymentFilter != 'All') {
        if (_paymentFilter == 'Open Tabs') {
          if (!o.isOpen) return false;
        } else if (_paymentFilter == 'Cancelled') {
          if (!o.isCancelled) return false;
        } else if (_paymentFilter == 'Room Charge') {
          if (o.isCancelled ||
              (o.paymentMethod != 'Room Charge' &&
                  !o.paymentSplits.containsKey('Room Charge'))) {
            return false;
          }
        } else if (_paymentFilter == 'Split') {
          if (o.isCancelled || !o.paymentMethod.contains('Split')) return false;
        } else if (o.isCancelled || o.paymentMethod != _paymentFilter) {
          return false;
        }
      }
      if (_searchQuery.trim().isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        final matchesId = o.id.toLowerCase().contains(q);
        final matchesTable = o.tableNumber.toLowerCase().contains(q);
        final matchesCashier = o.cashierName.toLowerCase().contains(q);
        final matchesGuest = o.guestName.toLowerCase().contains(q);
        final matchesPhone = o.guestPhone.toLowerCase().contains(q);
        final matchesItem = o.items.any(
          (i) => (i['name']?.toString().toLowerCase() ?? '').contains(q),
        );
        if (!matchesId &&
            !matchesTable &&
            !matchesCashier &&
            !matchesGuest &&
            !matchesPhone &&
            !matchesItem) {
          return false;
        }
      }
      return true;
    }).toList();

    BillOrder? selectedOrder;
    if (filteredOrders.isNotEmpty) {
      selectedOrder = filteredOrders.firstWhere(
        (o) => o.id == _selectedOrderId,
        orElse: () => filteredOrders.first,
      );
    }

    final totalPaidSales = filteredOrders
        .where((o) => o.isPaid)
        .fold(0.0, (sum, o) => sum + (o.total - o.refundedAmount).clamp(0.0, o.total));
    final upiCardTotal = filteredOrders
        .where((o) => o.isPaid)
        .fold(0.0, (sum, o) {
      final netRatio = o.total > 0
          ? ((o.total - o.refundedAmount).clamp(0.0, o.total) / o.total)
          : 1.0;
      if (o.paymentSplits.isNotEmpty) {
        return sum +
            ((o.paymentSplits['UPI'] ?? 0.0) +
                    (o.paymentSplits['Card'] ?? 0.0)) *
                netRatio;
      }
      if (o.paymentMethod.contains('UPI') || o.paymentMethod.contains('Card')) {
        return sum + (o.total * netRatio);
      }
      return sum;
    });
    final openTotal = store.openOrders.fold(0.0, (sum, o) => sum + o.total);

    final screenWidth = MediaQuery.of(context).size.width;
    final isWide = screenWidth >= 960;
    final isNarrow = screenWidth < 600;

    final headerWidget = Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 12,
      children: [
        const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Bills & Receipt History',
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w800,
                color: Color(0xFF111827),
              ),
            ),
            SizedBox(height: 4),
            Text(
              'Every past bill and receipt is permanently saved. Search by Bill No, Table, Guest, or Item.',
              style: TextStyle(color: Color(0xFF374151), fontSize: 15),
            ),
          ],
        ),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: isNarrow ? (screenWidth - 32).clamp(220.0, 380.0) : 290,
              child: TextField(
                onChanged: (v) => setState(() => _searchQuery = v),
                style: const TextStyle(fontSize: 16, color: Color(0xFF111827)),
                decoration: const InputDecoration(
                  hintText: 'Search Bill, Table, Item, Guest...',
                  prefixIcon: Icon(Icons.search, size: 22),
                ),
              ),
            ),
            OutlinedButton.icon(
              onPressed: _refreshing
                  ? null
                  : () async {
                      setState(() => _refreshing = true);
                      await store.refreshBillHistory();
                      if (mounted) setState(() => _refreshing = false);
                    },
              icon: const Icon(Icons.refresh, size: 20),
              label: Text(_refreshing ? 'Loading...' : 'Refresh'),
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFFFC107),
                foregroundColor: const Color(0xFF111827),
              ),
              onPressed: filteredOrders.isEmpty
                  ? null
                  : () => _exportHistoryCsv(filteredOrders),
              icon: const Icon(Icons.table_view, size: 20),
              label: const Text('Export CSV'),
            ),
          ],
        ),
      ],
    );

    final kpiStrip = LayoutBuilder(
      builder: (context, constraints) {
        final cardW = isNarrow
            ? ((constraints.maxWidth - 10) / 2).clamp(140.0, 230.0)
            : 230.0;
        return Wrap(
          spacing: isNarrow ? 10 : 12,
          runSpacing: isNarrow ? 10 : 12,
          children: [
            _kpiCard(
              'Bills Shown',
              '${filteredOrders.length} of ${store.orders.length}',
              Icons.receipt_long,
              const Color(0xFFB45309),
              const Color(0xFFFEF3C7),
              width: cardW,
            ),
            _kpiCard(
              'Paid Sales',
              '₹${totalPaidSales.toStringAsFixed(0)}',
              Icons.payments_outlined,
              const Color(0xFF15803D),
              const Color(0xFFDCFCE7),
              width: cardW,
            ),
            _kpiCard(
              'UPI / Card',
              '₹${upiCardTotal.toStringAsFixed(0)}',
              Icons.qr_code_2,
              const Color(0xFFC62828),
              const Color(0xFFFEE2E2),
              width: cardW,
            ),
            _kpiCard(
              'Unpaid Tables (${store.openOrders.length})',
              '₹${openTotal.toStringAsFixed(0)}',
              Icons.table_restaurant,
              const Color(0xFFC2410C),
              const Color(0xFFFFEDD5),
              width: cardW,
            ),
          ],
        );
      },
    );

    final dateFilterStrip = Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        const Text(
          'Period:',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: Color(0xFF111827),
          ),
        ),
        ...['All History', 'Today', '7 Days', 'Month'].map((range) {
          final sel = _dateRangeFilter == range;
          return ChoiceChip(
            label: Text(range),
            selected: sel,
            showCheckmark: false,
            backgroundColor: Colors.white,
            selectedColor: const Color(0xFFC62828),
            side: BorderSide(
              color: sel ? const Color(0xFFC62828) : const Color(0xFF94A3B8),
              width: 1.5,
            ),
            labelStyle: TextStyle(
              color: sel ? Colors.white : const Color(0xFF111827),
              fontWeight: FontWeight.bold,
              fontSize: 14,
            ),
            onSelected: (_) => setState(() => _dateRangeFilter = range),
          );
        }),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, 40),
            backgroundColor:
                _dateRangeFilter == 'Custom' ? const Color(0xFFFEF3C7) : Colors.white,
            side: BorderSide(
              color: _dateRangeFilter == 'Custom'
                  ? const Color(0xFFB45309)
                  : const Color(0xFF94A3B8),
              width: 1.5,
            ),
          ),
          onPressed: _pickDate,
          icon: const Icon(Icons.calendar_today, size: 17),
          label: Text(
            _dateRangeFilter == 'Custom' && _customDate != null
                ? DateFormat('dd MMM yyyy').format(_customDate!)
                : 'Pick Date',
          ),
        ),
      ],
    );

    final typeFilterStrip = Wrap(
      spacing: 14,
      runSpacing: 10,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (canBar && canRest)
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: SegmentedButton<String>(
              segments: const [
                ButtonSegment(
                    value: 'All',
                    label: Text('All Bills', softWrap: false, maxLines: 1)),
                ButtonSegment(
                  value: 'bar',
                  icon: Icon(Icons.local_bar, size: 18),
                  label: Text('Bar', softWrap: false, maxLines: 1),
                ),
                ButtonSegment(
                  value: 'restaurant',
                  icon: Icon(Icons.restaurant, size: 18),
                  label: Text('Restaurant', softWrap: false, maxLines: 1),
                ),
              ],
              selected: {_sectionFilter},
              onSelectionChanged: (s) =>
                  setState(() => _sectionFilter = s.first),
            ),
          ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            'All',
            'Open Tabs',
            'Room Charge',
            'Cancelled',
            'UPI',
            'Cash',
            'Card',
            'Split'
          ].map((mode) {
            final selected = _paymentFilter == mode;
            return ChoiceChip(
              label: Text(
                mode == 'Open Tabs' ? 'Unpaid Tables' : mode,
              ),
              selected: selected,
              showCheckmark: false,
              backgroundColor: Colors.white,
              selectedColor: const Color(0xFFFFC107),
              side: BorderSide(
                color: selected
                    ? const Color(0xFFB45309)
                    : const Color(0xFF94A3B8),
                width: 1.5,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              labelStyle: TextStyle(
                color: const Color(0xFF111827),
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                fontSize: 14,
              ),
              onSelected: (_) => setState(() => _paymentFilter = mode),
            );
          }).toList(),
        ),
      ],
    );

    if (!isWide) {
      return SingleChildScrollView(
        padding: EdgeInsets.all(isNarrow ? 14 : 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            headerWidget,
            const SizedBox(height: 12),
            kpiStrip,
            const SizedBox(height: 12),
            dateFilterStrip,
            const SizedBox(height: 10),
            typeFilterStrip,
            const SizedBox(height: 14),
            if (filteredOrders.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 32),
                child: Center(
                  child: Text(
                    store.orders.isEmpty
                        ? 'No bills yet. Create an order in Bar Drinks or Food Menu.'
                        : 'No bills match your selected date, search, or filter.',
                    style: const TextStyle(
                      color: Color(0xFF374151),
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            else
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: filteredOrders.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final order = filteredOrders[index];
                  return _BillCard(
                    order: order,
                    isSelected: false,
                    onSelect: () => ReceiptPreviewDialog.show(context, order),
                  );
                },
              ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          headerWidget,
          const SizedBox(height: 14),
          kpiStrip,
          const SizedBox(height: 14),
          dateFilterStrip,
          const SizedBox(height: 10),
          typeFilterStrip,
          const SizedBox(height: 14),
          Expanded(
            child: filteredOrders.isEmpty
                ? Center(
                    child: Text(
                      store.orders.isEmpty
                          ? 'No bills yet. Create an order in Bar Drinks or Food Menu.'
                          : 'No bills match your selected date, search, or filter.',
                      style: const TextStyle(
                        color: Color(0xFF374151),
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 5,
                        child: ListView.separated(
                          itemCount: filteredOrders.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 10),
                          itemBuilder: (context, index) {
                            final order = filteredOrders[index];
                            return _BillCard(
                              order: order,
                              isSelected: selectedOrder?.id == order.id,
                              onSelect: () =>
                                  setState(() => _selectedOrderId = order.id),
                            );
                          },
                        ),
                      ),
                      const SizedBox(width: 20),
                      if (selectedOrder != null)
                        Expanded(
                          flex: 4,
                          child: _ReceiptInspectorPane(
                            order: selectedOrder,
                          ),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _kpiCard(
      String title, String value, IconData icon, Color accent, Color bg,
      {double width = 230}) {
    return Container(
      width: width,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFCBD5E1), width: 1.5),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: accent, size: 24),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: Color(0xFF374151),
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF111827),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BillCard extends StatelessWidget {
  final BillOrder order;
  final bool isSelected;
  final VoidCallback onSelect;

  const _BillCard({
    required this.order,
    required this.isSelected,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final store = context.read<POSStore>();
    final hasBarItem = order.items.any((i) => store.isBarOrderItem(i, order.section));
    final hasRestItem = order.items.any((i) => !store.isBarOrderItem(i, order.section));
    final isBar = order.items.isNotEmpty
        ? (hasBarItem && !hasRestItem || (hasBarItem && order.section == 'bar'))
        : order.section == 'bar';
    final accent =
        isBar ? const Color(0xFFB45309) : const Color(0xFFC62828);
    final badgeBg =
        isBar ? const Color(0xFFFEF3C7) : const Color(0xFFFEE2E2);
    final dateStr = DateFormat('dd MMM yyyy, hh:mm a').format(order.createdAt);
    final itemCount = order.items.fold<int>(
        0, (sum, i) => sum + ((i['quantity'] as num?)?.toInt() ?? 1));

    return InkWell(
      onTap: onSelect,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFFFFFBEB) : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color:
                isSelected ? const Color(0xFFC62828) : const Color(0xFFCBD5E1),
            width: isSelected ? 2.2 : 1.5,
          ),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: badgeBg,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                isBar ? Icons.local_bar : Icons.restaurant,
                color: accent,
                size: 24,
              ),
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
                      Text(
                        order.id,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF111827),
                        ),
                      ),
                      if (order.venueName.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: const Color(0xFF94A3B8)),
                          ),
                          child: Text(
                            order.venueName,
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF334155),
                            ),
                          ),
                        ),
                      Builder(
                        builder: (context) {
                          final store = context.read<POSStore>();
                          final hasB = order.items.any(
                              (i) => store.isBarOrderItem(i, order.section));
                          final hasR = order.items.any(
                              (i) => !store.isBarOrderItem(i, order.section));
                          if (!(hasB && hasR)) return const SizedBox.shrink();
                          return Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 3),
                            decoration: BoxDecoration(
                              color: const Color(0xFFEDE9FE),
                              borderRadius: BorderRadius.circular(6),
                              border:
                                  Border.all(color: const Color(0xFF7C3AED)),
                            ),
                            child: const Text(
                              'BAR+REST',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF5B21B6),
                              ),
                            ),
                          );
                        },
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 9, vertical: 3),
                        decoration: BoxDecoration(
                          color: badgeBg,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: accent),
                        ),
                        child: Text(
                          order.tableNumber,
                          style: TextStyle(
                            color: accent,
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 9, vertical: 3),
                        decoration: BoxDecoration(
                          color: order.isCancelled
                              ? const Color(0xFFFEE2E2)
                              : (order.isOpen
                                  ? const Color(0xFFFFEDD5)
                                  : const Color(0xFFDCFCE7)),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: order.isCancelled
                                ? const Color(0xFFC62828)
                                : (order.isOpen
                                    ? const Color(0xFFC2410C)
                                    : const Color(0xFF15803D)),
                          ),
                        ),
                        child: Text(
                          order.isCancelled
                              ? 'CANCELLED'
                              : (order.isOpen ? 'UNPAID TABLE' : order.paymentMethod),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: order.isCancelled
                                ? const Color(0xFFB91C1C)
                                : (order.isOpen
                                    ? const Color(0xFFC2410C)
                                    : const Color(0xFF15803D)),
                          ),
                        ),
                      ),
                      if (order.refundedAmount > 0.001)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEE2E2),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: const Color(0xFFDC2626)),
                          ),
                          child: Text(
                            order.refundedAmount >= order.total - 0.01
                                ? 'REFUNDED'
                                : 'REFUND -₹${order.refundedAmount.toStringAsFixed(0)}',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFFB91C1C),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    order.isCancelled
                        ? '$itemCount item(s) • Cancelled${order.cancelledBy.isNotEmpty ? ' by ${order.cancelledBy}' : ''}${order.cancelReason.isNotEmpty ? ' (${order.cancelReason})' : ''} • $dateStr'
                        : '$itemCount item(s)${order.guestName.isNotEmpty ? ' • ${order.guestName}' : ''} • Staff: ${order.cashierName} • $dateStr',
                    style: const TextStyle(
                      color: Color(0xFF374151),
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  order.refundedAmount > 0.001
                      ? '₹${(order.total - order.refundedAmount).clamp(0.0, order.total).toStringAsFixed(2)}'
                      : '₹${order.total.toStringAsFixed(2)}',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    decoration: (order.isCancelled ||
                            order.refundedAmount >= order.total - 0.01)
                        ? TextDecoration.lineThrough
                        : null,
                    color: order.isCancelled ? const Color(0xFF94A3B8) : accent,
                  ),
                ),
                Text(
                  order.refundedAmount > 0.001
                      ? 'Orig ₹${order.total.toStringAsFixed(0)} • Ref ₹${order.refundedAmount.toStringAsFixed(0)}'
                      : 'GST ₹${(order.cgst + order.sgst).toStringAsFixed(2)}',
                  style: const TextStyle(
                    color: Color(0xFF374151),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                InkWell(
                  onTap: () {
                    final store = context.read<POSStore>();
                    PdfExportService.printReceipt(
                      order,
                      profile: store.storeProfile,
                    );
                  },
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFF64748B)),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.print, size: 14, color: Color(0xFF1E293B)),
                        SizedBox(width: 4),
                        Text(
                          'Print',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF1E293B),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ReceiptInspectorPane extends StatelessWidget {
  final BillOrder order;

  const _ReceiptInspectorPane({required this.order});

  void _confirmDelete(BuildContext context, POSStore store) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete Bill ${order.id}?'),
        content: Text(
          'Are you sure you want to permanently remove bill ${order.id} (₹${order.total.toStringAsFixed(2)}) from history?',
          style: const TextStyle(fontSize: 16),
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Keep Bill'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFC62828),
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              Navigator.pop(ctx);
              store.deleteBill(order.id);
            },
            child: const Text('Yes, Delete'),
          ),
        ],
      ),
    );
  }

  Future<void> _openSettleDialog(BuildContext context, POSStore store) async {
    final canRoomCharge = store.storeProfile.roomChargeEnabled &&
        order.roomNumber.trim().isNotEmpty;
    String mode = canRoomCharge ? 'Room Charge' : 'UPI';
    final cashCtrl =
        TextEditingController(text: order.total.toStringAsFixed(0));
    final sCashCtrl = TextEditingController(text: '0');
    final sUpiCtrl =
        TextEditingController(text: order.total.toStringAsFixed(0));
    final sCardCtrl = TextEditingController(text: '0');

    try {
      await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) {
          final cashRec =
              double.tryParse(cashCtrl.text.trim()) ?? order.total;
          final changeDue =
              (cashRec - order.total).clamp(0.0, 999999.0);
          final sc = double.tryParse(sCashCtrl.text.trim()) ?? 0.0;
          final su = double.tryParse(sUpiCtrl.text.trim()) ?? 0.0;
          final sk = double.tryParse(sCardCtrl.text.trim()) ?? 0.0;
          final splitRem = order.total - (sc + su + sk);

          return AlertDialog(
            title: Text('Collect Payment • ${order.tableNumber}'),
            content: SizedBox(
              width: 390,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Total to Pay: ₹${order.total.toStringAsFixed(2)}',
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFFC62828),
                    ),
                  ),
                  const SizedBox(height: 14),
                  SegmentedButton<String>(
                    segments: [
                      const ButtonSegment(value: 'UPI', label: Text('UPI')),
                      const ButtonSegment(value: 'Cash', label: Text('Cash')),
                      const ButtonSegment(value: 'Card', label: Text('Card')),
                      const ButtonSegment(value: 'Split', label: Text('Split')),
                      if (canRoomCharge)
                        const ButtonSegment(
                            value: 'Room Charge', label: Text('Room')),
                    ],
                    selected: {mode},
                    onSelectionChanged: (s) => setState(() => mode = s.first),
                  ),
                  if (mode == 'Cash') ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: cashCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Cash Received (₹)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Change Due: ₹${changeDue.toStringAsFixed(2)}',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF15803D),
                      ),
                    ),
                  ],
                  if (mode == 'Split') ...[
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: sCashCtrl,
                            keyboardType:
                                const TextInputType.numberWithOptions(
                                    decimal: true),
                            onChanged: (_) => setState(() {}),
                            decoration: const InputDecoration(
                                labelText: 'Cash ₹',
                                isDense: true,
                                border: OutlineInputBorder()),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: sUpiCtrl,
                            keyboardType:
                                const TextInputType.numberWithOptions(
                                    decimal: true),
                            onChanged: (_) => setState(() {}),
                            decoration: const InputDecoration(
                                labelText: 'UPI ₹',
                                isDense: true,
                                border: OutlineInputBorder()),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: sCardCtrl,
                            keyboardType:
                                const TextInputType.numberWithOptions(
                                    decimal: true),
                            onChanged: (_) => setState(() {}),
                            decoration: const InputDecoration(
                                labelText: 'Card ₹',
                                isDense: true,
                                border: OutlineInputBorder()),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Remaining: ₹${splitRem.toStringAsFixed(2)}',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: splitRem.abs() <= 0.05
                            ? const Color(0xFF15803D)
                            : const Color(0xFFC62828),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              OutlinedButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF15803D),
                  foregroundColor: Colors.white,
                ),
                onPressed: (mode == 'Split' && splitRem.abs() > 0.05)
                    ? null
                    : () async {
                        Navigator.pop(ctx);
                        final settled = await store.settleOpenOrder(
                          order.id,
                          paymentMethod:
                              mode == 'Split' ? 'Split (Custom)' : mode,
                          splitSummary: mode == 'Split'
                              ? 'Cash ₹${sc.toStringAsFixed(0)}, UPI ₹${su.toStringAsFixed(0)}, Card ₹${sk.toStringAsFixed(0)}'
                              : 'Full Bill',
                          cashTendered: mode == 'Cash' ? cashRec : 0.0,
                          changeDue: mode == 'Cash' ? changeDue : 0.0,
                          paymentSplits: mode == 'Split'
                              ? {
                                  if (sc > 0) 'Cash': sc,
                                  if (su > 0) 'UPI': su,
                                  if (sk > 0) 'Card': sk,
                                }
                              : const {},
                        );
                        if (context.mounted && settled != null) {
                          ReceiptPreviewDialog.show(context, settled);
                        } else if (context.mounted &&
                            store.lastSyncError != null) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(store.lastSyncError!),
                              backgroundColor: const Color(0xFFC62828),
                            ),
                          );
                        }
                      },
                child: const Text('Paid & Print Receipt'),
              ),
            ],
          );
        },
      ),
    );
    } finally {
      cashCtrl.dispose();
      sCashCtrl.dispose();
      sUpiCtrl.dispose();
      sCardCtrl.dispose();
    }
  }

  void _openFixPaymentDialog(BuildContext context, POSStore store) {
    String mode = order.paymentMethod.startsWith('Split')
        ? 'UPI'
        : (['UPI', 'Cash', 'Card'].contains(order.paymentMethod)
            ? order.paymentMethod
            : 'UPI');
    final reasonCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text('Correct Payment Mode • ${order.id}'),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'UPI', label: Text('UPI')),
                    ButtonSegment(value: 'Cash', label: Text('Cash')),
                    ButtonSegment(value: 'Card', label: Text('Card')),
                  ],
                  selected: {mode},
                  onSelectionChanged: (s) => setDlg(() => mode = s.first),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: reasonCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Correction Reason (Optional)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            OutlinedButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () async {
                Navigator.pop(ctx);
                await store.correctPaymentMethod(
                  orderId: order.id,
                  newPaymentMethod: mode,
                  reason: reasonCtrl.text.trim(),
                );
              },
              child: const Text('Update Payment Mode'),
            ),
          ],
        ),
      ),
    );
  }

  void _openRefundDialog(BuildContext context, POSStore store) {
    final refundable = (order.total - order.refundedAmount).clamp(0.0, order.total);
    final amtCtrl =
        TextEditingController(text: refundable.toStringAsFixed(0));
    final reasonCtrl = TextEditingController();
    String? errMsg;
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text('Refund / Partial Return • ${order.id}'),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Max Refundable: ₹${refundable.toStringAsFixed(2)}',
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 10),
                TextField(
                  controller: amtCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Refund Amount (₹)',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (_) {
                    if (errMsg != null) setDlg(() => errMsg = null);
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: reasonCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Reason (Required)',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (_) {
                    if (errMsg != null) setDlg(() => errMsg = null);
                  },
                ),
                if (errMsg != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    errMsg!,
                    style: const TextStyle(
                        color: Color(0xFFC62828),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            OutlinedButton(
                onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFC62828),
                  foregroundColor: Colors.white),
              onPressed: () async {
                final amt = double.tryParse(amtCtrl.text.trim()) ?? 0.0;
                if (amt <= 0) {
                  setDlg(() => errMsg = 'Enter a valid refund amount greater than ₹0.');
                  return;
                }
                if (amt > refundable + 0.01) {
                  setDlg(() => errMsg =
                      'Refund amount cannot exceed ₹${refundable.toStringAsFixed(2)}.');
                  return;
                }
                if (reasonCtrl.text.trim().isEmpty) {
                  setDlg(() => errMsg = 'Please enter a refund reason.');
                  return;
                }
                Navigator.pop(ctx);
                await store.issueRefund(
                  orderId: order.id,
                  amount: amt,
                  reason: reasonCtrl.text.trim(),
                );
              },
              child: const Text('Issue Refund'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<POSStore>();
    final canDelete = store.currentUser?.role.canViewAnalytics ?? false;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFCBD5E1), width: 1.5),
      ),
      child: Column(
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Bill ${order.id}',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF111827),
                    ),
                  ),
                  if (order.isCancelled) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEE2E2),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: const Color(0xFFC62828)),
                      ),
                      child: const Text(
                        'CANCELLED',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFFB91C1C),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (order.isOpen) ...[
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 38),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      onPressed: () {
                        store.setActiveSection(order.section);
                        store.setTable(order.tableNumber);
                        store.setNavKey(order.section == 'bar' ? 'bar' : 'restaurant');
                      },
                      icon: const Icon(Icons.add_shopping_cart, size: 17),
                      label: const Text('+ Add Items', style: TextStyle(fontSize: 12.5)),
                    ),
                    if (store.currentUser?.role.canSettleBills ?? true)
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF15803D),
                          foregroundColor: Colors.white,
                          minimumSize: const Size(0, 38),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                        ),
                        onPressed: () => _openSettleDialog(context, store),
                        icon: const Icon(Icons.check_circle_outline, size: 18),
                        label: const Text('Collect Payment', style: TextStyle(fontSize: 12.5)),
                      ),
                  ],
                  if (!order.isOpen && !order.isCancelled) ...[
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 38),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      onPressed: () => _openFixPaymentDialog(context, store),
                      child: const Text('Fix Pay',
                          style: TextStyle(fontSize: 12.5)),
                    ),
                    if (store.storeProfile.refundsEnabled)
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFB45309),
                          side: const BorderSide(color: Color(0xFFB45309)),
                          minimumSize: const Size(0, 38),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                        onPressed: () => _openRefundDialog(context, store),
                        child: const Text('Refund',
                            style: TextStyle(fontSize: 12.5)),
                      ),
                  ],
                  if (!order.isCancelled && store.storeProfile.refundsEnabled)
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFC62828),
                        side: const BorderSide(color: Color(0xFFC62828), width: 1.5),
                        minimumSize: const Size(0, 38),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      onPressed: () => ReceiptPreviewDialog.confirmCancelBill(
                        context,
                        store,
                        order,
                      ),
                      icon: const Icon(Icons.block, size: 16),
                      label: const Text('Cancel Bill', style: TextStyle(fontSize: 12.5)),
                    ),
                  if (canDelete)
                    IconButton(
                      tooltip: 'Delete Bill Permanently',
                      icon: const Icon(Icons.delete_outline,
                          color: Color(0xFFC62828), size: 22),
                      onPressed: () => _confirmDelete(context, store),
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFFF3F4F6),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFCBD5E1)),
              ),
              child: SingleChildScrollView(
                child: ThermalReceiptPaper(
                  order: order,
                  profile: store.storeProfile,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              if (store.storeProfile.receiptSharingEnabled) ...[
                IconButton(
                  tooltip: 'Email Receipt',
                  onPressed: () => ReceiptPreviewDialog.showShareDialog(
                    context,
                    order,
                    profile: store.storeProfile,
                    isSms: false,
                  ),
                  icon: const Icon(Icons.email_outlined, size: 22),
                ),
                IconButton(
                  tooltip: 'SMS Receipt',
                  onPressed: () => ReceiptPreviewDialog.showShareDialog(
                    context,
                    order,
                    profile: store.storeProfile,
                    isSms: true,
                  ),
                  icon: const Icon(Icons.sms_outlined, size: 22),
                ),
                const SizedBox(width: 4),
              ],
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFC62828),
                  foregroundColor: Colors.white,
                  minimumSize: const Size(0, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                ),
                onPressed: () async {
                  await store.incrementReprintCount(order.id);
                  await PdfExportService.printReceipt(
                    order,
                    profile: store.storeProfile,
                  );
                },
                icon: const Icon(Icons.print, size: 18),
                label: Text(
                  order.reprintCount > 0
                      ? 'Reprint (${order.reprintCount})'
                      : 'Print',
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFFFC107),
                    foregroundColor: const Color(0xFF111827),
                    minimumSize: const Size(0, 48),
                  ),
                  onPressed: () async {
                    await PdfExportService.downloadReceiptPdf(
                      order,
                      profile: store.storeProfile,
                    );
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Saved PDF Receipt ${order.id}'),
                          backgroundColor: Colors.green[700],
                        ),
                      );
                    }
                  },
                  icon: const Icon(Icons.download, size: 18),
                  label: const Text(
                    'Save PDF',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
