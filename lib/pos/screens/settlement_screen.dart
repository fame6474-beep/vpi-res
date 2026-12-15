import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../models/models.dart';
import '../services/pdf_export_service.dart';
import '../state/pos_store.dart';

class SettlementScreen extends StatefulWidget {
  final String? sectionFilter;
  final ValueChanged<String>? onSectionChanged;
  final String? rangeFilter;
  final ValueChanged<String>? onRangeChanged;

  const SettlementScreen({
    super.key,
    this.sectionFilter,
    this.onSectionChanged,
    this.rangeFilter,
    this.onRangeChanged,
  });

  static Future<void> showShiftDrawerDialog(
    BuildContext context, {
    String initialSectionFilter = 'all',
  }) {
    String dialogFilter = initialSectionFilter;
    return showDialog(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setDlg) => Dialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          child: SizedBox(
            width: 680,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const Text(
                          'Drawer Scope:',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF334155),
                          ),
                        ),
                        SegmentedButton<String>(
                          segments: const [
                            ButtonSegment(value: 'all', label: Text('Combined POS')),
                            ButtonSegment(value: 'bar', label: Text('Bar Only')),
                            ButtonSegment(
                                value: 'restaurant',
                                label: Text('Restaurant Only')),
                          ],
                          selected: {dialogFilter},
                          onSelectionChanged: (v) =>
                              setDlg(() => dialogFilter = v.first),
                        ),
                      ],
                    ),
                  ),
                  ShiftCashDrawerPanel(sectionFilter: dialogFilter),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  State<SettlementScreen> createState() => _SettlementScreenState();
}

