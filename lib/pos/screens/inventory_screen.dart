import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../models/models.dart';
import '../services/gemini_stock_service.dart';
import '../state/pos_store.dart';

class InventoryScreen extends StatefulWidget {
  const InventoryScreen({super.key});

  static Future<void> openAiStockScannerDialog(
    BuildContext context,
    POSStore store, {
    bool defaultRawTab = false,
  }) async {
    final keyCtrl = TextEditingController(text: store.storeProfile.geminiApiKey);
    final notesCtrl = TextEditingController();
    final invoiceCtrl = TextEditingController();
    bool showKey = false;
    bool setExactMode = false;
    bool scanning = false;
    String? errMsg;
    String? statusNote;
    Uint8List? pickedBytes;
    String pickedName = '';
    String pickedMime = 'image/jpeg';
    List<AiStockLineUpdate> scannedRows = [];
    final Map<int, TextEditingController> rowQtyCtrls = {};

    TextEditingController qtyCtrlFor(int idx, AiStockLineUpdate row) {
      return rowQtyCtrls.putIfAbsent(
        idx,
        () => TextEditingController(
          text: row.targetType == 'product'
              ? row.productQty.toString()
              : row.rawQty.toString(),
        ),
      );
    }

    try {
      await showDialog(
        context: context,
        builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.auto_awesome, color: Color(0xFF6D28D9), size: 24),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'AI Stock-Up & Invoice Scanner (Gemini)',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 680,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF5F3FF),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFDDD6FE)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Upload a vendor bill, liquor challan, or bar shelf photo (or paste stock notes). Gemini AI automatically matches SKUs and prepares stock updates.',
                          style: TextStyle(fontSize: 12.5, color: Color(0xFF4C1D95)),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: keyCtrl,
                          obscureText: !showKey,
                          decoration: InputDecoration(
                            isDense: true,
                            labelText: 'Gemini API Key (optional on localhost:5001)',
                            hintText: 'Leave blank to use Local Server key, or paste custom key',
                            border: const OutlineInputBorder(),
                            fillColor: Colors.white,
                            filled: true,
                            suffixIcon: IconButton(
                              tooltip: showKey ? 'Hide Key' : 'Show Key',
                              icon: Icon(showKey ? Icons.visibility_off : Icons.visibility, size: 18),
                              onPressed: () => setDlg(() => showKey = !showKey),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(
                        value: false,
                        icon: Icon(Icons.add_box_outlined, size: 17),
                        label: Text('Add Received Stock (+ Stock-In)'),
                      ),
                      ButtonSegment(
                        value: true,
                        icon: Icon(Icons.inventory_outlined, size: 17),
                        label: Text('Set Physical Count (= Shelf Audit)'),
                      ),
                    ],
                    selected: {setExactMode},
                    onSelectionChanged: (s) => setDlg(() {
                      setExactMode = s.first;
                      for (final r in scannedRows) {
                        r.isSetExact = setExactMode;
                      }
                    }),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF6D28D9),
                          foregroundColor: Colors.white,
                        ),
                        onPressed: scanning
                            ? null
                            : () async {
                                final file = await FilePicker.pickFile(
                                  type: FileType.custom,
                                  allowedExtensions: ['jpg', 'jpeg', 'png', 'webp', 'pdf'],
                                );
                                if (file == null) return;
                                final bytes = await file.readAsBytes();
                                final ext = (file.extension ?? 'jpg').toLowerCase();
                                setDlg(() {
                                  pickedBytes = bytes;
                                  pickedName = file.name;
                                  pickedMime = ext == 'png'
                                      ? 'image/png'
                                      : ext == 'webp'
                                          ? 'image/webp'
                                          : ext == 'pdf'
                                              ? 'application/pdf'
                                              : 'image/jpeg';
                                  errMsg = null;
                                });
                              },
                        icon: const Icon(Icons.upload_file, size: 18),
                        label: const Text('Pick Photo / Invoice / PDF'),
                      ),
                      if (pickedBytes != null) ...[
                        Chip(
                          avatar: Icon(
                            pickedMime == 'application/pdf'
                                ? Icons.picture_as_pdf
                                : Icons.image,
                            size: 16,
                            color: const Color(0xFF6D28D9),
                          ),
                          label: Text(pickedName),
                          onDeleted: () => setDlg(() {
                            pickedBytes = null;
                            pickedName = '';
                          }),
                        ),
                      ],
                    ],
                  ),
                  if (pickedBytes != null && pickedMime.startsWith('image/')) ...[
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.memory(
                        pickedBytes!,
                        height: 130,
                        width: double.infinity,
                        fit: BoxFit.cover,
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  TextField(
                    controller: notesCtrl,
                    maxLines: 3,
                    decoration: InputDecoration(
                      labelText: defaultRawTab
                          ? 'Optional Text / Invoice Lines (e.g. 20 kg Basmati Rice, 5 kg Karimeen)'
                          : 'Optional Text / Invoice Lines (e.g. 2 bottles Old Port 750ml, 1 case KF Ultra)',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFC62828),
                        foregroundColor: Colors.white,
                        minimumSize: const Size(0, 44),
                      ),
                      onPressed: scanning
                          ? null
                          : () async {
                              final k = keyCtrl.text.trim();
                              if (k.isNotEmpty &&
                                  k != store.storeProfile.geminiApiKey) {
                                await store.updateStoreProfile(
                                  store.storeProfile.copyWith(geminiApiKey: k),
                                );
                              }
                              setDlg(() {
                                scanning = true;
                                errMsg = null;
                                statusNote = null;
                              });
                              try {
                                final result =
                                    await GeminiStockService.scanInventoryUpdate(
                                  apiKey: k,
                                  fileBytes: pickedBytes,
                                  mimeType: pickedMime,
                                  textInput: notesCtrl.text,
                                  setExactMode: setExactMode,
                                  products: store.allProducts,
                                  rawMaterials: store.rawMaterials,
                                );
                                rowQtyCtrls.clear();
                                setDlg(() {
                                  scanning = false;
                                  scannedRows = result.items;
                                  if (result.invoiceNo.isNotEmpty) {
                                    invoiceCtrl.text = result.invoiceNo;
                                  }
                                  statusNote = scannedRows.isEmpty
                                      ? 'Scan finished, but no catalog SKUs matched. Try clearer text or image.'
                                      : 'Matched ${scannedRows.length} item(s)${result.vendorName.isNotEmpty ? ' from ${result.vendorName}' : ''}. Review & click Confirm below.';
                                });
                              } catch (e) {
                                setDlg(() {
                                  scanning = false;
                                  errMsg = e.toString().replaceFirst('Exception: ', '');
                                });
                              }
                            },
                      icon: scanning
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.document_scanner, size: 19),
                      label: Text(
                        scanning ? 'Scanning with Gemini AI...' : 'Scan with Gemini AI',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                  if (errMsg != null) ...[
                    const SizedBox(height: 8),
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
                            fontWeight: FontWeight.w700,
                            fontSize: 12.5),
                      ),
                    ),
                  ],
                  if (statusNote != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      statusNote!,
                      style: const TextStyle(
                          color: Color(0xFF15803D),
                          fontWeight: FontWeight.w700,
                          fontSize: 12.5),
                    ),
                  ],
                  if (scannedRows.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: invoiceCtrl,
                      decoration: const InputDecoration(
                        isDense: true,
                        labelText: 'Invoice / Challan Ref (Optional)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    ...List.generate(scannedRows.length, (idx) {
                      final r = scannedRows[idx];
                      final ctrl = qtyCtrlFor(idx, r);
                      final confColor = r.confidence == 'high'
                          ? const Color(0xFF15803D)
                          : (r.confidence == 'low'
                              ? const Color(0xFFC62828)
                              : const Color(0xFFB45309));
                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFCBD5E1)),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    r.matchedName,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 14),
                                  ),
                                  Text(
                                    'Detected: "${r.detectedLabel}" • ${r.targetType == 'raw' ? 'Raw Material' : 'Product'}',
                                    style: const TextStyle(
                                        fontSize: 11.5,
                                        color: Color(0xFF475569)),
                                  ),
                                  Text(
                                    'Confidence: ${r.confidence.toUpperCase()}',
                                    style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        color: confColor),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            SizedBox(
                              width: 110,
                              child: TextField(
                                controller: ctrl,
                                keyboardType: const TextInputType.numberWithOptions(
                                    decimal: true),
                                decoration: InputDecoration(
                                  isDense: true,
                                  labelText:
                                      '${r.isSetExact ? '=' : '+'} (${r.unit})',
                                  border: const OutlineInputBorder(),
                                  fillColor: Colors.white,
                                  filled: true,
                                ),
                                onChanged: (v) {
                                  if (r.targetType == 'product') {
                                    r.productQty =
                                        int.tryParse(v.trim()) ?? r.productQty;
                                  } else {
                                    r.rawQty =
                                        double.tryParse(v.trim()) ?? r.rawQty;
                                  }
                                },
                              ),
                            ),
                            IconButton(
                              tooltip: 'Remove line',
                              icon: const Icon(Icons.delete_outline,
                                  color: Color(0xFFC62828)),
                              onPressed: () => setDlg(() {
                                scannedRows.removeAt(idx);
                                rowQtyCtrls.clear();
                              }),
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close'),
            ),
            if (scannedRows.isNotEmpty)
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF15803D),
                  foregroundColor: Colors.white,
                ),
                onPressed: () async {
                  final updatedCount = await store.applyAiStockUpdates(
                    scannedRows,
                    invoiceNo: invoiceCtrl.text.trim(),
                  );
                  if (!ctx.mounted) return;
                  Navigator.pop(ctx);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        backgroundColor: const Color(0xFF15803D),
                        content: Text(
                            'AI Stock-Up updated $updatedCount item(s) successfully!'),
                      ),
                    );
                  }
                },
                icon: const Icon(Icons.check_circle_outline, size: 18),
                label: Text('Update Stock (${scannedRows.length} items)'),
              ),
          ],
        ),
      ),
    );
    } finally {
      keyCtrl.dispose();
      notesCtrl.dispose();
      invoiceCtrl.dispose();
      for (final c in rowQtyCtrls.values) {
        c.dispose();
      }
    }
  }

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  String _stockFilter = 'all'; // 'all' | 'bar' | 'restaurant'

  @override
  Widget build(BuildContext context) {
    final store = context.watch<POSStore>();
    const barGold = Color(0xFFFFC107);
    const barDarkGold = Color(0xFFB45309);
    const restRed = Color(0xFFC62828);
    const darkGreen = Color(0xFF15803D);
    final suggestions = store.aiReorderSuggestions;

    double totalSpirits = 0;
    double totalBeers = 0;
    final int lowStockCount = store.urgentStockAlertCount;

    for (final p in store.allProducts) {
      if (p.category == 'Spirits') totalSpirits += (p.stockLeft / 1000);
      if (p.category == 'Beers') totalBeers += p.stockLeft;
    }

    final role = store.currentUser?.role;
    final canBar = role?.canAccessBar ?? true;
    final canRest = role?.canAccessRestaurant ?? true;
    final effectiveStockFilter = (canBar && canRest)
        ? _stockFilter
        : (canBar ? 'bar' : 'restaurant');
    final displayedProducts = store.allProducts.where((p) {
      if (effectiveStockFilter == 'bar') return p.section == 'bar';
      if (effectiveStockFilter == 'restaurant') return p.section == 'restaurant';
      return true;
    }).toList();

    final showKitchenRawTab = canRest;
    final showSuppliersTab = store.storeProfile.suppliersPoEnabled;
    final showAiScan = store.storeProfile.aiStockScanEnabled;
    final tabCount = 2 + (showKitchenRawTab ? 1 : 0) + (showSuppliersTab ? 1 : 0);

    return DefaultTabController(
      length: tabCount,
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
              tabs: [
                Tab(
                    icon: Icon(
                        canBar && !canRest ? Icons.local_bar : Icons.inventory_2,
                        size: 22),
                    text: canBar && !canRest
                        ? 'Bar Drinks Stock'
                        : (!canBar && canRest
                            ? 'Kitchen Dishes Stock'
                            : 'Drinks & Dishes Stock')),
                if (showKitchenRawTab)
                  Tab(
                      icon: const Icon(Icons.kitchen, size: 22),
                      text: 'Kitchen Raw Items (${store.rawMaterials.length})'),
                if (showSuppliersTab)
                  Tab(
                      icon: const Icon(Icons.local_shipping, size: 22),
                      text: 'Suppliers & Orders (${store.vendors.length})'),
                Tab(
                    icon: const Icon(Icons.swap_vert, size: 22),
                    text: 'Wastage & Stock Log (${store.stockMovements.length})'),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              children: [
                SingleChildScrollView(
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
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Bar & Kitchen Stock Register',
                                style: TextStyle(
                                  fontSize: 28,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF111827),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${store.storeProfile.hotelName} • Automatic bottle/plate counting & low-stock alerts',
                                style: const TextStyle(
                                  color: Color(0xFF374151),
                                  fontSize: 15,
                                ),
                              ),
                            ],
                          ),
                          if (showAiScan)
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF6D28D9),
                                foregroundColor: Colors.white,
                                minimumSize: const Size(0, 48),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 16, vertical: 10),
                              ),
                              onPressed: () =>
                                  InventoryScreen.openAiStockScannerDialog(
                                      context, store),
                              icon: const Icon(Icons.auto_awesome, size: 20),
                              label: const Text('AI Scan & Stock-Up (Gemini)',
                                  style: TextStyle(fontWeight: FontWeight.w800)),
                            ),
                        ],
                      ),
                      const SizedBox(height: 16),

                      if (store.urgentStockAlertCount > 0) ...[
                        Container(
                          width: double.infinity,
                          margin: const EdgeInsets.only(bottom: 18),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: store.outOfStockProducts.isNotEmpty
                                ? const Color(0xFFFEF2F2)
                                : const Color(0xFFFFFBEB),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: store.outOfStockProducts.isNotEmpty
                                  ? const Color(0xFFC62828)
                                  : const Color(0xFFD97706),
                              width: 1.8,
                            ),
                          ),
                          child: Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 12,
                            runSpacing: 8,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.warning_amber_rounded,
                                    size: 26,
                                    color: store.outOfStockProducts.isNotEmpty
                                        ? const Color(0xFFC62828)
                                        : const Color(0xFFB45309),
                                  ),
                                  const SizedBox(width: 10),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'IMMINENT STOCK ALERTS (${store.urgentStockAlertCount}): ${store.outOfStockProducts.length} Out of Stock • ${store.lowStockProducts.length} Low • ${store.approachingLowStockProducts.length} Running Low Soon${store.lowRawMaterials.isNotEmpty ? ' • ${store.lowRawMaterials.length} Raw' : ''}',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w900,
                                          fontSize: 14,
                                          color: store.outOfStockProducts.isNotEmpty
                                              ? const Color(0xFFB91C1C)
                                              : const Color(0xFF92400E),
                                        ),
                                      ),
                                      Text(
                                        [
                                          ...store.outOfStockProducts
                                              .map((p) => '${p.name} (0)'),
                                          ...store.lowStockProducts
                                              .map((p) => '${p.name} (${p.stockLeft}${p.unit})'),
                                          ...store.approachingLowStockProducts
                                              .map((p) => '${p.name} (${p.stockLeft}${p.unit})'),
                                          ...store.lowRawMaterials
                                              .map((r) => '${r.name} (${r.currentStock.toStringAsFixed(1)}${r.unit} Raw)'),
                                        ].take(5).join(' • '),
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          color: Color(0xFF374151),
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                              if (showAiScan)
                                ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF6D28D9),
                                    foregroundColor: Colors.white,
                                    minimumSize: const Size(0, 40),
                                  ),
                                  onPressed: () =>
                                      InventoryScreen.openAiStockScannerDialog(
                                          context, store),
                                  icon: const Icon(Icons.document_scanner, size: 17),
                                  label: const Text('AI Scan Restock'),
                                ),
                            ],
                          ),
                        ),
                      ],

                      // KPI Row
                      Wrap(
                        spacing: 16,
                        runSpacing: 16,
                        children: [
                          _KPICard(
                            title: "Today's Revenue",
                            value: '₹${store.todayRevenue.toStringAsFixed(0)}',
                            icon: Icons.currency_rupee,
                            color: barDarkGold,
                          ),
                          _KPICard(
                            title: 'Orders Processed',
                            value: '${store.orders.length}',
                            icon: Icons.receipt_long,
                            color: restRed,
                          ),
                          _KPICard(
                            title: 'Low Stock Alerts',
                            value: '$lowStockCount',
                            icon: Icons.warning_amber_rounded,
                            color: lowStockCount > 0
                                ? const Color(0xFFC2410C)
                                : darkGreen,
                          ),
                          _KPICard(
                            title: 'Need Reorder',
                            value: '${suggestions.length}',
                            icon: Icons.auto_awesome,
                            color: barDarkGold,
                          ),
                        ],
                      ),
                      const SizedBox(height: 24),

                      // Chart + AI Auto-Reorder Row
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final isWide = constraints.maxWidth >= 900;
                          final chartWidget = Container(
                            height: 280,
                            padding: const EdgeInsets.all(20),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                  color: const Color(0xFFCBD5E1), width: 1.5),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Bar Drink Stock Overview (Independent Scales)',
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF111827),
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Expanded(
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          children: [
                                            Text(
                                              'Spirits: ${totalSpirits.toStringAsFixed(1)} L',
                                              style: const TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w800,
                                                color: Color(0xFFB45309),
                                              ),
                                            ),
                                            const SizedBox(height: 6),
                                            Expanded(
                                              child: BarChart(
                                                BarChartData(
                                                  alignment: BarChartAlignment.center,
                                                  maxY: (totalSpirits * 1.25).clamp(10, double.infinity),
                                                  barTouchData: BarTouchData(enabled: true),
                                                  titlesData: FlTitlesData(
                                                    show: true,
                                                    bottomTitles: AxisTitles(
                                                      sideTitles: SideTitles(
                                                        showTitles: true,
                                                        reservedSize: 28,
                                                        getTitlesWidget: (_, _) => const Text(
                                                          'Spirits (L)',
                                                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: Color(0xFF111827)),
                                                        ),
                                                      ),
                                                    ),
                                                    leftTitles: AxisTitles(
                                                      sideTitles: SideTitles(
                                                        showTitles: true,
                                                        reservedSize: 38,
                                                        getTitlesWidget: (v, _) => Text(
                                                          v.toInt().toString(),
                                                          style: const TextStyle(color: Color(0xFF374151), fontSize: 11, fontWeight: FontWeight.w600),
                                                        ),
                                                      ),
                                                    ),
                                                    topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                                                    rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                                                  ),
                                                  borderData: FlBorderData(show: false),
                                                  barGroups: [
                                                    BarChartGroupData(
                                                      x: 0,
                                                      barRods: [
                                                        BarChartRodData(
                                                          toY: totalSpirits,
                                                          color: barGold,
                                                          width: 44,
                                                          borderRadius: BorderRadius.circular(6),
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
                                      const VerticalDivider(width: 24, color: Color(0xFFE2E8F0)),
                                      Expanded(
                                        child: Column(
                                          children: [
                                            Text(
                                              'Beers: ${totalBeers.toInt()} Pints',
                                              style: const TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w800,
                                                color: Color(0xFFC62828),
                                              ),
                                            ),
                                            const SizedBox(height: 6),
                                            Expanded(
                                              child: BarChart(
                                                BarChartData(
                                                  alignment: BarChartAlignment.center,
                                                  maxY: (totalBeers * 1.25).clamp(10, double.infinity),
                                                  barTouchData: BarTouchData(enabled: true),
                                                  titlesData: FlTitlesData(
                                                    show: true,
                                                    bottomTitles: AxisTitles(
                                                      sideTitles: SideTitles(
                                                        showTitles: true,
                                                        reservedSize: 28,
                                                        getTitlesWidget: (_, _) => const Text(
                                                          'Beers (Pints)',
                                                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: Color(0xFF111827)),
                                                        ),
                                                      ),
                                                    ),
                                                    leftTitles: AxisTitles(
                                                      sideTitles: SideTitles(
                                                        showTitles: true,
                                                        reservedSize: 38,
                                                        getTitlesWidget: (v, _) => Text(
                                                          v.toInt().toString(),
                                                          style: const TextStyle(color: Color(0xFF374151), fontSize: 11, fontWeight: FontWeight.w600),
                                                        ),
                                                      ),
                                                    ),
                                                    topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                                                    rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                                                  ),
                                                  borderData: FlBorderData(show: false),
                                                  barGroups: [
                                                    BarChartGroupData(
                                                      x: 0,
                                                      barRods: [
                                                        BarChartRodData(
                                                          toY: totalBeers,
                                                          color: restRed,
                                                          width: 44,
                                                          borderRadius: BorderRadius.circular(6),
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
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );

                          final aiWidget = Container(
                            height: 280,
                            padding: const EdgeInsets.all(20),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                  color: const Color(0xFFCBD5E1), width: 1.5),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    const Row(
                                      children: [
                                        Icon(Icons.auto_awesome,
                                            color: Color(0xFF7E22CE), size: 22),
                                        SizedBox(width: 8),
                                        Text(
                                          'Low Stock Reorder Helper',
                                          style: TextStyle(
                                            fontSize: 18,
                                            fontWeight: FontWeight.w800,
                                            color: Color(0xFF111827),
                                          ),
                                        ),
                                      ],
                                    ),
                                    if (suggestions.isNotEmpty)
                                      ElevatedButton.icon(
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: darkGreen,
                                          foregroundColor: Colors.white,
                                          minimumSize: const Size(0, 40),
                                        ),
                                        onPressed: () =>
                                            store.applyAllAISuggestedReorders(),
                                        icon: const Icon(Icons.bolt, size: 18),
                                        label: const Text('Refill All'),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Expanded(
                                  child: suggestions.isEmpty
                                      ? const Center(
                                          child: Text(
                                            'All stock levels are full and healthy!',
                                            style: TextStyle(
                                              color: darkGreen,
                                              fontSize: 16,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        )
                                      : ListView.separated(
                                          itemCount: suggestions.length,
                                          separatorBuilder: (_, _) =>
                                              const Divider(),
                                          itemBuilder: (context, index) {
                                            final s = suggestions[index];
                                            final badgeColor =
                                                s.urgency == 'CRITICAL'
                                                    ? restRed
                                                    : (s.urgency == 'LOW'
                                                        ? const Color(
                                                            0xFFC2410C)
                                                        : barDarkGold);
                                            return ListTile(
                                              dense: true,
                                              contentPadding: EdgeInsets.zero,
                                              leading: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 8,
                                                        vertical: 4),
                                                decoration: BoxDecoration(
                                                  color: badgeColor
                                                      .withValues(alpha: 0.12),
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                  border: Border.all(
                                                      color: badgeColor),
                                                ),
                                                child: Text(
                                                  s.urgency,
                                                  style: TextStyle(
                                                    color: badgeColor,
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w800,
                                                  ),
                                                ),
                                              ),
                                              title: Text(
                                                s.product.name,
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.w800,
                                                  fontSize: 15,
                                                  color: Color(0xFF111827),
                                                ),
                                              ),
                                              subtitle: Text(
                                                s.reason,
                                                style: const TextStyle(
                                                  fontSize: 13,
                                                  color: Color(0xFF374151),
                                                ),
                                              ),
                                              trailing: ElevatedButton(
                                                style: ElevatedButton.styleFrom(
                                                  backgroundColor: darkGreen,
                                                  foregroundColor: Colors.white,
                                                  minimumSize: const Size(0, 40),
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                      horizontal: 12,
                                                      vertical: 6),
                                                ),
                                                onPressed: () =>
                                                    store.restockProduct(
                                                  s.product.id,
                                                  s.suggestedReorderAmount,
                                                ),
                                                child: Text(
                                                  '+${s.suggestedReorderAmount} ${s.product.unit}',
                                                  style: const TextStyle(
                                                    fontSize: 13,
                                                    fontWeight: FontWeight.bold,
                                                  ),
                                                ),
                                              ),
                                            );
                                          },
                                        ),
                                ),
                              ],
                            ),
                          );

                          if (isWide) {
                            return Row(
                              children: [
                                Expanded(child: chartWidget),
                                const SizedBox(width: 20),
                                Expanded(child: aiWidget),
                              ],
                            );
                          }
                          return Column(
                            children: [
                              chartWidget,
                              const SizedBox(height: 16),
                              aiWidget,
                            ],
                          );
                        },
                      ),

                      const SizedBox(height: 28),

                      // Master Stock Filter Tabs
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          Text(
                            canBar && !canRest
                                ? 'Bar Drinks & Spirits Stock'
                                : (!canBar && canRest
                                    ? 'Kitchen Dishes Stock'
                                    : 'All Items & Current Stock'),
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF111827),
                            ),
                          ),
                          if (canBar && canRest)
                            SegmentedButton<String>(
                              segments: const [
                                ButtonSegment(
                                    value: 'all', label: Text('All Items')),
                                ButtonSegment(
                                    value: 'bar',
                                    icon: Icon(Icons.local_bar, size: 16),
                                    label: Text('Bar & Spirits')),
                                ButtonSegment(
                                    value: 'restaurant',
                                    icon: Icon(Icons.restaurant, size: 16),
                                    label: Text('Kitchen Food')),
                              ],
                              selected: {_stockFilter},
                              onSelectionChanged: (val) {
                                setState(() {
                                  _stockFilter = val.first;
                                });
                              },
                            ),
                        ],
                      ),
                      const SizedBox(height: 14),

                      Container(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                              color: const Color(0xFFCBD5E1), width: 1.5),
                        ),
                        child: ListView.separated(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: displayedProducts.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (context, index) {
                            final p = displayedProducts[index];
                            return Padding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 20, vertical: 14),
                              child: Row(
                                children: [
                                  Container(
                                    width: 48,
                                    height: 48,
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFF8FAFC),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                          color: const Color(0xFFCBD5E1)),
                                    ),
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(7),
                                      child: Image.asset(
                                        'assets/images/${p.id}.jpg',
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, _, _) => Icon(
                                          p.section == 'bar'
                                              ? Icons.liquor
                                              : Icons.restaurant,
                                          size: 24,
                                          color: const Color(0xFF64748B),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    flex: 2,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Flexible(
                                              child: Text(
                                                p.name,
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.w800,
                                                  fontSize: 16,
                                                  color: Color(0xFF111827),
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 8,
                                                      vertical: 2),
                                              decoration: BoxDecoration(
                                                color: p.section == 'bar'
                                                    ? const Color(0xFFFEF3C7)
                                                    : const Color(0xFFFEE2E2),
                                                borderRadius:
                                                    BorderRadius.circular(4),
                                                border: Border.all(
                                                  color: p.section == 'bar'
                                                      ? barDarkGold
                                                      : restRed,
                                                ),
                                              ),
                                              child: Text(
                                                p.section.toUpperCase(),
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w800,
                                                  color: p.section == 'bar'
                                                      ? const Color(0xFF92400E)
                                                      : restRed,
                                                ),
                                              ),
                                            ),
                                            if (p.isOutOfStock ||
                                                p.isLowStock ||
                                                p.isImminentLowStock) ...[
                                              const SizedBox(width: 6),
                                              Container(
                                                padding: const EdgeInsets.symmetric(
                                                    horizontal: 7, vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: p.isOutOfStock || p.isLowStock
                                                      ? const Color(0xFFFEE2E2)
                                                      : const Color(0xFFFEF3C7),
                                                  borderRadius: BorderRadius.circular(4),
                                                  border: Border.all(
                                                    color: p.isOutOfStock || p.isLowStock
                                                        ? const Color(0xFFC62828)
                                                        : const Color(0xFFD97706),
                                                  ),
                                                ),
                                                child: Text(
                                                  p.isOutOfStock
                                                      ? 'OUT OF STOCK'
                                                      : (p.isLowStock
                                                          ? 'LOW STOCK'
                                                          : 'LOW SOON'),
                                                  style: TextStyle(
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w900,
                                                    color: p.isOutOfStock || p.isLowStock
                                                        ? const Color(0xFFB91C1C)
                                                        : const Color(0xFF92400E),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                        Text(
                                          '${p.category} • ${p.bottlePegSummary} • Alert ≤ ${p.effectiveReorderThreshold} ${p.unit}',
                                          style: const TextStyle(
                                            color: Color(0xFF374151),
                                            fontSize: 13.5,
                                          ),
                                        ),
                                        if (p.recipeBom.isNotEmpty)
                                          Text(
                                            'BOM Recipe: ${p.recipeBom.map((b) => b['label'] ?? '${b['qty']}').join(' + ')}',
                                            style: const TextStyle(
                                              color: Color(0xFF6D28D9),
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  Expanded(
                                    flex: 3,
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: ClipRRect(
                                            borderRadius:
                                                BorderRadius.circular(8),
                                            child: LinearProgressIndicator(
                                              value: p.stockRatio,
                                              minHeight: 12,
                                              backgroundColor:
                                                  const Color(0xFFE2E8F0),
                                              color: p.isOutOfStock
                                                  ? const Color(0xFFC62828)
                                                  : p.isLowStock
                                                      ? const Color(0xFFC2410C)
                                                      : (p.section == 'bar'
                                                          ? barDarkGold
                                                          : restRed),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 16),
                                        SizedBox(
                                          width: 155,
                                          child: Text(
                                            p.isOutOfStock
                                                ? 'OUT OF STOCK'
                                                : '${p.stockLeft} / ${p.maxStock} ${p.unit}',
                                            textAlign: TextAlign.right,
                                            style: TextStyle(
                                              fontSize: 15,
                                              color: (p.isOutOfStock || p.isLowStock)
                                                  ? restRed
                                                  : const Color(0xFF111827),
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        ElevatedButton.icon(
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: darkGreen,
                                            foregroundColor: Colors.white,
                                            minimumSize: const Size(0, 42),
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 12),
                                          ),
                                          icon: const Icon(Icons.tune, size: 18),
                                          label: const Text('Stock / Wastage'),
                                          onPressed: () =>
                                              _openStockActionDialog(
                                                  context, store, p),
                                        ),
                          ],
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
                ),
                if (showKitchenRawTab) const _RawMaterialsTab(),
                if (showSuppliersTab) const _VendorsPurchaseTab(),
                const _StockMovementsTab(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openStockActionDialog(
      BuildContext context, POSStore store, Product p) async {
    String mode = 'PURCHASE'; // PURCHASE, WASTAGE, SPILLAGE, BREAKAGE, COMP_POUR, ADJUST
    final amountCtrl =
        TextEditingController(text: p.unit == 'ml' ? '750' : '24');
    final thresholdCtrl =
        TextEditingController(text: p.effectiveReorderThreshold.toString());
    final reasonCtrl = TextEditingController();
    final invoiceCtrl = TextEditingController();

    try {
      await showDialog(
        context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final isDeduction = mode == 'WASTAGE' ||
              mode == 'SPILLAGE' ||
              mode == 'BREAKAGE' ||
              mode == 'COMP_POUR';
          final isAdjust = mode == 'ADJUST';

          return AlertDialog(
            title: Text('Manage Stock: ${p.name}'),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Current: ${p.bottlePegSummary} (${p.stockLeft} ${p.unit})',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF374151),
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: mode,
                      decoration: const InputDecoration(
                        labelText: 'Movement Type',
                        border: OutlineInputBorder(),
                      ),
                      items: const [
                        DropdownMenuItem(
                            value: 'PURCHASE',
                            child: Text('Stock-In / Purchase (+)')),
                        DropdownMenuItem(
                            value: 'WASTAGE',
                            child: Text('Wastage / Spoilage (-)')),
                        DropdownMenuItem(
                            value: 'SPILLAGE',
                            child: Text('Bar Spillage (-)')),
                        DropdownMenuItem(
                            value: 'BREAKAGE',
                            child: Text('Bottle Breakage (-)')),
                        DropdownMenuItem(
                            value: 'COMP_POUR',
                            child: Text('Complimentary Pour (-)')),
                        DropdownMenuItem(
                            value: 'ADJUST',
                            child: Text('Manual Count Set Exact Stock')),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          setDlg(() {
                            mode = v;
                            if (v == 'ADJUST') {
                              amountCtrl.text = p.stockLeft.toString();
                            }
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: amountCtrl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: isAdjust
                            ? 'Exact Physical Count (${p.unit})'
                            : isDeduction
                                ? 'Quantity Lost / Poured (${p.unit})'
                                : 'Quantity Received (${p.unit})',
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (mode == 'PURCHASE') ...[
                      TextField(
                        controller: invoiceCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Vendor Invoice / Challan No.',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    TextField(
                      controller: reasonCtrl,
                      decoration: InputDecoration(
                        labelText: isDeduction || isAdjust
                            ? 'Reason / Remarks (Required)'
                            : 'Notes (Optional)',
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: thresholdCtrl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: 'Low-Stock Reorder Threshold (${p.unit})',
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: () async {
                  final qty = int.tryParse(amountCtrl.text.trim()) ?? 0;
                  final nextThresh = int.tryParse(thresholdCtrl.text.trim());
                  if ((isDeduction || isAdjust) &&
                      reasonCtrl.text.trim().isEmpty &&
                      qty != p.stockLeft) {
                    return;
                  }
                  final int delta = isAdjust
                      ? (qty - p.stockLeft)
                      : (isDeduction ? -qty : qty);
                  await store.adjustProductStock(
                    productId: p.id,
                    delta: delta,
                    movementType: mode,
                    reason: reasonCtrl.text.trim().isEmpty
                        ? (mode == 'PURCHASE' ? 'Vendor Stock-In' : mode)
                        : reasonCtrl.text.trim(),
                    invoiceNo: invoiceCtrl.text.trim(),
                    newReorderThreshold: nextThresh != null && nextThresh > 0
                        ? nextThresh
                        : null,
                  );
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                child: const Text('Apply Update'),
              ),
            ],
          );
        },
      ),
    );
    } finally {
      amountCtrl.dispose();
      thresholdCtrl.dispose();
      reasonCtrl.dispose();
      invoiceCtrl.dispose();
    }
  }
}

class _RawMaterialsTab extends StatelessWidget {
  const _RawMaterialsTab();

  Future<void> _openAddEditDialog(BuildContext context, POSStore store,
      {RawMaterial? existing}) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final stockCtrl = TextEditingController(
        text: existing != null ? existing.currentStock.toString() : '10');
    final thresholdCtrl = TextEditingController(
        text: existing != null ? existing.reorderThreshold.toString() : '5');
    final costCtrl = TextEditingController(
        text: existing != null ? existing.avgUnitCost.toString() : '100');
    String unit = existing?.unit ?? 'kg';

    try {
      await showDialog(
        context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title:
              Text(existing == null ? 'Add Raw Material' : 'Edit Raw Material'),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Ingredient Name',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: stockCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Stock Qty',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: unit,
                        decoration: const InputDecoration(
                          labelText: 'Unit',
                          border: OutlineInputBorder(),
                        ),
                        items: ['kg', 'L', 'pcs']
                            .map((u) =>
                                DropdownMenuItem(value: u, child: Text(u)))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setDlg(() => unit = v);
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
                        controller: thresholdCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Min Threshold',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: costCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Avg Unit Cost (₹)',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () {
                if (nameCtrl.text.trim().isEmpty) return;
                store.addOrUpdateRawMaterial(
                  RawMaterial(
                    id: existing?.id ??
                        'rm_${DateTime.now().millisecondsSinceEpoch}',
                    name: nameCtrl.text.trim(),
                    unit: unit,
                    currentStock: double.tryParse(stockCtrl.text) ?? 0,
                    reorderThreshold:
                        double.tryParse(thresholdCtrl.text) ?? 5,
                    avgUnitCost: double.tryParse(costCtrl.text) ?? 0,
                  ),
                );
                Navigator.pop(ctx);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    } finally {
      nameCtrl.dispose();
      stockCtrl.dispose();
      thresholdCtrl.dispose();
      costCtrl.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<POSStore>();

    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Kitchen Raw Materials & Ingredients',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF111827),
                      )),
                  Text(
                      'Track bulk kg/liters stock, low-level alerts, and unit cost',
                      style:
                          TextStyle(color: Color(0xFF374151), fontSize: 15)),
                ],
              ),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  if (store.storeProfile.aiStockScanEnabled)
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF6D28D9),
                        foregroundColor: Colors.white,
                        minimumSize: const Size(0, 48),
                      ),
                      onPressed: () => InventoryScreen.openAiStockScannerDialog(
                        context,
                        store,
                        defaultRawTab: true,
                      ),
                      icon: const Icon(Icons.auto_awesome, size: 18),
                      label: const Text('AI Scan Stock-Up',
                          style: TextStyle(fontWeight: FontWeight.w800)),
                    ),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFFFC107),
                      foregroundColor: const Color(0xFF111827),
                      minimumSize: const Size(0, 48),
                    ),
                    onPressed: () => _openAddEditDialog(context, store),
                    icon: const Icon(Icons.add),
                    label: const Text('Add Material',
                        style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: ListView.separated(
              itemCount: store.rawMaterials.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, idx) {
                final m = store.rawMaterials[idx];
                return Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: m.isLow
                          ? const Color(0xFFC2410C)
                          : const Color(0xFFCBD5E1),
                      width: m.isLow ? 2.0 : 1.5,
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(m.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 17,
                                  color: Color(0xFF111827),
                                )),
                            Text(
                              'Reorder below: ${m.reorderThreshold} ${m.unit} • Avg Cost: ₹${m.avgUnitCost.toStringAsFixed(0)}/${m.unit}',
                              style: const TextStyle(
                                  color: Color(0xFF374151), fontSize: 14),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        '${m.currentStock} ${m.unit}',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: m.isLow
                              ? const Color(0xFFC2410C)
                              : const Color(0xFFB45309),
                        ),
                      ),
                      const SizedBox(width: 12),
                      IconButton(
                        icon: const Icon(Icons.edit,
                            size: 22, color: Color(0xFF111827)),
                        onPressed: () =>
                            _openAddEditDialog(context, store, existing: m),
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete_outline,
                            size: 22, color: Color(0xFFC62828)),
                        onPressed: () => store.deleteRawMaterial(m.id),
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

class _VendorsPurchaseTab extends StatelessWidget {
  const _VendorsPurchaseTab();

  Future<void> _openAddVendorDialog(BuildContext context, POSStore store) async {
    final nameCtrl = TextEditingController();
    final catCtrl = TextEditingController(text: 'Kitchen Provisions');
    final phoneCtrl = TextEditingController();
    final gstCtrl = TextEditingController();

    try {
      await showDialog(
        context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Supplier / Vendor'),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Vendor Name')),
              TextField(
                  controller: catCtrl,
                  decoration: const InputDecoration(labelText: 'Category')),
              TextField(
                  controller: phoneCtrl,
                  decoration: const InputDecoration(labelText: 'Phone')),
              TextField(
                  controller: gstCtrl,
                  decoration:
                      const InputDecoration(labelText: 'GSTIN (Optional)')),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () {
              if (nameCtrl.text.trim().isEmpty) return;
              store.addVendor(
                Vendor(
                  id: 'v_${DateTime.now().millisecondsSinceEpoch}',
                  name: nameCtrl.text.trim(),
                  category: catCtrl.text.trim(),
                  phone: phoneCtrl.text.trim(),
                  gstin: gstCtrl.text.trim(),
                ),
              );
              Navigator.pop(ctx);
            },
            child: const Text('Save Vendor'),
          ),
        ],
      ),
    );
    } finally {
      nameCtrl.dispose();
      catCtrl.dispose();
      phoneCtrl.dispose();
      gstCtrl.dispose();
    }
  }

  Future<void> _openNewPODialog(BuildContext context, POSStore store) async {
    if (store.vendors.isEmpty) return;
    Vendor selected = store.vendors.first;
    final itemsCtrl = TextEditingController();
    final amountCtrl = TextEditingController();
    Product? selectedSku =
        store.allProducts.isNotEmpty ? store.allProducts.first : null;
    final skuQtyCtrl = TextEditingController(text: '10');
    final List<Map<String, dynamic>> lineItems = [];

    try {
      await showDialog(
        context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('New Purchase Order'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DropdownButtonFormField<Vendor>(
                    initialValue: selected,
                    decoration: const InputDecoration(labelText: 'Supplier / Vendor'),
                    items: store.vendors
                        .map((v) =>
                            DropdownMenuItem(value: v, child: Text(v.name)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setDlg(() => selected = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  if (store.allProducts.isNotEmpty) ...[
                    const Text(
                      'Add Inventory SKUs (Auto-increments on Mark Received):',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: DropdownButtonFormField<Product>(
                            initialValue: selectedSku,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              isDense: true,
                              labelText: 'SKU Item',
                            ),
                            items: store.allProducts
                                .map((p) => DropdownMenuItem(
                                      value: p,
                                      child: Text('${p.name} (${p.unit})',
                                          overflow: TextOverflow.ellipsis),
                                    ))
                                .toList(),
                            onChanged: (v) => setDlg(() => selectedSku = v),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: skuQtyCtrl,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              isDense: true,
                              labelText: selectedSku?.unit ?? 'Qty',
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        OutlinedButton(
                          onPressed: () {
                            final q = int.tryParse(skuQtyCtrl.text.trim()) ?? 0;
                            if (selectedSku == null || q <= 0) return;
                            setDlg(() {
                              lineItems.add({
                                'productId': selectedSku!.id,
                                'name': selectedSku!.name,
                                'qty': q,
                                'unit': selectedSku!.unit,
                              });
                              if (itemsCtrl.text.trim().isEmpty) {
                                itemsCtrl.text = lineItems
                                    .map((e) => '${e['qty']}${e['unit']} ${e['name']}')
                                    .join(', ');
                              } else {
                                itemsCtrl.text = lineItems
                                    .map((e) => '${e['qty']}${e['unit']} ${e['name']}')
                                    .join(', ');
                              }
                            });
                          },
                          child: const Text('+ Add'),
                        ),
                      ],
                    ),
                    if (lineItems.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: List.generate(lineItems.length, (i) {
                          final li = lineItems[i];
                          return Chip(
                            label: Text('${li['name']}: +${li['qty']} ${li['unit']}'),
                            onDeleted: () => setDlg(() => lineItems.removeAt(i)),
                          );
                        }),
                      ),
                    ],
                    const SizedBox(height: 10),
                  ],
                  TextField(
                    controller: itemsCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Items Summary (e.g. 20kg Basmati, Spices)'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: amountCtrl,
                    keyboardType: TextInputType.number,
                    decoration:
                        const InputDecoration(labelText: 'Total Amount (₹)'),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () {
                final amt = double.tryParse(amountCtrl.text) ?? 0;
                final summary = itemsCtrl.text.trim().isNotEmpty
                    ? itemsCtrl.text.trim()
                    : lineItems
                        .map((e) => '${e['qty']}${e['unit']} ${e['name']}')
                        .join(', ');
                if (summary.isEmpty || amt <= 0) return;
                store.createPurchaseOrder(
                  PurchaseOrder(
                    id: 'PO-${DateTime.now().millisecondsSinceEpoch.toString().substring(8)}',
                    vendorId: selected.id,
                    vendorName: selected.name,
                    itemSummary: summary,
                    totalAmount: amt,
                    createdAt: DateTime.now(),
                    status: 'Ordered',
                    lineItems: List<Map<String, dynamic>>.from(lineItems),
                  ),
                );
                Navigator.pop(ctx);
              },
              child: const Text('Create PO'),
            ),
          ],
        ),
      ),
    );
    } finally {
      itemsCtrl.dispose();
      amountCtrl.dispose();
      skuQtyCtrl.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<POSStore>();
    const barGold = Color(0xFFFFC107);
    const barDarkGold = Color(0xFFB45309);
    const restRed = Color(0xFFC62828);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            runSpacing: 10,
            children: [
              const Text(
                'Suppliers & Purchase Orders',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF111827),
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => _openAddVendorDialog(context, store),
                    icon: const Icon(Icons.store),
                    label: const Text('Add Supplier'),
                  ),
                  const SizedBox(width: 10),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: barGold,
                      foregroundColor: const Color(0xFF111827),
                      minimumSize: const Size(0, 48),
                    ),
                    onPressed: () => _openNewPODialog(context, store),
                    icon: const Icon(Icons.add_shopping_cart),
                    label: const Text('New Purchase Order',
                        style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),
          ...store.vendors.map(
            (v) => Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border:
                    Border.all(color: const Color(0xFFCBD5E1), width: 1.5),
              ),
              child: Row(
                children: [
                  const CircleAvatar(
                    backgroundColor: Color(0xFFFEF3C7),
                    child: Icon(Icons.business, color: barDarkGold),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(v.name,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 17,
                              color: Color(0xFF111827),
                            )),
                        Text(
                          '${v.category} • Ph: ${v.phone}${v.gstin.isNotEmpty ? ' • GSTIN: ${v.gstin}' : ''}',
                          style: const TextStyle(
                              color: Color(0xFF374151), fontSize: 14),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline,
                        color: restRed, size: 22),
                    onPressed: () => store.deleteVendor(v.id),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          const Text('Purchase Orders History',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: Color(0xFF111827),
              )),
          const SizedBox(height: 10),
          if (store.purchaseOrders.isEmpty)
            const Text('No purchase orders logged yet.',
                style: TextStyle(color: Color(0xFF374151), fontSize: 15))
          else
            ...store.purchaseOrders.map(
              (po) {
                final isReceived = po.status == 'Received';
                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border:
                        Border.all(color: const Color(0xFFCBD5E1), width: 1.5),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text('${po.id} • ${po.vendorName}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 16,
                                      color: Color(0xFF111827),
                                    )),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: isReceived
                                        ? const Color(0xFFDCFCE7)
                                        : const Color(0xFFFEF3C7),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    po.status.toUpperCase(),
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      color: isReceived
                                          ? const Color(0xFF15803D)
                                          : const Color(0xFFB45309),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            Text(
                              '${po.itemSummary} • ${DateFormat('dd MMM yyyy').format(po.createdAt)}',
                              style: const TextStyle(
                                  color: Color(0xFF374151), fontSize: 14),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text('₹${po.totalAmount.toStringAsFixed(0)}',
                              style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: restRed,
                                  fontSize: 18)),
                          if (!isReceived) ...[
                            const SizedBox(height: 6),
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF15803D),
                                foregroundColor: Colors.white,
                                minimumSize: const Size(0, 34),
                                padding: const EdgeInsets.symmetric(horizontal: 10),
                              ),
                              onPressed: () =>
                                  store.markPurchaseOrderReceived(po.id),
                              icon: const Icon(Icons.inventory, size: 15),
                              label: const Text('Mark Received',
                                  style: TextStyle(fontSize: 12)),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

class _KPICard extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;
  final Color color;

  const _KPICard({
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 245,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFCBD5E1), width: 1.5),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 26),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                      color: Color(0xFF374151),
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    )),
                const SizedBox(height: 4),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 22,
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

class _StockMovementsTab extends StatelessWidget {
  const _StockMovementsTab();

  @override
  Widget build(BuildContext context) {
    final store = context.watch<POSStore>();
    final moves = store.stockMovements;
    if (moves.isEmpty) {
      return const Center(
        child: Text(
          'No purchases, manual adjustments, or wastage logged yet.\nUse "Stock / Wastage" on any item in Drinks & Dishes Stock.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 16, color: Color(0xFF475569)),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Stock-In, Adjustments & Wastage Ledger',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: Color(0xFF111827),
            ),
          ),
          const SizedBox(height: 14),
          Expanded(
            child: ListView.separated(
              itemCount: moves.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (_, idx) {
                final m = moves[idx];
                final isPositive = m.deltaAmount >= 0;
                return Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFCBD5E1)),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: isPositive
                              ? const Color(0xFFDCFCE7)
                              : const Color(0xFFFEE2E2),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          m.movementType,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: isPositive
                                ? const Color(0xFF15803D)
                                : const Color(0xFFC62828),
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              m.productName,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 16,
                                color: Color(0xFF111827),
                              ),
                            ),
                            Text(
                              '${m.reason}${m.invoiceNo.isNotEmpty ? ' • Invoice: ${m.invoiceNo}' : ''} • By ${m.actor} at ${DateFormat('dd MMM, hh:mm a').format(m.createdAt)}',
                              style: const TextStyle(
                                fontSize: 13,
                                color: Color(0xFF475569),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        '${isPositive ? '+' : ''}${m.deltaAmount} ${m.unit}',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: isPositive
                              ? const Color(0xFF15803D)
                              : const Color(0xFFC62828),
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