class _SettlementScreenState extends State<SettlementScreen>
    with AutomaticKeepAliveClientMixin {
  String _sectionFilter = 'all'; // 'all' | 'bar' | 'restaurant'
  String _rangeFilter = 'Today'; // 'Today' | '7 Days' | 'Month' | 'All Time'

  String get _effectiveSection => widget.sectionFilter ?? _sectionFilter;
  String get _effectiveRange => widget.rangeFilter ?? _rangeFilter;

  void _setSection(String val) {
    if (widget.onSectionChanged != null) {
      widget.onSectionChanged!(val);
    } else {
      setState(() => _sectionFilter = val);
    }
  }

  void _setRange(String val) {
    if (widget.onRangeChanged != null) {
      widget.onRangeChanged!(val);
    } else {
      setState(() => _rangeFilter = val);
    }
  }

  @override
  bool get wantKeepAlive => true;

  Future<void> _openAddExpenseDialog(BuildContext context, POSStore store) async {
    final voucherCtrl = TextEditingController(
        text: 'V No ${1336 + store.expenses.length}');
    final titleCtrl = TextEditingController();
    final amtCtrl = TextEditingController();

    try {
      await showDialog(
        context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Cash Expense Voucher'),
        content: SizedBox(
          width: 340,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: voucherCtrl,
                decoration: const InputDecoration(labelText: 'Voucher No'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: titleCtrl,
                decoration: const InputDecoration(labelText: 'Description'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: amtCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Amount (₹)'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () {
              final amt = double.tryParse(amtCtrl.text) ?? 0;
              if (titleCtrl.text.trim().isEmpty || amt <= 0) return;
              store.addExpense(
                DailyExpenseItem(
                  title: titleCtrl.text.trim(),
                  voucherNo: voucherCtrl.text.trim(),
                  amount: amt,
                ),
              );
              Navigator.pop(ctx);
            },
            child: const Text('Add Voucher'),
          ),
        ],
      ),
    );
    } finally {
      voucherCtrl.dispose();
      titleCtrl.dispose();
      amtCtrl.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final store = context.watch<POSStore>();
    final s = store.settlementFor(
      range: _effectiveRange,
      sectionFilter: _effectiveSection,
    );
    const barDarkGold = Color(0xFFB45309);
    const barGold = Color(0xFFFFC107);
    const restRed = Color(0xFFC62828);
    const darkGreen = Color(0xFF15803D);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 16,
            runSpacing: 12,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Daily Cash & Day-End Accounts',
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF111827),
                    ),
                  ),
                  Text(
                    '${store.storeProfile.hotelName} • ${DateFormat('dd MMMM yyyy').format(s.date)}',
                    style: const TextStyle(
                      color: Color(0xFF374151),
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: barGold,
                  foregroundColor: const Color(0xFF111827),
                  minimumSize: const Size(0, 50),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                ),
                icon: const Icon(Icons.picture_as_pdf),
                label: const Text('Download / Print PDF Sheet',
                    style:
                        TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                onPressed: () async {
                  try {
                    await PdfExportService.printOrDownloadPdf(s);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                              'Day-End Settlement PDF downloaded successfully!'),
                          backgroundColor: Colors.green,
                        ),
                      );
                    }
                  } catch (e) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Error generating PDF: $e')),
                      );
                    }
                  }
                },
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'all', label: Text('Combined POS')),
                  ButtonSegment(value: 'bar', label: Text('Bar Only')),
                  ButtonSegment(value: 'restaurant', label: Text('Restaurant Only')),
                ],
                selected: {_effectiveSection},
                onSelectionChanged: (v) => _setSection(v.first),
              ),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'Today', label: Text('Today')),
                  ButtonSegment(value: '7 Days', label: Text('7 Days')),
                  ButtonSegment(value: 'Month', label: Text('Month')),
                  ButtonSegment(value: 'All Time', label: Text('All')),
                ],
                selected: {_effectiveRange},
                onSelectionChanged: (v) => _setRange(v.first),
              ),
            ],
          ),
          const SizedBox(height: 16),

          ShiftCashDrawerPanel(sectionFilter: _effectiveSection),
          const SizedBox(height: 20),

          // Overview Cards
          Wrap(
            spacing: 16,
            runSpacing: 16,
            children: [
              _StatTile(
                title: 'Opening Cash Balance',
                value: '₹${s.openingBalance.toStringAsFixed(2)}',
                color: const Color(0xFF334155),
                icon: Icons.account_balance_wallet,
              ),
              _StatTile(
                title: 'Bar Liquor Sales',
                value: '₹${s.imflSales.toStringAsFixed(2)}',
                color: barDarkGold,
                icon: Icons.local_bar,
              ),
              _StatTile(
                title: 'Restaurant Food Sales',
                value: '₹${s.foodSales.toStringAsFixed(2)}',
                color: restRed,
                icon: Icons.restaurant,
              ),
              _StatTile(
                title: 'Soda & Soft Drinks',
                value: '₹${s.sodaSoftDrinksSales.toStringAsFixed(2)}',
                color: const Color(0xFFB45309),
                icon: Icons.local_drink,
              ),
              _StatTile(
                title: 'Nuts & Bar Snacks',
                value: '₹${s.nutsSales.toStringAsFixed(2)}',
                color: const Color(0xFFC2410C),
                icon: Icons.fastfood,
              ),
              _StatTile(
                title: 'Advance Room Rent',
                value: '₹${s.advanceRoomRent.toStringAsFixed(2)}',
                color: restRed,
                icon: Icons.hotel,
              ),
            ],
          ),

          const SizedBox(height: 24),

          // Main Comparison Grid
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Left Panel: Collections & Deductions
              Expanded(
                flex: 3,
                child: Container(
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
                      const Row(
                        children: [
                          Icon(Icons.payments, color: darkGreen, size: 24),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Daily Sales & Digital Payments',
                              style: TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF111827),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const Divider(height: 24),
                      _ledgerRow('Bar Liquor Sales (IMFL)', s.imflSales,
                          isCredit: true),
                      _ledgerRow('Food Sales (Kitchen)', s.foodSales,
                          isCredit: true),
                      _ledgerRow('Soda & Soft Drinks', s.sodaSoftDrinksSales,
                          isCredit: true),
                      _ledgerRow('Nuts & Bar Snacks', s.nutsSales,
                          isCredit: true),
                      _ledgerRow('Advance Room Rent', s.advanceRoomRent,
                          isCredit: true),
                      const Divider(height: 20),
                      _ledgerRow('Total Sales Revenue', s.totalRevenue,
                          isBold: true),
                      const SizedBox(height: 16),
                      const Text(
                        'Subtract Digital / Non-Cash Payments:',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                          color: barDarkGold,
                        ),
                      ),
                      const SizedBox(height: 8),
                      _ledgerRow('GPay / UPI Received', -s.gpayReceived),
                      _ledgerRow('Card Payment Received', -s.cardReceived),
                      _ledgerRow(
                          'Room Charge (Hotel Folio)', -s.roomChargeReceived),
                      _ledgerRow('PinLab POS Machine', -s.pinLabReceived),
                      _ledgerRow(
                          'Complimentary / Staff (NC)', -s.complimentaryNC),
                      const Divider(height: 20),
                      _ledgerRow(
                        'Cash Received in Drawer',
                        s.netCashCollected,
                        isBold: true,
                        highlightColor: darkGreen,
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(width: 20),

              // Right Panel: Operational Expenses Ledger
              Expanded(
                flex: 4,
                child: Container(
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
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.receipt, color: restRed, size: 24),
                              SizedBox(width: 8),
                              Text(
                                'Daily Cash Expenses',
                                style: TextStyle(
                                  fontSize: 19,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF111827),
                                ),
                              ),
                            ],
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFFFEE2E2),
                                  foregroundColor: restRed,
                                  minimumSize: const Size(0, 42),
                                ),
                                onPressed: () =>
                                    _openAddExpenseDialog(context, store),
                                icon: const Icon(Icons.add, size: 18),
                                label: const Text('Add Expense'),
                              ),
                              const SizedBox(width: 12),
                              Text(
                                'Total: ₹${s.totalExpenses.toStringAsFixed(2)}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 16,
                                  color: restRed,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const Divider(height: 24),
                      ListView.separated(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: s.expenses.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final e = s.expenses[index];
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF1F5F9),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                        color: const Color(0xFFCBD5E1)),
                                  ),
                                  child: Text(
                                    e.voucherNo,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFF374151),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    e.title,
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF111827),
                                    ),
                                  ),
                                ),
                                Text(
                                  '₹${e.amount.toStringAsFixed(2)}',
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF111827),
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.delete_outline,
                                      size: 20, color: restRed),
                                  onPressed: () => store.deleteExpense(index),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                      const Divider(height: 28),
                      // Final Reconciliation
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF3C7),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: barDarkGold, width: 1.8),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Final Cash in Register',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 18,
                                      color: Color(0xFF111827),
                                    ),
                                  ),
                                  Text(
                                    'Opening Cash + Cash Received - Expenses',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: Color(0xFF374151),
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              '₹${s.closingBalance.toStringAsFixed(2)}',
                              style: const TextStyle(
                                fontSize: 26,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF92400E),
                              ),
                            ),
                          ],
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
    );
  }

  Widget _ledgerRow(String label, double amount,
      {bool isCredit = false, bool isBold = false, Color? highlightColor}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: isBold ? 16 : 15,
                fontWeight: isBold ? FontWeight.w800 : FontWeight.w600,
                color: const Color(0xFF111827),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '${amount >= 0 ? '₹' : '-₹'}${amount.abs().toStringAsFixed(2)}',
            style: TextStyle(
              fontSize: isBold ? 18 : 15,
              fontWeight: isBold ? FontWeight.w800 : FontWeight.w700,
              color: highlightColor ??
                  (isCredit
                      ? const Color(0xFF15803D)
                      : (amount < 0
                          ? const Color(0xFFC62828)
                          : const Color(0xFF111827))),
            ),
          ),
        ],
      ),
    );
  }
}

class ShiftCashDrawerPanel extends StatelessWidget {
  final String sectionFilter;

  const ShiftCashDrawerPanel({super.key, this.sectionFilter = 'all'});

  Future<void> _openShiftDialog(BuildContext context, POSStore store) async {
    final floatCtrl = TextEditingController(text: '2000');
    final noteCtrl = TextEditingController();
    try {
      await showDialog(
        context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Open Shift Cash Drawer'),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: floatCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Opening Cash Float (₹)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: noteCtrl,
                decoration: const InputDecoration(
                  labelText: 'Shift Note (e.g. Morning / Evening Bar)',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          OutlinedButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF15803D),
                foregroundColor: Colors.white),
            onPressed: () async {
              final amt = double.tryParse(floatCtrl.text.trim()) ?? 0.0;
              final shiftNotes = noteCtrl.text.trim();
              Navigator.pop(ctx);
              await store.openShift(amt, notes: shiftNotes);
            },
            child: const Text('Open Shift Drawer'),
          ),
        ],
      ),
    );
    } finally {
      floatCtrl.dispose();
      noteCtrl.dispose();
    }
  }

  Future<void> _openCashDropDialog(BuildContext context, POSStore store) async {
    final amtCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    bool isPayout = true;
    try {
      await showDialog(
        context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Cash Drop / Petty Cash Payout'),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: true, label: Text('Cash Drop / Out')),
                    ButtonSegment(value: false, label: Text('Cash Top-Up (+)')),
                  ],
                  selected: {isPayout},
                  onSelectionChanged: (s) => setDlg(() => isPayout = s.first),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: amtCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Amount (₹)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: noteCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Reason / Safe Drop Note (Required)',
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
                final amt = double.tryParse(amtCtrl.text.trim()) ?? 0.0;
                final dropNote = noteCtrl.text.trim();
                if (amt <= 0 || dropNote.isEmpty) return;
                Navigator.pop(ctx);
                await store.recordShiftCashDrop(amt, dropNote,
                    isPayout: isPayout);
              },
              child: const Text('Record Drop'),
            ),
          ],
        ),
      ),
    );
    } finally {
      amtCtrl.dispose();
      noteCtrl.dispose();
    }
  }

  Future<void> _openBlindCloseDialog(BuildContext context, POSStore store) async {
    final countCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    try {
      await showDialog(
        context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Blind Close Shift & Cash Count'),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Enter the exact physical cash counted in the register. Expected cash & variance are revealed in the Z-Report after closing.',
                style: TextStyle(fontSize: 13.5, color: Color(0xFF475569)),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: countCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Counted Physical Cash in Drawer (₹)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: notesCtrl,
                decoration: const InputDecoration(
                  labelText: 'Handover Remarks (Optional)',
                  border: OutlineInputBorder(),
                ),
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
                foregroundColor: Colors.white),
            onPressed: () async {
              final counted = double.tryParse(countCtrl.text.trim());
              if (counted == null || counted < 0) return;
              final closeNotes = notesCtrl.text.trim();
              Navigator.pop(ctx);
              final closed = await store.closeShiftBlind(counted,
                  notes: closeNotes);
              if (context.mounted && closed != null) {
                showDialog(
                  context: context,
                  builder: (zCtx) => AlertDialog(
                    title: Text('Shift Closed • ${closed.id}'),
                    content: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Opening Float: ₹${closed.openingFloat.toStringAsFixed(2)}'),
                        Text('Cash Sales: ₹${closed.cashSales.toStringAsFixed(2)}'),
                        Text('UPI / Card / Room: ₹${(closed.upiSales + closed.cardSales + closed.roomChargeSales).toStringAsFixed(2)}'),
                        Text('Cash Drops: -₹${closed.cashDrops.toStringAsFixed(2)}'),
                        const Divider(),
                        Text(
                          'Expected Cash: ₹${closed.expectedCash.toStringAsFixed(2)}',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        Text(
                          'Counted Cash: ₹${closed.countedCash.toStringAsFixed(2)}',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Variance: ${closed.variance >= 0 ? '+' : '-'}₹${closed.variance.abs().toStringAsFixed(2)}',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: closed.variance.abs() < 1
                                ? const Color(0xFF15803D)
                                : const Color(0xFFC62828),
                          ),
                        ),
                      ],
                    ),
                    actions: [
                      OutlinedButton(
                          onPressed: () => Navigator.pop(zCtx),
                          child: const Text('Close')),
                      ElevatedButton.icon(
                        onPressed: () => PdfExportService.downloadShiftZReportPdf(
                          closed,
                          profile: store.storeProfile,
                        ),
                        icon: const Icon(Icons.picture_as_pdf, size: 18),
                        label: const Text('Download Z-Report PDF'),
                      ),
                    ],
                  ),
                );
              }
            },
            child: const Text('Submit Count & Close Shift'),
          ),
        ],
      ),
    );
    } finally {
      countCtrl.dispose();
      notesCtrl.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<POSStore>();
    final active = store.activeShift;
    final closedList = store.closedShifts;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: active != null
              ? const Color(0xFF15803D)
              : const Color(0xFFCBD5E1),
          width: active != null ? 1.8 : 1.5,
        ),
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
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.point_of_sale,
                    color: active != null
                        ? const Color(0xFF15803D)
                        : const Color(0xFF334155),
                    size: 26,
                  ),
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        active != null
                            ? 'Cash Drawer OPEN (${active.id})'
                            : 'Shift Cash Drawer (Closed)',
                        style: const TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF111827),
                        ),
                      ),
                      Text(
                        active != null
                            ? 'Opened by ${active.openedBy} at ${DateFormat('hh:mm a').format(active.openedAt)} • Float ₹${NumberFormat('#,##0', 'en_IN').format(active.openingFloat.round())}'
                            : 'Open a shift drawer with opening cash float before taking cash orders.',
                        style: const TextStyle(
                            fontSize: 13.5, color: Color(0xFF475569)),
                      ),
                    ],
                  ),
                ],
              ),
              if (active == null)
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF15803D),
                      foregroundColor: Colors.white),
                  onPressed: () => _openShiftDialog(context, store),
                  icon: const Icon(Icons.lock_open, size: 18),
                  label: const Text('Open Shift Drawer'),
                )
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => _openCashDropDialog(context, store),
                      icon: const Icon(Icons.payments_outlined, size: 18),
                      label: const Text('Cash Drop / Payout'),
                    ),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFC62828),
                          foregroundColor: Colors.white),
                      onPressed: () => _openBlindCloseDialog(context, store),
                      icon: const Icon(Icons.lock_outline, size: 18),
                      label: const Text('Blind Close & Z-Report'),
                    ),
                    if (Navigator.canPop(context))
                      IconButton(
                        tooltip: 'Close Cash Drawer',
                        icon: const Icon(Icons.close, color: Color(0xFF334155)),
                        onPressed: () => Navigator.pop(context),
                      ),
                  ],
                ),
            ],
          ),
          if (active != null) ...[
            const SizedBox(height: 12),
            Builder(
              builder: (_) {
                final totals = store.computeLiveShiftTotals(
                  active,
                  sectionFilter: sectionFilter,
                );
                final scopeBadge = sectionFilter == 'bar'
                    ? 'Bar Only'
                    : (sectionFilter == 'restaurant'
                        ? 'Restaurant Only'
                        : 'Combined POS');
                return Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    if (sectionFilter != 'all')
                      Chip(
                        backgroundColor: const Color(0xFFE0F2FE),
                        label: Text(
                          scopeBadge,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0369A1),
                          ),
                        ),
                      ),
                    Chip(
                      label: Text(
                          'Float: ₹${NumberFormat('#,##0', 'en_IN').format(active.openingFloat.round())}',
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                    ),
                    Chip(
                      label: Text(
                          'Cash Sales: ₹${NumberFormat('#,##0', 'en_IN').format(totals.cash.round())}',
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                    ),
                    Chip(
                      label: Text(
                          'UPI: ₹${NumberFormat('#,##0', 'en_IN').format(totals.upi.round())}'),
                    ),
                    Chip(
                      label: Text(
                          'Card: ₹${NumberFormat('#,##0', 'en_IN').format(totals.card.round())}'),
                    ),
                    Chip(
                      label: Text(
                          'Room Charge: ₹${NumberFormat('#,##0', 'en_IN').format(totals.room.round())}'),
                    ),
                    Chip(
                      backgroundColor: const Color(0xFFFEE2E2),
                      label: Text(
                          'Drops/Out: -₹${NumberFormat('#,##0', 'en_IN').format(active.cashDrops.round())}',
                          style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              color: Color(0xFFC62828))),
                    ),
                  ],
                );
              },
            ),
          ],
          if (closedList.isNotEmpty) ...[
            const Divider(height: 24),
            const Text(
              'Recent Closed Shift Z-Reports',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: Color(0xFF111827),
              ),
            ),
            const SizedBox(height: 8),
            ...closedList.take(4).map((sh) => Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${sh.id} • ${sh.closedBy} • Expected ₹${sh.expectedCash.toStringAsFixed(0)} | Counted ₹${sh.countedCash.toStringAsFixed(0)} (Var: ${sh.variance >= 0 ? '+' : '-'}₹${sh.variance.abs().toStringAsFixed(0)})',
                          style: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w700),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () =>
                            PdfExportService.downloadShiftZReportPdf(
                          sh,
                          profile: store.storeProfile,
                        ),
                        icon: const Icon(Icons.picture_as_pdf, size: 17),
                        label: const Text('Z-Report'),
                      ),
                    ],
                  ),
                )),
          ],
        ],
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  final String title;
  final String value;
  final Color color;
  final IconData icon;

  const _StatTile({
    required this.title,
    required this.value,
    required this.color,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 260,
      padding: const EdgeInsets.all(16),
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
              color: color.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 24),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF374151),
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 18,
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
