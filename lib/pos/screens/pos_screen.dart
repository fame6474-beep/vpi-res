import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/models.dart' as hotel_models;
import '../models/models.dart';
import '../state/pos_store.dart';
import '../widgets/admin_feature_control_panel.dart';
import '../widgets/menu_manager_dialog.dart';
import '../widgets/receipt_dialog.dart';

class POSScreen extends StatelessWidget {
  const POSScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final isWide = width >= 900;
        if (isWide) {
          final cartFlex = width < 1240 ? 3 : 2;
          return Row(
            children: [
              const Expanded(flex: 5, child: ProductGrid()),
              const VerticalDivider(
                  width: 1.5, thickness: 1.5, color: Color(0xFFCBD5E1)),
              Expanded(flex: cartFlex, child: const CartSection()),
            ],
          );
        }
        return const DefaultTabController(
          length: 2,
          child: Column(
            children: [
              TabBar(
                tabs: [
                  Tab(icon: Icon(Icons.grid_view), text: 'Catalog'),
                  Tab(icon: Icon(Icons.receipt_long), text: 'Current Order'),
                ],
              ),
              Expanded(
                child: TabBarView(
                  children: [
                    ProductGrid(),
                    CartSection(),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class ProductGrid extends StatefulWidget {
  const ProductGrid({super.key});

  @override
  State<ProductGrid> createState() => _ProductGridState();
}

class _ProductGridState extends State<ProductGrid> {
  String _tableFilter = 'All'; // 'All' | 'Occupied' | 'Available'

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final store = context.read<POSStore>();
      if (store.waiterFloorMode && store.storeProfile.roomChargeEnabled) {
        store.refreshInHouseRooms(silent: true);
      }
    });
  }

  Future<void> _openTableCustomerChoiceDialog(
    BuildContext context,
    POSStore store,
    String table,
  ) async {
    final openOrders = store.openOrdersForTable(table);
    final zoneLabel = store.tableSectionZone(table);
    final guestCtrl = TextEditingController();
    const barDarkGold = Color(0xFFB45309);
    const restRed = Color(0xFFC62828);

    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Row(
            children: [
              const Icon(Icons.table_restaurant, color: barDarkGold),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Table $table',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      zoneLabel,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF475569),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    '1. Add Dish to Currently Eating',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF92400E),
                    ),
                  ),
                  const SizedBox(height: 6),
                  if (openOrders.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFCBD5E1)),
                      ),
                      child: Text(
                        'No guests currently eating on $table yet.',
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: Color(0xFF64748B),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    )
                  else
                    ...openOrders.map((o) {
                      final itemsQty = o.items.fold<int>(
                        0,
                        (s, i) => s + ((i['quantity'] as num?)?.toInt() ?? 1),
                      );
                      final mins = DateTime.now().difference(o.createdAt).inMinutes;
                      final guestTag = o.guestName.trim().isNotEmpty
                          ? ' • ${o.guestName.trim()}'
                          : '';
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () {
                            store.selectExistingOpenOrder(o);
                            Navigator.pop(ctx);
                          },
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEF3C7),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: barDarkGold, width: 1.5),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.restaurant,
                                    color: barDarkGold, size: 22),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Add to Currently Eating (${o.tableNumber})',
                                        style: const TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w800,
                                          color: Color(0xFF111827),
                                        ),
                                      ),
                                      Text(
                                        '${o.id}$guestTag • $itemsQty item(s) • ${mins}m ago',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: Color(0xFF78350F),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Text(
                                  '₹${o.total.toStringAsFixed(0)}',
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                    color: restRed,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }),
                  const SizedBox(height: 14),
                  const Divider(),
                  const SizedBox(height: 10),
                  const Text(
                    '2. Or Start Order for a New Customer',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF15803D),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: guestCtrl,
                    decoration: InputDecoration(
                      labelText: 'Customer / Party Name (Optional)',
                      hintText: openOrders.isEmpty
                          ? 'Leave blank for $table'
                          : 'Creates a separate bill on $table',
                      isDense: true,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF15803D),
                      foregroundColor: Colors.white,
                      minimumSize: const Size(double.infinity, 48),
                    ),
                    onPressed: () {
                      store.startNewCustomerOnTable(
                        table,
                        guestName: guestCtrl.text.trim(),
                      );
                      Navigator.pop(ctx);
                    },
                    icon: const Icon(Icons.person_add_alt_1),
                    label: Text(
                      openOrders.isEmpty
                          ? 'New Customer • Start Order ($table)'
                          : 'New Customer • Separate Bill ($table)',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  if (openOrders.isEmpty) ...[
                    const SizedBox(height: 6),
                    TextButton.icon(
                      onPressed: () {
                        store.selectTableOrder(table, openFloor: false);
                        Navigator.pop(ctx);
                      },
                      icon: const Icon(Icons.menu_book, size: 17, color: barDarkGold),
                      label: const Text('Just Select Table & Open Menu'),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
          ],
        ),
      );
    } finally {
      guestCtrl.dispose();
    }
  }

  void _openAddEditDishDialog(BuildContext context, POSStore store,
          {Product? existing}) =>
      MenuManagerPanel.openItemEditor(context, store, existing: existing);

  Future<void> _openAssignWaiterDialog(
      BuildContext context, POSStore store, String table) async {
    final waiterCtrl =
        TextEditingController(text: store.assignedWaiterForTable(table));
    final waiterSuggestions = [
      ...store.staffAccounts.map((u) => u.name),
      'Unassigned',
    ];
    try {
      await showDialog(
        context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Assign Waiter • $table'),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: waiterCtrl,
                decoration: const InputDecoration(
                  labelText: 'Waiter / Steward Name',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: waiterSuggestions.map((w) {
                  return ActionChip(
                    label: Text(w, style: const TextStyle(fontSize: 12)),
                    onPressed: () {
                      waiterCtrl.text = w == 'Unassigned' ? '' : w;
                    },
                  );
                }).toList(),
              ),
            ],
          ),
        ),
        actions: [
          OutlinedButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              await store.assignTableWaiter(table, waiterCtrl.text.trim());
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Save Waiter'),
          ),
        ],
      ),
    );
    } finally {
      waiterCtrl.dispose();
    }
  }

  void _openTransferMergeDialog(BuildContext context, POSStore store,
      {String? initialFrom}) {
    final openTables = store.openOrders.map((o) => o.tableNumber).toList();
    if (openTables.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No active occupied tables right now to shift or merge.'),
        ),
      );
      return;
    }
    String fromTable = initialFrom != null && openTables.contains(initialFrom)
        ? initialFrom
        : openTables.first;
    final candidates =
        store.allTables.where((t) => t != fromTable).toList();
    String toTable = candidates.isNotEmpty ? candidates.first : fromTable;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final targetOpen = store.openOrderForTable(toTable);
          final isMerge = targetOpen != null;
          return AlertDialog(
            title: const Text('Shift / Merge Running Table (Bar <-> Dining)'),
            content: SizedBox(
              width: 400,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: fromTable,
                    decoration: const InputDecoration(
                      labelText: 'From Active Table / Tab',
                      border: OutlineInputBorder(),
                    ),
                    items: openTables
                        .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                        .toList(),
                    onChanged: (v) {
                      if (v == null) return;
                      setDlg(() {
                        fromTable = v;
                        final nextList =
                            store.allTables.where((t) => t != v).toList();
                        if (!nextList.contains(toTable) && nextList.isNotEmpty) {
                          toTable = nextList.first;
                        }
                      });
                    },
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: toTable,
                    decoration: const InputDecoration(
                      labelText: 'To Target Table (Bar or Dining)',
                      border: OutlineInputBorder(),
                    ),
                    items: store.allTables
                        .where((t) => t != fromTable)
                        .map((t) {
                          final o = store.openOrderForTable(t);
                          return DropdownMenuItem(
                            value: t,
                            child: Text(o != null
                                ? '$t (Occupied ₹${o.total.toStringAsFixed(0)} — MERGE)'
                                : '$t (Free — SHIFT)'),
                          );
                        })
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setDlg(() => toTable = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: isMerge
                          ? const Color(0xFFFEF3C7)
                          : const Color(0xFFDCFCE7),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      isMerge
                          ? 'Target $toTable already has a running bill (₹${targetOpen.total.toStringAsFixed(0)}). Items & KOTs will MERGE into $toTable.'
                          : 'Target $toTable is free. All items & KOTs will SHIFT cleanly to $toTable.',
                      style: const TextStyle(
                          fontSize: 12.5, fontWeight: FontWeight.w700),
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
                style: ElevatedButton.styleFrom(
                  backgroundColor: isMerge
                      ? const Color(0xFFB45309)
                      : const Color(0xFFC62828),
                  foregroundColor: Colors.white,
                ),
                onPressed: () async {
                  Navigator.pop(ctx);
                  await store.transferTable(fromTable, toTable);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(isMerge
                            ? 'Merged $fromTable into $toTable!'
                            : 'Shifted order from $fromTable to $toTable!'),
                      ),
                    );
                  }
                },
                child: Text(isMerge ? 'Merge Bills' : 'Shift Table'),
              ),
            ],
          );
        },
      ),
    );
  }

  bool _isThirtyMlSpirit(Product product) =>
      product.section != 'restaurant' &&
      product.unit == 'ml' &&
      product.deductionPerUnit == 30;

  String _pourOptionLabel(int ml) {
    switch (ml) {
      case 60:
        return 'Large 60ml';
      case 90:
        return '90ml Triple';
      case 750:
        return 'Full Bottle 750ml';
      default:
        return '';
    }
  }

  void _quickAddProduct(
    BuildContext context,
    POSStore store,
    Product product, {
    int? pourMl,
    int qty = 1,
  }) {
    final targetPour = pourMl ?? (_isThirtyMlSpirit(product) ? store.quickPourMl : null);
    final selectedOpt = targetPour != null ? _pourOptionLabel(targetPour) : '';
    final priceOverride = targetPour != null ? store.pourPrice(product, targetPour) : null;
    bool ok = true;
    for (int i = 0; i < qty; i++) {
      ok = store.addToCart(
        product,
        selectedOption: selectedOpt,
        priceOverride: priceOverride,
      );
      if (!ok) break;
    }
    if (!ok && store.lastStockWarning != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFFC62828),
          content: Text(store.lastStockWarning!),
        ),
      );
    }
  }

  Widget _quickPourPill(
    BuildContext context,
    POSStore store,
    Product product,
    int ml, {
    required Color bg,
    required Color border,
    required Color fg,
  }) {
    return InkWell(
      onTap: () => _quickAddProduct(context, store, product, pourMl: ml),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: border),
        ),
        child: Text(
          '+${ml}ml ₹${store.pourPrice(product, ml).toStringAsFixed(0)}',
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w800,
            color: fg,
          ),
        ),
      ),
    );
  }

  Future<void> _openOptionsNoteDialog(
      BuildContext context, POSStore store, Product product) async {
    final noteCtrl = TextEditingController();
    final isSpirits = product.category == 'Spirits';
    final isBarDrink = (product.section == 'bar' &&
            product.category != 'Nuts & Snacks' &&
            product.type != 'food') ||
        product.type == 'bar';
    final basePrice = store.effectivePriceForProduct(product);

    final List<Map<String, dynamic>> opts = product.customModifiers.isNotEmpty
        ? [
            if (!product.customModifiers.any(
                (m) => (m['label']?.toString() ?? '').startsWith('Regular')))
              {'label': 'Regular', 'price': basePrice},
            ...product.customModifiers.map((m) {
              final rawP = ((m['price'] as num?)?.toDouble() ?? product.price) +
                  store.venueAlcoholSurchargeForProduct(product);
              final effModP = store.isHappyHourNow &&
                      store.isAlcoholPriceEligible(product)
                  ? (rawP *
                          ((100 - store.storeProfile.happyHourDiscountPercent)
                                  .clamp(0, 100) /
                              100.0))
                      .roundToDouble()
                  : rawP;
              return {
                'label': m['label']?.toString() ?? 'Variant',
                'price': effModP,
              };
            }),
          ]
        : isSpirits
            ? [
                {'label': 'Regular 30ml', 'price': store.pourPrice(product, 30)},
                {'label': 'Large 60ml', 'price': store.pourPrice(product, 60)},
                {'label': '90ml Triple', 'price': store.pourPrice(product, 90)},
                {
                  'label': 'Full Bottle 750ml',
                  'price': store.pourPrice(product, 750),
                },
              ]
            : isBarDrink
                ? [
                    {'label': 'Regular Serve', 'price': basePrice},
                    {
                      'label': 'Pitcher / Double',
                      'price': (basePrice * 1.8).roundToDouble(),
                    },
                  ]
                : [
                    {'label': 'Regular', 'price': basePrice},
                    {
                      'label': 'Half Portion',
                      'price': (basePrice * 0.6).roundToDouble(),
                    },
                    {
                      'label': 'Family Portion',
                      'price': (basePrice * 1.75).roundToDouble(),
                    },
                  ];

    String selectedOpt = opts.first['label'] as String;
    double selectedPrice = opts.first['price'] as double;
    String selectedMixer = 'None';
    String selectedIce = 'Regular Ice';
    String selectedGarnish = 'None';
    String selectedSpice = 'Medium';
    final Set<String> selectedCooking = {};

    const mixers = [
      'None',
      'Club Soda',
      'Tonic Water',
      'Coca Cola',
      'Ginger Ale',
      'Sprite',
      'Plain Water',
    ];
    const iceOptions = [
      'Neat',
      'On the Rocks',
      'Regular Ice',
      'Less Ice',
      'No Ice',
    ];
    const garnishes = ['None', 'Lemon', 'Fresh Mint', 'Olives', 'Salt Rim'];
    const spiceLevels = ['Mild', 'Medium', 'Spicy', 'Extra Spicy'];
    const cookInstr = [
      'No Onion/Garlic',
      'Less Oil',
      'Extra Gravy',
      'Well Done',
      'Separate Packing',
    ];

    try {
      await showDialog(
        context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: Text(product.name),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (product.allergens.isNotEmpty) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      margin: const EdgeInsets.only(bottom: 10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEE2E2),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFC62828)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.warning_amber_rounded,
                              size: 16, color: Color(0xFFC62828)),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Allergens: ${product.allergens.join(', ')}',
                              style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF991B1B)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const Text('Select Size / Portion',
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF374151))),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: opts.map((o) {
                      final label = o['label'] as String;
                      final p = o['price'] as double;
                      final sel = selectedOpt == label;
                      return ChoiceChip(
                        label: Text('$label • ₹${p.toStringAsFixed(0)}'),
                        selected: sel,
                        showCheckmark: false,
                        selectedColor: const Color(0xFFFFC107),
                        labelStyle: TextStyle(
                          fontSize: 13,
                          fontWeight: sel ? FontWeight.w800 : FontWeight.w600,
                          color: const Color(0xFF111827),
                        ),
                        onSelected: (_) => setDlgState(() {
                          selectedOpt = label;
                          selectedPrice = p;
                        }),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),
                  if (isBarDrink) ...[
                    const Text('Ice / Pour Style',
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF374151))),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: iceOptions
                          .map((ice) => ChoiceChip(
                                label:
                                    Text(ice, style: const TextStyle(fontSize: 12)),
                                selected: selectedIce == ice,
                                selectedColor: const Color(0xFFFEF3C7),
                                onSelected: (_) =>
                                    setDlgState(() => selectedIce = ice),
                              ))
                          .toList(),
                    ),
                    const SizedBox(height: 10),
                    const Text('Mixer / Chaser',
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF374151))),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: mixers
                          .map((m) => ChoiceChip(
                                label: Text(m, style: const TextStyle(fontSize: 12)),
                                selected: selectedMixer == m,
                                selectedColor: const Color(0xFFFEF3C7),
                                onSelected: (_) =>
                                    setDlgState(() => selectedMixer = m),
                              ))
                          .toList(),
                    ),
                    const SizedBox(height: 10),
                    const Text('Garnish',
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF374151))),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: garnishes
                          .map((g) => ChoiceChip(
                                label: Text(g,
                                    style: const TextStyle(fontSize: 12)),
                                selected: selectedGarnish == g,
                                selectedColor: const Color(0xFFFEF3C7),
                                onSelected: (_) =>
                                    setDlgState(() => selectedGarnish = g),
                              ))
                          .toList(),
                    ),
                  ] else ...[
                    const Text('Spice Level',
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF374151))),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: spiceLevels
                          .map((sp) => ChoiceChip(
                                label:
                                    Text(sp, style: const TextStyle(fontSize: 12)),
                                selected: selectedSpice == sp,
                                selectedColor: const Color(0xFFFEE2E2),
                                onSelected: (_) =>
                                    setDlgState(() => selectedSpice = sp),
                              ))
                          .toList(),
                    ),
                    const SizedBox(height: 10),
                    const Text('Kitchen Instructions',
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF374151))),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: cookInstr.map((inst) {
                        final has = selectedCooking.contains(inst);
                        return FilterChip(
                          label:
                              Text(inst, style: const TextStyle(fontSize: 12)),
                          selected: has,
                          onSelected: (v) => setDlgState(() {
                            if (v) {
                              selectedCooking.add(inst);
                            } else {
                              selectedCooking.remove(inst);
                            }
                          }),
                        );
                      }).toList(),
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextField(
                    controller: noteCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Additional Note for Bar / Kitchen',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFC62828),
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                final parts = <String>[];
                if (isBarDrink) {
                  parts.add(selectedIce);
                  if (selectedMixer != 'None') parts.add('Mixer: $selectedMixer');
                  if (selectedGarnish != 'None') {
                    parts.add('Garnish: $selectedGarnish');
                  }
                } else {
                  if (selectedSpice != 'Medium') parts.add('Spice: $selectedSpice');
                  if (selectedCooking.isNotEmpty) {
                    parts.add(selectedCooking.join(', '));
                  }
                }
                if (noteCtrl.text.trim().isNotEmpty) {
                  parts.add(noteCtrl.text.trim());
                }
                final ok = store.addToCart(
                  product,
                  selectedOption: selectedOpt == 'Regular' ||
                          selectedOpt == 'Regular 30ml' ||
                          selectedOpt == 'Regular Serve'
                      ? ''
                      : selectedOpt,
                  priceOverride: selectedPrice,
                  note: parts.join(' • '),
                );
                Navigator.pop(ctx);
                if (!ok && store.lastStockWarning != null) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      backgroundColor: const Color(0xFFC62828),
                      content: Text(store.lastStockWarning!),
                    ),
                  );
                }
              },
              child: Text('Add • ₹${selectedPrice.toStringAsFixed(0)}'),
            ),
          ],
        ),
      ),
    );
    } finally {
      noteCtrl.dispose();
    }
  }

  Widget _buildMenuSearchField(BuildContext context) {
    return TextField(
      onChanged: (val) => context.read<POSStore>().setSearchQuery(val),
      style: const TextStyle(fontSize: 15, color: Color(0xFF111827)),
      decoration: const InputDecoration(
        hintText: 'Search menu items...',
        prefixIcon: Icon(Icons.search, color: Color(0xFF374151), size: 22),
        isDense: true,
      ),
    );
  }

  Widget _buildDietaryToggle(POSStore store, Color restRed) {
    return SegmentedButton<String>(
      segments: [
        const ButtonSegment(value: 'All', label: Text('All')),
        const ButtonSegment(
          value: 'Veg',
          icon: Icon(Icons.circle, size: 13, color: Color(0xFF15803D)),
          label: Text('Veg'),
        ),
        ButtonSegment(
          value: 'Non-Veg',
          icon: Icon(Icons.circle, size: 13, color: restRed),
          label: const Text('Non-Veg'),
        ),
      ],
      selected: {store.restaurantDietaryFilter},
      onSelectionChanged: (val) => store.setRestaurantDietaryFilter(val.first),
    );
  }

  Widget _buildMenuFiltersAndAlerts(
    BuildContext context,
    POSStore store, {
    required bool isSmallMobile,
    required double hPad,
    required bool isBar,
    required bool isAllMenu,
    required bool allowBar,
    required bool includeCompactControls,
    required StoreProfile profile,
    required Color barGold,
    required Color barDarkGold,
    required Color restRed,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (includeCompactControls)
          Padding(
            padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!isBar || isAllMenu) ...[
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: _buildDietaryToggle(store, restRed),
                  ),
                  const SizedBox(height: 6),
                ],
                _buildMenuSearchField(context),
              ],
            ),
          ),
        Padding(
          padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 5,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text(
                    'Outlet:',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF334155),
                    ),
                  ),
                  ...[
                    (
                      'local_bar',
                      isSmallMobile ? 'Reg. Bar' : profile.localBarName,
                      isSmallMobile ? '' : 'Base',
                      Icons.local_bar
                    ),
                    (
                      'restaurant_1',
                      isSmallMobile ? 'Exe. Bar' : profile.restaurant1Name,
                      isSmallMobile
                          ? '+₹${profile.restaurantAlcoholSurcharge.toStringAsFixed(0)}'
                          : '+₹${profile.restaurantAlcoholSurcharge.toStringAsFixed(0)} Alc',
                      Icons.local_bar_outlined
                    ),
                    (
                      'restaurant_2',
                      isSmallMobile ? 'Rest.' : profile.restaurant2Name,
                      isSmallMobile
                          ? '+₹${profile.restaurantAlcoholSurcharge.toStringAsFixed(0)}'
                          : '+₹${profile.restaurantAlcoholSurcharge.toStringAsFixed(0)} Alc',
                      Icons.restaurant_menu
                    ),
                  ].map((v) {
                    final sel = store.activeVenue == v.$1;
                    final isRestOutlet = v.$1 != 'local_bar';
                    final chipText = v.$3.isEmpty ? v.$2 : '${v.$2} (${v.$3})';
                    return ChoiceChip(
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      padding: EdgeInsets.symmetric(
                          horizontal: isSmallMobile ? 5 : 6),
                      avatar: Icon(
                        v.$4,
                        size: 14,
                        color: sel
                            ? (isRestOutlet
                                ? Colors.white
                                : const Color(0xFF111827))
                            : const Color(0xFF475569),
                      ),
                      label: Text(chipText),
                      selected: sel,
                      showCheckmark: false,
                      backgroundColor: Colors.white,
                      selectedColor: isRestOutlet ? restRed : barGold,
                      side: BorderSide(
                        color: sel
                            ? (isRestOutlet ? restRed : barDarkGold)
                            : const Color(0xFF94A3B8),
                        width: 1.5,
                      ),
                      labelStyle: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: sel && isRestOutlet
                            ? Colors.white
                            : const Color(0xFF111827),
                      ),
                      onSelected: (_) => store.setActiveVenue(v.$1),
                    );
                  }),
                  if (profile.roomChargeEnabled)
                    ChoiceChip(
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      padding: EdgeInsets.symmetric(
                          horizontal: isSmallMobile ? 5 : 6),
                      avatar: Icon(
                        Icons.king_bed_outlined,
                        size: 14,
                        color: store.orderType == PosOrderType.room
                            ? Colors.white
                            : const Color(0xFF1D4ED8),
                      ),
                      label: Text(
                        store.orderType == PosOrderType.room &&
                                store.roomNumber.trim().isNotEmpty
                            ? 'Room ${store.roomNumber}'
                            : 'Room Service',
                      ),
                      selected: store.orderType == PosOrderType.room,
                      showCheckmark: false,
                      backgroundColor: Colors.white,
                      selectedColor: const Color(0xFF1D4ED8),
                      side: BorderSide(
                        color: store.orderType == PosOrderType.room
                            ? const Color(0xFF1E40AF)
                            : const Color(0xFF93C5FD),
                        width: 1.5,
                      ),
                      labelStyle: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: store.orderType == PosOrderType.room
                            ? Colors.white
                            : const Color(0xFF1E3A8A),
                      ),
                      onSelected: (_) => store.openFloorForRooms(),
                    ),
                ],
              ),
              if (allowBar &&
                  (store.activeSection == 'bar' ||
                      store.showAllSectionsInMenu)) ...[
                const SizedBox(height: 5),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      const Text(
                        'Tap Pour:',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF334155),
                        ),
                      ),
                      const SizedBox(width: 6),
                      ...[30, 60, 90, 750].map((ml) {
                        final sel = store.quickPourMl == ml;
                        return Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            visualDensity: VisualDensity.compact,
                            materialTapTargetSize:
                                MaterialTapTargetSize.shrinkWrap,
                            padding: const EdgeInsets.symmetric(horizontal: 7),
                            label: Text(
                                ml == 750 ? '750ml Bottle' : '${ml}ml'),
                            selected: sel,
                            showCheckmark: false,
                            backgroundColor: Colors.white,
                            selectedColor: const Color(0xFFFEF3C7),
                            side: BorderSide(
                              color: sel
                                  ? barDarkGold
                                  : const Color(0xFFCBD5E1),
                              width: sel ? 1.8 : 1.2,
                            ),
                            labelStyle: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: sel
                                  ? const Color(0xFF92400E)
                                  : const Color(0xFF334155),
                            ),
                            onSelected: (_) => store.setQuickPourMl(ml),
                          ),
                        );
                      }),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        Builder(
          builder: (context) {
            final sectionAlerts = store.allProducts
                .where((p) =>
                    p.isAvailable &&
                    (store.showAllSectionsInMenu ||
                        p.section == store.activeSection) &&
                    (p.isOutOfStock || p.isLowStock || p.isImminentLowStock))
                .toList();
            final includeRaw =
                store.showAllSectionsInMenu || store.activeSection != 'bar';
            final rawAlerts =
                includeRaw ? store.lowRawMaterials : const <RawMaterial>[];
            final sectionTotal = sectionAlerts.length + rawAlerts.length;
            if (sectionTotal == 0) return const SizedBox.shrink();
            final hasCritical =
                sectionAlerts.any((p) => p.isOutOfStock || p.isLowStock) ||
                    rawAlerts.any((r) => r.currentStock <= r.reorderThreshold);
            final prodPreview = sectionAlerts
                .take(3)
                .map((p) =>
                    '${p.name.replaceAll(' 30ml', '')} (${p.isOutOfStock ? '0' : '${p.stockLeft}${p.unit}'})')
                .toList();
            if (prodPreview.length < 3) {
              for (final r in rawAlerts.take(3 - prodPreview.length)) {
                prodPreview.add(
                    '${r.name} (${r.currentStock.toStringAsFixed(0)}${r.unit})');
              }
            }
            final preview = prodPreview.join(' • ');
            final extraRawNote = !includeRaw && store.lowRawMaterials.isNotEmpty
                ? ' (+${store.lowRawMaterials.length} Raw)'
                : '';
            final bool isMobileScreen =
                MediaQuery.of(context).size.width < 600;
            return Container(
              width: double.infinity,
              margin: EdgeInsets.fromLTRB(hPad, 0, hPad, 8),
              padding: EdgeInsets.symmetric(
                horizontal: isMobileScreen ? 10 : 12,
                vertical: 8,
              ),
              decoration: BoxDecoration(
                color: hasCritical
                    ? const Color(0xFFFEF2F2)
                    : const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: hasCritical
                      ? const Color(0xFFC62828)
                      : const Color(0xFFD97706),
                  width: 1.5,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    size: isMobileScreen ? 17 : 19,
                    color: hasCritical
                        ? const Color(0xFFC62828)
                        : const Color(0xFFB45309),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isMobileScreen
                          ? '${store.showAllSectionsInMenu ? 'ALL' : store.activeSection.toUpperCase()} STOCK ALERTS ($sectionTotal${!includeRaw && store.lowRawMaterials.isNotEmpty ? ' • +${store.lowRawMaterials.length} Raw' : ''})\n$preview${sectionTotal > 3 ? ' +${sectionTotal - 3} more' : ''}'
                          : '${store.showAllSectionsInMenu ? 'ALL' : store.activeSection.toUpperCase()} STOCK ALERTS ($sectionTotal$extraRawNote): $preview${sectionTotal > 3 ? ' +${sectionTotal - 3} more' : ''}',
                      maxLines: isMobileScreen ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: isMobileScreen ? 11.5 : 12.5,
                        fontWeight: FontWeight.w800,
                        color: hasCritical
                            ? const Color(0xFFB91C1C)
                            : const Color(0xFF92400E),
                      ),
                    ),
                  ),
                  if (store.currentUser?.role.canViewStock == true &&
                      store.storeProfile.inventoryEnabled)
                    TextButton(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.symmetric(
                          horizontal: isMobileScreen ? 6 : 8,
                        ),
                      ),
                      onPressed: () => store.setNavKey('stock'),
                      child: Text(
                        isMobileScreen
                            ? 'Restock'
                            : (store.storeProfile.aiStockScanEnabled
                                ? 'Restock / AI Scan'
                                : 'Restock Stock'),
                        style: TextStyle(
                          fontSize: isMobileScreen ? 11.5 : 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildCategoriesStrip(
    BuildContext context,
    POSStore store, {
    required double hPad,
    required bool isBar,
    required Color barGold,
    required Color barDarkGold,
    required Color restRed,
  }) {
    return SizedBox(
      height: 40,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: hPad),
        itemCount: store.currentCategories.length,
        itemBuilder: (context, index) {
          final cat = store.currentCategories[index];
          final isSelected = store.selectedCategory == cat;
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              visualDensity: VisualDensity.compact,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              label: Text(cat),
              selected: isSelected,
              showCheckmark: false,
              backgroundColor: Colors.white,
              selectedColor: isBar ? barGold : restRed,
              side: BorderSide(
                color: isSelected
                    ? (isBar ? barDarkGold : restRed)
                    : const Color(0xFF94A3B8),
                width: 1.5,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              labelStyle: TextStyle(
                fontSize: 13.5,
                color: isSelected
                    ? (isBar ? const Color(0xFF111827) : Colors.white)
                    : const Color(0xFF111827),
                fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
              ),
              onSelected: (_) => context.read<POSStore>().setCategory(cat),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<POSStore>();
    final mediaSize = MediaQuery.of(context).size;
    final width = mediaSize.width;
    final isSmallMobile = width < 560;
    final hPad = isSmallMobile ? 12.0 : 20.0;
    const barGold = Color(0xFFFFC107);
    const barDarkGold = Color(0xFFB45309);
    const restRed = Color(0xFFC62828);
    final isAllMenu = store.showAllSectionsInMenu;
    final isBar = !isAllMenu && store.activeSection == 'bar';
    final userRole = store.currentUser?.role;
    final showFloor = store.waiterFloorMode;
    final compactMenuScroll =
        !showFloor && (isSmallMobile || mediaSize.height < 720);
    final canEditMenu = userRole?.canManageInventory ?? false;
    final profile = store.storeProfile;
    final allowBar = profile.barBillingEnabled && (userRole?.canAccessBar ?? true);
    final allowRest =
        profile.kitchenBillingEnabled && (userRole?.canAccessRestaurant ?? true);
    final bothBillingDisabled = !allowBar && !allowRest;

    if (bothBillingDisabled) {
      return Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 460),
          margin: const EdgeInsets.all(24),
          padding: const EdgeInsets.all(28),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFFCA5A5), width: 1.5),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: const [
              Icon(Icons.pause_circle_outline,
                  size: 54, color: Color(0xFFC62828)),
              SizedBox(height: 14),
              Text(
                'Counter Billing Turned Off by Admin',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF111827),
                ),
              ),
              SizedBox(height: 8),
              Text(
                'Both Kitchen / Restaurant Billing and Bar Drinks Billing are currently disabled by the Hotel Admin. Past Bills & Reports remain accessible.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14.5, color: Color(0xFF475569)),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 6),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              if (allowBar && allowRest)
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFF94A3B8), width: 1.5),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        InkWell(
                          onTap: () {
                            store.setActiveSection('all');
                            store.setWaiterFloorMode(false);
                          },
                          borderRadius: BorderRadius.circular(9),
                          child: Container(
                            padding: EdgeInsets.symmetric(
                                horizontal: isSmallMobile ? 9 : 12, vertical: 9),
                            decoration: BoxDecoration(
                              color: isAllMenu ? const Color(0xFF1E293B) : Colors.white,
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.apps,
                                    size: 17,
                                    color: isAllMenu
                                        ? Colors.white
                                        : const Color(0xFF111827)),
                                const SizedBox(width: 5),
                                Text(
                                  'All',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: isAllMenu ? FontWeight.w800 : FontWeight.w700,
                                    color: isAllMenu
                                        ? Colors.white
                                        : const Color(0xFF111827),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        InkWell(
                          onTap: () {
                            store.navigateToSection('bar');
                            store.setWaiterFloorMode(false);
                          },
                          borderRadius: BorderRadius.circular(9),
                          child: Container(
                            padding: EdgeInsets.symmetric(
                                horizontal: isSmallMobile ? 10 : 14, vertical: 9),
                            decoration: BoxDecoration(
                              color: isBar ? barGold : Colors.white,
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.local_bar,
                                    size: 18, color: Color(0xFF111827)),
                                const SizedBox(width: 6),
                                Text(
                                  isSmallMobile ? 'Drinks' : 'Bar Drinks',
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: isBar ? FontWeight.w800 : FontWeight.w700,
                                    color: const Color(0xFF111827),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        InkWell(
                          onTap: () {
                            store.navigateToSection('restaurant');
                            store.setWaiterFloorMode(false);
                          },
                          borderRadius: BorderRadius.circular(9),
                          child: Container(
                            padding: EdgeInsets.symmetric(
                                horizontal: isSmallMobile ? 10 : 14, vertical: 9),
                            decoration: BoxDecoration(
                              color: (!isBar && !isAllMenu) ? restRed : Colors.white,
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.restaurant,
                                    size: 18,
                                    color: (!isBar && !isAllMenu)
                                        ? Colors.white
                                        : const Color(0xFF111827)),
                                const SizedBox(width: 6),
                                Text(
                                  isSmallMobile ? 'Food' : 'Food Menu',
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: (!isBar && !isAllMenu)
                                        ? FontWeight.w800
                                        : FontWeight.w700,
                                    color: (!isBar && !isAllMenu)
                                        ? Colors.white
                                        : const Color(0xFF111827),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: isBar ? barGold : restRed,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        isBar ? Icons.local_bar : Icons.restaurant,
                        size: 18,
                        color: isBar ? const Color(0xFF111827) : Colors.white,
                      ),
                      const SizedBox(width: 8),
                    Text(
                      isBar
                          ? (profile.kitchenBillingEnabled
                              ? 'Bar Counter'
                              : 'Bar Drinks Only (Kitchen Billing OFF)')
                          : (profile.barBillingEnabled
                              ? 'Restaurant & Dining'
                              : 'Food Menu Only (Bar Billing OFF)'),
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 13.5,
                        color: isBar ? const Color(0xFF111827) : Colors.white,
                      ),
                    ),
                    ],
                  ),
                ),
              if (profile.tableServiceEnabled || profile.roomChargeEnabled)
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    foregroundColor: const Color(0xFF111827),
                    backgroundColor:
                        showFloor ? barGold : const Color(0xFFFEF3C7),
                    side: const BorderSide(color: barDarkGold, width: 1.5),
                    minimumSize: const Size(0, 44),
                  ),
                  onPressed: () {
                    if (!showFloor) {
                      store.refreshInHouseRooms(silent: true);
                    }
                    store.setWaiterFloorMode(!showFloor);
                  },
                  icon: const Icon(Icons.table_restaurant, size: 18),
                  label: Text(
                    showFloor
                        ? 'Back to Menu'
                        : (profile.tableServiceEnabled
                            ? 'Tables (${store.openOrders.length})'
                            : 'Rooms (${store.openOrders.length})'),
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                  ),
                ),
              if (store.currentUser?.role == UserRole.admin)
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF1E3A8A),
                    backgroundColor: const Color(0xFFEFF6FF),
                    side: const BorderSide(color: Color(0xFF2563EB), width: 1.5),
                    minimumSize: const Size(0, 38),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  onPressed: () => AdminFeatureControlPanel.showModal(context),
                  icon: const Icon(Icons.toggle_on, size: 18),
                  label: const Text(
                    'Feature ON/OFF',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                  ),
                ),
              if ((isBar || isAllMenu) && !showFloor && profile.happyHourOverrideEnabled)
                FilterChip(
                  avatar: Icon(
                    Icons.local_offer,
                    size: 18,
                    color: store.isHappyHourNow
                        ? const Color(0xFF111827)
                        : barDarkGold,
                  ),
                  label: Text(
                    store.isHappyHourNow
                        ? 'Happy Hour ON (-${store.storeProfile.happyHourDiscountPercent.toStringAsFixed(0)}%)'
                        : 'Happy Hour (-${store.storeProfile.happyHourDiscountPercent.toStringAsFixed(0)}%)',
                  ),
                  selected: store.isHappyHourNow,
                  showCheckmark: false,
                  selectedColor: barGold,
                  backgroundColor: Colors.white,
                  side: BorderSide(
                    color: store.isHappyHourNow
                        ? barDarkGold
                        : const Color(0xFF94A3B8),
                    width: 1.5,
                  ),
                  labelStyle: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF111827),
                  ),
                  onSelected: (v) => store.toggleHappyHour(v),
                ),
              if (canEditMenu && !showFloor) ...[
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFB45309),
                    backgroundColor: const Color(0xFFFEF3C7),
                    side: const BorderSide(color: Color(0xFFB45309), width: 1.5),
                    minimumSize: const Size(0, 38),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  onPressed: () => MenuManagerPanel.showModal(context),
                  icon: const Icon(Icons.menu_book, size: 17),
                  label: const Text('Menu', style: TextStyle(fontSize: 12.5)),
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: restRed,
                    backgroundColor: Colors.white,
                    side: const BorderSide(color: restRed, width: 1.5),
                    minimumSize: const Size(0, 38),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  onPressed: () => _openAddEditDishDialog(context, store),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Add', style: TextStyle(fontSize: 12.5)),
                ),
              ],
              if ((!isBar || isAllMenu) && !showFloor && !compactMenuScroll)
                _buildDietaryToggle(store, restRed),
              if (!showFloor && !compactMenuScroll)
                SizedBox(
                  width: isSmallMobile ? double.infinity : 220,
                  child: _buildMenuSearchField(context),
                ),
            ],
          ),
        ),

        if (!showFloor && !compactMenuScroll)
          _buildMenuFiltersAndAlerts(
            context,
            store,
            isSmallMobile: isSmallMobile,
            hPad: hPad,
            isBar: isBar,
            isAllMenu: isAllMenu,
            allowBar: allowBar,
            includeCompactControls: false,
            profile: profile,
            barGold: barGold,
            barDarkGold: barDarkGold,
            restRed: restRed,
          ),

        if (showFloor) ...[
          Expanded(
            child: LayoutBuilder(
              builder: (context, gridBox) {
                final floorCols = gridBox.maxWidth >= 1100
                    ? 4
                    : (gridBox.maxWidth >= 700
                        ? 3
                        : (gridBox.maxWidth >= 380 ? 2 : 1));
                final tables = store.allTables.where((t) {
                  final isBarTbl = store.barTables.contains(t);
                  if (isBarTbl && !(userRole?.canAccessBar ?? true)) {
                    return false;
                  }
                  if (!isBarTbl && !(userRole?.canAccessRestaurant ?? true)) {
                    return false;
                  }
                  if (store.floorOutletFilter != 'All' &&
                      store.tableSectionZone(t) != store.floorOutletFilter) {
                    return false;
                  }
                  final tableOpenOrders = store.openOrdersForTable(t);
                  if (_tableFilter == 'Occupied') {
                    return tableOpenOrders.isNotEmpty;
                  }
                  if (_tableFilter == 'Available') {
                    return tableOpenOrders.isEmpty;
                  }
                  return true;
                }).toList();

                return CustomScrollView(
                  slivers: [
                    SliverToBoxAdapter(
                      child: Container(
                        width: double.infinity,
                        margin: EdgeInsets.fromLTRB(hPad, 4, hPad, 6),
                        padding: EdgeInsets.all(isSmallMobile ? 10 : 12),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                              color: const Color(0xFFCBD5E1), width: 1.5),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Select Outlet You Are Taking Orders From:',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF111827),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                ...[
                                  (
                                    'local_bar',
                                    '${profile.localBarName} (Local Bar)',
                                    'Base • ${store.tablesForVenue('local_bar').length} Tables',
                                    Icons.local_bar,
                                  ),
                                  (
                                    'restaurant_1',
                                    profile.restaurant1Name,
                                    '+₹${profile.restaurantAlcoholSurcharge.toStringAsFixed(0)} Alc • ${store.tablesForVenue('restaurant_1').length} Tables',
                                    Icons.local_bar_outlined,
                                  ),
                                  (
                                    'restaurant_2',
                                    profile.restaurant2Name,
                                    '+₹${profile.restaurantAlcoholSurcharge.toStringAsFixed(0)} Alc • ${store.tablesForVenue('restaurant_2').length} Tables',
                                    Icons.restaurant,
                                  ),
                                ].map((v) {
                                  final zoneName = v.$1 == 'local_bar'
                                      ? profile.localBarName
                                      : (v.$1 == 'restaurant_1'
                                          ? profile.restaurant1Name
                                          : profile.restaurant2Name);
                                  final isFilterMatch =
                                      store.floorOutletFilter == zoneName;
                                  final isSelectedOutlet =
                                      store.activeVenue == v.$1 &&
                                          store.floorOutletFilter == 'All' &&
                                          store.orderType == PosOrderType.table;
                                  final isRestOutlet = v.$1 != 'local_bar';
                                  return InkWell(
                                    borderRadius: BorderRadius.circular(12),
                                    onTap: () {
                                      store.setActiveVenue(v.$1);
                                      store.setFloorOutletFilter(zoneName);
                                    },
                                    child: Container(
                                      padding: EdgeInsets.symmetric(
                                          horizontal: isSmallMobile ? 10 : 14,
                                          vertical: isSmallMobile ? 8 : 10),
                                      decoration: BoxDecoration(
                                        color: isFilterMatch || isSelectedOutlet
                                            ? (isRestOutlet ? restRed : barGold)
                                            : const Color(0xFFF8FAFC),
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: isFilterMatch || isSelectedOutlet
                                              ? (isRestOutlet
                                                  ? restRed
                                                  : barDarkGold)
                                              : const Color(0xFF94A3B8),
                                          width: isFilterMatch ? 2.2 : 1.5,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            v.$4,
                                            size: 18,
                                            color: (isFilterMatch ||
                                                        isSelectedOutlet) &&
                                                    isRestOutlet
                                                ? Colors.white
                                                : const Color(0xFF111827),
                                          ),
                                          const SizedBox(width: 8),
                                          Flexible(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text(
                                                  v.$2,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: isSmallMobile
                                                        ? 12.5
                                                        : 13.5,
                                                    fontWeight: FontWeight.w800,
                                                    color: (isFilterMatch ||
                                                                isSelectedOutlet) &&
                                                            isRestOutlet
                                                        ? Colors.white
                                                        : const Color(
                                                            0xFF111827),
                                                  ),
                                                ),
                                                Text(
                                                  v.$3,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w600,
                                                    color: (isFilterMatch ||
                                                                isSelectedOutlet) &&
                                                            isRestOutlet
                                                        ? const Color(
                                                            0xFFFEE2E2)
                                                        : const Color(
                                                            0xFF475569),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                }),
                                if (profile.roomChargeEnabled)
                                  InkWell(
                                    borderRadius: BorderRadius.circular(12),
                                    onTap: () {
                                      store.refreshInHouseRooms(silent: true);
                                      store.setFloorOutletFilter('__rooms__');
                                    },
                                    child: Container(
                                      padding: EdgeInsets.symmetric(
                                          horizontal: isSmallMobile ? 10 : 14,
                                          vertical: isSmallMobile ? 8 : 10),
                                      decoration: BoxDecoration(
                                        color: store.floorOutletFilter ==
                                                '__rooms__'
                                            ? const Color(0xFF1D4ED8)
                                            : const Color(0xFFEFF6FF),
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: store.floorOutletFilter ==
                                                  '__rooms__'
                                              ? const Color(0xFF1E40AF)
                                              : const Color(0xFF93C5FD),
                                          width: store.floorOutletFilter ==
                                                  '__rooms__'
                                              ? 2.2
                                              : 1.5,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.king_bed_outlined,
                                            size: 18,
                                            color: store.floorOutletFilter ==
                                                    '__rooms__'
                                                ? Colors.white
                                                : const Color(0xFF1D4ED8),
                                          ),
                                          const SizedBox(width: 8),
                                          Flexible(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text(
                                                  'Room Service',
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: isSmallMobile
                                                        ? 12.5
                                                        : 13.5,
                                                    fontWeight: FontWeight.w800,
                                                    color: store
                                                                .floorOutletFilter ==
                                                            '__rooms__'
                                                        ? Colors.white
                                                        : const Color(
                                                            0xFF1E3A8A),
                                                  ),
                                                ),
                                                Text(
                                                  '${store.inHouseRooms.length} Active Rooms',
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w600,
                                                    color: store
                                                                .floorOutletFilter ==
                                                            '__rooms__'
                                                        ? const Color(
                                                            0xFFDBEAFE)
                                                        : const Color(
                                                            0xFF475569),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                if (profile.takeawayEnabled)
                                  OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: const Color(0xFF166534),
                                      backgroundColor: const Color(0xFFF0FDF4),
                                      side: const BorderSide(
                                          color: Color(0xFF15803D), width: 1.5),
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 12, vertical: 12),
                                    ),
                                    onPressed: () {
                                      store.selectTakeawayOrder();
                                      store.setWaiterFloorMode(false);
                                    },
                                    icon: const Icon(
                                        Icons.shopping_bag_outlined,
                                        size: 18),
                                    label: const Text(
                                      'Takeaway Order',
                                      style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w800),
                                    ),
                                  ),
                                ChoiceChip(
                                  label: Text(
                                      'All Tables (${store.allTables.length})',
                                      style: const TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700)),
                                  selected: store.floorOutletFilter == 'All',
                                  onSelected: (_) =>
                                      store.setFloorOutletFilter('All'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (store.floorOutletFilter != '__rooms__')
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                              horizontal: hPad, vertical: 4),
                          child: Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 12,
                            runSpacing: 8,
                            children: [
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  const Text(
                                    'Tables:',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 16,
                                      color: Color(0xFF111827),
                                    ),
                                  ),
                                  ...['All', 'Occupied', 'Available'].map((f) {
                                    final sel = _tableFilter == f;
                                    return ChoiceChip(
                                      label: Text(
                                        f == 'Occupied'
                                            ? 'Currently Eating'
                                            : (f == 'Available'
                                                ? 'Free'
                                                : 'All'),
                                      ),
                                      selected: sel,
                                      showCheckmark: false,
                                      backgroundColor: Colors.white,
                                      selectedColor: isBar ? barGold : restRed,
                                      side: BorderSide(
                                        color: sel
                                            ? const Color(0xFF111827)
                                            : const Color(0xFF94A3B8),
                                        width: 1.5,
                                      ),
                                      labelStyle: TextStyle(
                                        color: sel
                                            ? (isBar
                                                ? const Color(0xFF111827)
                                                : Colors.white)
                                            : const Color(0xFF111827),
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13,
                                      ),
                                      onSelected: (_) =>
                                          setState(() => _tableFilter = f),
                                    );
                                  }),
                                ],
                              ),
                              Wrap(
                                spacing: 6,
                                children: [
                                  OutlinedButton.icon(
                                    onPressed: () =>
                                        _openTransferMergeDialog(context, store),
                                    icon: const Icon(Icons.swap_horiz, size: 17),
                                    label: const Text('Shift / Merge Table'),
                                  ),
                                  TextButton.icon(
                                    onPressed: () => store.refreshInHouseRooms(),
                                    icon: const Icon(Icons.refresh, size: 17),
                                    label: Text(
                                        'Rooms (${store.inHouseRooms.length})'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (store.floorOutletFilter == '__rooms__' ||
                        store.inHouseRooms.isNotEmpty)
                      SliverToBoxAdapter(
                        child: Container(
                          width: double.infinity,
                          margin: EdgeInsets.fromLTRB(hPad, 4, hPad, 8),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEFF6FF),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                                color: const Color(0xFF93C5FD), width: 1.5),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Text(
                                      store.hideRoomOccupantName
                                          ? 'Active Rooms (${store.inHouseRooms.length} Active • Tap to Select Room)'
                                          : 'Active Booked & Checked-In Rooms (${store.inHouseRooms.length} Active • Tap to Select Room)',
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w800,
                                        color: Color(0xFF1E3A8A),
                                      ),
                                    ),
                                  ),
                                  TextButton.icon(
                                    onPressed: () =>
                                        store.refreshInHouseRooms(),
                                    icon: const Icon(Icons.refresh, size: 16),
                                    label: const Text('Refresh Rooms'),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              if (store.inHouseRooms.isEmpty)
                                const Text(
                                  'No active Booked or Checked-In hotel rooms found right now.',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: Color(0xFF475569),
                                    fontWeight: FontWeight.w600,
                                  ),
                                )
                              else
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: store.inHouseRooms.map((r) {
                                    final isSel =
                                        store.selectedInHouseRoom?.id == r.id;
                                    final roomTab = store.openOrderForTable(
                                        'Room ${r.roomNumber}');
                                    return InkWell(
                                      onTap: () => store.selectRoomOrder(r),
                                      borderRadius: BorderRadius.circular(10),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 12, vertical: 8),
                                        decoration: BoxDecoration(
                                          color: isSel
                                              ? const Color(0xFF1D4ED8)
                                              : Colors.white,
                                          borderRadius:
                                              BorderRadius.circular(10),
                                          border: Border.all(
                                            color: isSel
                                                ? const Color(0xFF1E40AF)
                                                : (roomTab != null
                                                    ? restRed
                                                    : const Color(0xFF93C5FD)),
                                            width: 1.5,
                                          ),
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              store.formatRoomLabelForStaff(r),
                                              style: TextStyle(
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.w800,
                                                color: isSel
                                                    ? Colors.white
                                                    : const Color(0xFF111827),
                                              ),
                                            ),
                                            Text(
                                              roomTab != null
                                                  ? 'Open Tab: ₹${roomTab.total.toStringAsFixed(0)}'
                                                  : '${r.reservationNumber} • Ready for Room Order',
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
                                                color: isSel
                                                    ? const Color(0xFFDBEAFE)
                                                    : (roomTab != null
                                                        ? restRed
                                                        : const Color(
                                                            0xFF475569)),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  }).toList(),
                                ),
                            ],
                          ),
                        ),
                      ),
                    if (store.floorOutletFilter != '__rooms__' &&
                        store.storeProfile.tableServiceEnabled)
                      SliverPadding(
                        padding: EdgeInsets.all(hPad),
                        sliver: SliverGrid(
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: floorCols,
                            childAspectRatio:
                                isSmallMobile ? 1.02 : 1.08,
                            crossAxisSpacing: 12,
                            mainAxisSpacing: 12,
                          ),
                          delegate: SliverChildBuilderDelegate(
                            (context, idx) {
                              final table = tables[idx];
                              final isBarTable =
                                  store.barTables.contains(table);
                              final zoneLabel = store.tableSectionZone(table);
                              final cap = store.tableCapacity(table);
                              final waiter =
                                  store.assignedWaiterForTable(table);
                              final tableOpenOrders =
                                  store.openOrdersForTable(table);
                              final openOrder = tableOpenOrders.isEmpty
                                  ? null
                                  : tableOpenOrders.first;
                              final isSelected = store.activeTable == table &&
                                  store.orderType == PosOrderType.table;
                              final isOccupied = openOrder != null;
                              final itemCount = tableOpenOrders.fold<int>(
                                0,
                                (sum, o) =>
                                    sum +
                                    o.items.fold<int>(
                                      0,
                                      (s, i) =>
                                          s +
                                          ((i['quantity'] as num?)?.toInt() ??
                                              1),
                                    ),
                              );
                              final totalAmt = tableOpenOrders.fold<double>(
                                0.0,
                                (sum, o) => sum + o.total,
                              );
                              final occMins = openOrder != null
                                  ? DateTime.now()
                                      .difference(openOrder.createdAt)
                                      .inMinutes
                                  : 0;

                              return InkWell(
                                onTap: () => _openTableCustomerChoiceDialog(
                                  context,
                                  store,
                                  table,
                                ),
                                borderRadius: BorderRadius.circular(14),
                                child: Container(
                                  padding:
                                      EdgeInsets.all(isSmallMobile ? 10 : 14),
                                  decoration: BoxDecoration(
                                    color: isOccupied
                                        ? const Color(0xFFFEF2F2)
                                        : Colors.white,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: isSelected
                                          ? barDarkGold
                                          : (isOccupied
                                              ? restRed
                                              : const Color(0xFFCBD5E1)),
                                      width: isSelected ? 2.5 : 1.5,
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          Expanded(
                                            child: Text(
                                              table,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize:
                                                    isSmallMobile ? 15 : 18,
                                                fontWeight: FontWeight.w800,
                                                color: const Color(0xFF111827),
                                              ),
                                            ),
                                          ),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 7, vertical: 3),
                                            decoration: BoxDecoration(
                                              color: isOccupied
                                                  ? const Color(0xFFFEE2E2)
                                                  : const Color(0xFFDCFCE7),
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                              border: Border.all(
                                                color: isOccupied
                                                    ? restRed
                                                    : const Color(0xFF15803D),
                                              ),
                                            ),
                                            child: Text(
                                              isOccupied
                                                  ? (tableOpenOrders.length > 1
                                                      ? '${tableOpenOrders.length} EATING'
                                                      : '${occMins}m • EATING')
                                                  : 'FREE',
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w800,
                                                color: isOccupied
                                                    ? restRed
                                                    : const Color(0xFF15803D),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          Expanded(
                                            child: Text(
                                              '$zoneLabel • $cap seats',
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w700,
                                                color: isBarTable
                                                    ? barDarkGold
                                                    : const Color(0xFF64748B),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          InkWell(
                                            onTap: () =>
                                                _openAssignWaiterDialog(
                                                    context, store, table),
                                            borderRadius:
                                                BorderRadius.circular(6),
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 7,
                                                      vertical: 3),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFFEFF6FF),
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                                border: Border.all(
                                                    color: const Color(
                                                        0xFF93C5FD)),
                                              ),
                                              child: Text(
                                                waiter.isEmpty
                                                    ? '+ Waiter'
                                                    : waiter,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w800,
                                                  color: Color(0xFF1D4ED8),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      if (isOccupied) ...[
                                        Text(
                                          tableOpenOrders.length > 1
                                              ? '${tableOpenOrders.length} active parties • $itemCount item(s)'
                                              : '${openOrder.id} • $itemCount item(s)',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 13,
                                            color: Color(0xFF374151),
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceBetween,
                                          children: [
                                            Flexible(
                                              child: Text(
                                                '₹${totalAmt.toStringAsFixed(0)}',
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 18,
                                                  fontWeight: FontWeight.w800,
                                                  color: restRed,
                                                ),
                                              ),
                                            ),
                                            InkWell(
                                              onTap: () =>
                                                  _openTransferMergeDialog(
                                                context,
                                                store,
                                                initialFrom: table,
                                              ),
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 7,
                                                        vertical: 3),
                                                decoration: BoxDecoration(
                                                  color:
                                                      const Color(0xFFFEF3C7),
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                ),
                                                child: const Text(
                                                  'Shift/Merge',
                                                  style: TextStyle(
                                                    fontSize: 10.5,
                                                    fontWeight: FontWeight.w800,
                                                    color: Color(0xFF92400E),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ] else
                                        const Text(
                                          'Tap to start order',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 13,
                                            color: Color(0xFF374151),
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              );
                            },
                            childCount: tables.length,
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ] else if (compactMenuScroll) ...[
          Expanded(
            child: LayoutBuilder(
              builder: (context, prodBox) {
                final prodCols = prodBox.maxWidth >= 1060
                    ? 4
                    : (prodBox.maxWidth >= 680
                        ? 3
                        : (prodBox.maxWidth >= 430 ? 2 : 1));
                return CustomScrollView(
                  slivers: [
                    SliverToBoxAdapter(
                      child: _buildMenuFiltersAndAlerts(
                        context,
                        store,
                        isSmallMobile: isSmallMobile,
                        hPad: hPad,
                        isBar: isBar,
                        isAllMenu: isAllMenu,
                        allowBar: allowBar,
                        includeCompactControls: true,
                        profile: profile,
                        barGold: barGold,
                        barDarkGold: barDarkGold,
                        restRed: restRed,
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: Column(
                        children: [
                          _buildCategoriesStrip(
                            context,
                            store,
                            hPad: hPad,
                            isBar: isBar,
                            barGold: barGold,
                            barDarkGold: barDarkGold,
                            restRed: restRed,
                          ),
                          const SizedBox(height: 4),
                        ],
                      ),
                    ),
                    if (store.products.isEmpty)
                      const SliverFillRemaining(
                        hasScrollBody: false,
                        child: Center(
                          child: Text(
                            'No matching items found.',
                            style: TextStyle(
                              color: Color(0xFF374151),
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      )
                    else if (isSmallMobile)
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 84),
                        sliver: SliverList.separated(
                          itemCount: store.products.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 10),
                          itemBuilder: (context, index) => _buildMobileProductCard(
                            context,
                            store,
                            store.products[index],
                            profile: profile,
                            canEditMenu: canEditMenu,
                            barGold: barGold,
                            barDarkGold: barDarkGold,
                            restRed: restRed,
                          ),
                        ),
                      )
                    else
                      SliverPadding(
                        padding: EdgeInsets.all(hPad),
                        sliver: SliverGrid(
                          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: prodCols,
                            childAspectRatio: 0.58,
                            crossAxisSpacing: 14,
                            mainAxisSpacing: 14,
                          ),
                          delegate: SliverChildBuilderDelegate(
                            (context, index) => _buildDesktopProductCard(
                              context,
                              store,
                              store.products[index],
                              profile: profile,
                              canEditMenu: canEditMenu,
                              barGold: barGold,
                              barDarkGold: barDarkGold,
                              restRed: restRed,
                            ),
                            childCount: store.products.length,
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ] else ...[
          _buildCategoriesStrip(
            context,
            store,
            hPad: hPad,
            isBar: isBar,
            barGold: barGold,
            barDarkGold: barDarkGold,
            restRed: restRed,
          ),
          const SizedBox(height: 4),

          Expanded(
            child: store.products.isEmpty
                ? const Center(
                    child: Text(
                      'No matching items found.',
                      style: TextStyle(
                        color: Color(0xFF374151),
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  )
                : LayoutBuilder(
                    builder: (context, prodBox) {
                      final prodCols = prodBox.maxWidth >= 1060
                          ? 4
                          : (prodBox.maxWidth >= 680
                              ? 3
                              : (prodBox.maxWidth >= 430 ? 2 : 1));
                      return GridView.builder(
                        padding: EdgeInsets.all(hPad),
                        gridDelegate:
                            SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: prodCols,
                          childAspectRatio: 0.58,
                          crossAxisSpacing: 14,
                          mainAxisSpacing: 14,
                        ),
                        itemCount: store.products.length,
                        itemBuilder: (context, index) => _buildDesktopProductCard(
                          context,
                          store,
                          store.products[index],
                          profile: profile,
                          canEditMenu: canEditMenu,
                          barGold: barGold,
                          barDarkGold: barDarkGold,
                          restRed: restRed,
                        ),
                      );
                    },
                  ),
          ),
        ],
      ],
    );
  }

  Widget _buildMobileProductCard(
    BuildContext context,
    POSStore store,
    Product product, {
    required StoreProfile profile,
    required bool canEditMenu,
    required Color barGold,
    required Color barDarkGold,
    required Color restRed,
  }) {
    final isRest = product.section == 'restaurant';
    final effPrice = store.effectivePriceForProduct(product);
    final baseVenuePrice = store.venueBasePriceForProduct(product);
    final hasVenueSurcharge = store.venueAlcoholSurchargeForProduct(product) > 0;
    final hasHappyHour = effPrice < baseVenuePrice;
    final isOos = product.isOutOfStock;

    return InkWell(
      onTap: () => _quickAddProduct(context, store, product),
      borderRadius: BorderRadius.circular(14),
      child: Opacity(
        opacity: isOos ? 0.55 : 1.0,
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: isOos ? const Color(0xFFFEF2F2) : Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isOos
                  ? const Color(0xFFC62828)
                  : product.isLowStock
                      ? const Color(0xFFC2410C)
                      : product.isImminentLowStock
                          ? const Color(0xFFD97706)
                          : const Color(0xFFCBD5E1),
              width: (isOos || product.isLowStock || product.isImminentLowStock)
                  ? 2.0
                  : 1.5,
            ),
          ),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  width: 72,
                  height: 72,
                  color: isRest ? const Color(0xFFF3F4F6) : Colors.white,
                  child: Image.asset(
                    'assets/images/${product.id}.jpg',
                    fit: isRest ? BoxFit.cover : BoxFit.contain,
                    errorBuilder: (_, _, _) => Icon(
                      product.type == 'bar' ? Icons.local_bar : Icons.restaurant,
                      size: 32,
                      color: const Color(0xFF64748B),
                    ),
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
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: isRest
                                  ? (product.isVeg
                                      ? const Color(0xFF15803D)
                                      : restRed)
                                  : barDarkGold,
                            ),
                          ),
                          child: Text(
                            isRest
                                ? (product.isVeg ? 'VEG' : 'NON-VEG')
                                : (product.unit == 'ml'
                                    ? '${product.deductionPerUnit}ml'
                                    : 'BAR'),
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: isRest
                                  ? (product.isVeg
                                      ? const Color(0xFF15803D)
                                      : restRed)
                                  : const Color(0xFF92400E),
                            ),
                          ),
                        ),
                        const Spacer(),
                        if (hasVenueSurcharge)
                          Container(
                            margin: const EdgeInsets.only(right: 6),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 5, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEE2E2),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              '+₹${profile.restaurantAlcoholSurcharge.toStringAsFixed(0)}',
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFFB91C1C),
                              ),
                            ),
                          ),
                        if (hasHappyHour)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: Text(
                              '₹${baseVenuePrice.toStringAsFixed(0)}',
                              style: const TextStyle(
                                fontSize: 13,
                                decoration: TextDecoration.lineThrough,
                                color: Color(0xFF64748B),
                              ),
                            ),
                          ),
                        Text(
                          '₹${effPrice.toStringAsFixed(0)}',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: product.section == 'bar'
                                ? barDarkGold
                                : restRed,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      product.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF111827),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            isOos
                                ? 'OUT OF STOCK'
                                : 'Stock: ${product.stockLeft} ${product.unit}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: isOos
                                  ? const Color(0xFFC62828)
                                  : product.isLowStock
                                      ? const Color(0xFFC2410C)
                                      : const Color(0xFF374151),
                            ),
                          ),
                        ),
                        if (canEditMenu)
                          IconButton(
                            tooltip: 'Edit ${product.name}',
                            visualDensity: VisualDensity.compact,
                            onPressed: () => _openAddEditDishDialog(
                                context, store,
                                existing: product),
                            icon: const Icon(Icons.edit, size: 18),
                          ),
                        if (!isOos)
                          Wrap(
                            spacing: 5,
                            runSpacing: 4,
                            children: [
                              if (_isThirtyMlSpirit(product)) ...[
                                _quickPourPill(
                                  context,
                                  store,
                                  product,
                                  30,
                                  bg: const Color(0xFFFFFBEB),
                                  border: barGold,
                                  fg: const Color(0xFF92400E),
                                ),
                                _quickPourPill(
                                  context,
                                  store,
                                  product,
                                  60,
                                  bg: const Color(0xFFFEF3C7),
                                  border: barDarkGold,
                                  fg: const Color(0xFF92400E),
                                ),
                                _quickPourPill(
                                  context,
                                  store,
                                  product,
                                  90,
                                  bg: const Color(0xFFFFEDD5),
                                  border: const Color(0xFFEA580C),
                                  fg: const Color(0xFF9A3412),
                                ),
                              ] else
                                InkWell(
                                  onTap: () => _quickAddProduct(
                                      context, store, product,
                                      qty: 2),
                                  borderRadius: BorderRadius.circular(8),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 5),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFFEE2E2),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(color: restRed),
                                    ),
                                    child: const Text(
                                      '+2 Qty',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w800,
                                        color: Color(0xFF991B1B),
                                      ),
                                    ),
                                  ),
                                ),
                              InkWell(
                                onTap: () => _openOptionsNoteDialog(
                                    context, store, product),
                                borderRadius: BorderRadius.circular(8),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF1F5F9),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                        color: const Color(0xFF94A3B8)),
                                  ),
                                  child: const Text(
                                    '+ Opt',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFF111827),
                                    ),
                                  ),
                                ),
                              ),
                            ],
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

  Widget _buildDesktopProductCard(
    BuildContext context,
    POSStore store,
    Product product, {
    required StoreProfile profile,
    required bool canEditMenu,
    required Color barGold,
    required Color barDarkGold,
    required Color restRed,
  }) {
    final isRest = product.section == 'restaurant';
    final effPrice = store.effectivePriceForProduct(product);
    final baseVenuePrice = store.venueBasePriceForProduct(product);
    final hasVenueSurcharge = store.venueAlcoholSurchargeForProduct(product) > 0;
    final hasHappyHour = effPrice < baseVenuePrice;
    final isOos = product.isOutOfStock;

    return InkWell(
      onTap: () => _quickAddProduct(context, store, product),
      borderRadius: BorderRadius.circular(16),
      child: Opacity(
        opacity: isOos ? 0.55 : 1.0,
        child: Container(
          decoration: BoxDecoration(
            color: isOos ? const Color(0xFFFEF2F2) : Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isOos
                  ? const Color(0xFFC62828)
                  : product.isLowStock
                      ? const Color(0xFFC2410C)
                      : product.isImminentLowStock
                          ? const Color(0xFFD97706)
                          : const Color(0xFFCBD5E1),
              width: (isOos || product.isLowStock || product.isImminentLowStock)
                  ? 2.0
                  : 1.5,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(14)),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Container(
                        color: isRest ? const Color(0xFFF3F4F6) : Colors.white,
                        padding:
                            isRest ? EdgeInsets.zero : const EdgeInsets.all(8),
                        child: Image.asset(
                          'assets/images/${product.id}.jpg',
                          fit: isRest ? BoxFit.cover : BoxFit.contain,
                          errorBuilder: (_, _, _) => Container(
                            color: const Color(0xFFF1F5F9),
                            child: Icon(
                              product.type == 'bar'
                                  ? Icons.local_bar
                                  : Icons.restaurant,
                              size: 42,
                              color: const Color(0xFF64748B),
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        top: 8,
                        right: 8,
                        child: Row(
                          children: [
                            if (canEditMenu)
                              Semantics(
                                button: true,
                                label: 'Edit ${product.name}',
                                child: InkWell(
                                  onTap: () => _openAddEditDishDialog(
                                      context, store,
                                      existing: product),
                                  child: Container(
                                    padding: const EdgeInsets.all(6),
                                    margin: const EdgeInsets.only(right: 6),
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                          color: const Color(0xFF94A3B8)),
                                    ),
                                    child: const Icon(Icons.edit,
                                        size: 16, color: Color(0xFF111827)),
                                  ),
                                ),
                              ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: isRest
                                      ? (product.isVeg
                                          ? const Color(0xFF15803D)
                                          : restRed)
                                      : barDarkGold,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (isRest) ...[
                                    Icon(
                                      Icons.circle,
                                      size: 9,
                                      color: product.isVeg
                                          ? const Color(0xFF15803D)
                                          : restRed,
                                    ),
                                    const SizedBox(width: 4),
                                  ],
                                  Text(
                                    isRest
                                        ? (product.isVeg ? 'VEG' : 'NON-VEG')
                                        : (product.unit == 'ml'
                                            ? '${product.deductionPerUnit}ml'
                                            : 'BAR'),
                                    style: TextStyle(
                                      color: isRest
                                          ? (product.isVeg
                                              ? const Color(0xFF15803D)
                                              : restRed)
                                          : const Color(0xFF92400E),
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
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
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                child: Column(
                  children: [
                    Text(
                      product.name,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF111827),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (hasVenueSurcharge)
                          Container(
                            margin: const EdgeInsets.only(right: 6),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 5, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEE2E2),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              '+₹${profile.restaurantAlcoholSurcharge.toStringAsFixed(0)}',
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFFB91C1C),
                              ),
                            ),
                          ),
                        if (hasHappyHour)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: Text(
                              '₹${baseVenuePrice.toStringAsFixed(0)}',
                              style: const TextStyle(
                                fontSize: 13,
                                decoration: TextDecoration.lineThrough,
                                color: Color(0xFF64748B),
                              ),
                            ),
                          ),
                        Text(
                          '₹${effPrice.toStringAsFixed(0)}',
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            color: product.section == 'bar'
                                ? barDarkGold
                                : restRed,
                          ),
                        ),
                      ],
                    ),
                    if (_isThirtyMlSpirit(product)) ...[
                      const SizedBox(height: 2),
                      Text(
                        'Tap: ${store.quickPourMl == 750 ? '750ml' : '${store.quickPourMl}ml'} ₹${store.pourPrice(product, store.quickPourMl).toStringAsFixed(0)}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF475569),
                        ),
                      ),
                    ],
                    if (!isOos) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 4,
                        runSpacing: 4,
                        children: [
                          if (_isThirtyMlSpirit(product)) ...[
                            _quickPourPill(
                              context,
                              store,
                              product,
                              30,
                              bg: const Color(0xFFFFFBEB),
                              border: barGold,
                              fg: const Color(0xFF92400E),
                            ),
                            _quickPourPill(
                              context,
                              store,
                              product,
                              60,
                              bg: const Color(0xFFFEF3C7),
                              border: barDarkGold,
                              fg: const Color(0xFF92400E),
                            ),
                            _quickPourPill(
                              context,
                              store,
                              product,
                              90,
                              bg: const Color(0xFFFFEDD5),
                              border: const Color(0xFFEA580C),
                              fg: const Color(0xFF9A3412),
                            ),
                          ] else
                            InkWell(
                              onTap: () => _quickAddProduct(
                                  context, store, product,
                                  qty: 2),
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 7, vertical: 4),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFEE2E2),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: restRed),
                                ),
                                child: const Text(
                                  '+2 Qty',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF991B1B),
                                  ),
                                ),
                              ),
                            ),
                          InkWell(
                            onTap: () => _openOptionsNoteDialog(
                                context, store, product),
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF1F5F9),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                    color: const Color(0xFF94A3B8)),
                              ),
                              child: const Text(
                                '+ Opt',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF111827),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: product.stockRatio,
                        minHeight: 6,
                        backgroundColor: const Color(0xFFE2E8F0),
                        color: product.isLowStock
                            ? const Color(0xFFC2410C)
                            : (product.section == 'bar' ? barDarkGold : restRed),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      isOos
                          ? 'OUT OF STOCK'
                          : 'Stock: ${product.stockLeft} / ${product.maxStock} ${product.unit}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: isOos
                            ? const Color(0xFFC62828)
                            : product.isLowStock
                                ? const Color(0xFFC2410C)
                                : const Color(0xFF374151),
                      ),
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
}

class CartSection extends StatefulWidget {
  const CartSection({super.key});

  @override
  State<CartSection> createState() => _CartSectionState();
}

class _CartSectionState extends State<CartSection> {
  Future<void> _sendOrderToBilling(
    BuildContext context,
    POSStore store,
  ) async {
    if (store.orderType == PosOrderType.room &&
        store.roomNumber.trim().isEmpty) {
      final picked = await _pickCheckedInRoomForBilling(context, store);
      if (picked == null) return;
      store.selectRoomOrder(picked);
    }
    final order = await store.processCheckout(
      paymentMethod: 'Open Tab',
      keepOpen: true,
    );
    if (!context.mounted) return;
    if (order != null) {
      final canBill = store.currentUser?.role.canSettleBills ?? true;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Order ${order.id} (${order.tableNumber}) sent to Billing & Orders!',
          ),
          action: canBill
              ? SnackBarAction(
                  label: 'Go to Bills',
                  onPressed: () => store.setNavKey('bills'),
                )
              : SnackBarAction(
                  label: 'Tables',
                  onPressed: () => store.setWaiterFloorMode(true),
                ),
        ),
      );
    } else if (store.lastSyncError != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(store.lastSyncError!),
          backgroundColor: const Color(0xFFC62828),
        ),
      );
    }
  }

  Future<void> _openAdHocDiscountDialog(BuildContext context, POSStore store) async {
    final valCtrl = TextEditingController(
      text: store.adHocDiscountValue > 0
          ? store.adHocDiscountValue.toStringAsFixed(0)
          : '',
    );
    final reasonCtrl = TextEditingController(text: store.adHocDiscountReason);
    bool isPercent = store.adHocDiscountIsPercent;
    bool isComp = store.isCompBill;
    String? err;

    try {
      await showDialog(
        context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Manager Discount / 100% Comp'),
          content: SizedBox(
            width: 390,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('100% Complimentary (NC Bill)',
                      style: TextStyle(fontWeight: FontWeight.w700)),
                  value: isComp,
                  onChanged: (v) => setDlg(() => isComp = v),
                ),
                if (!isComp) ...[
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, label: Text('Flat ₹')),
                      ButtonSegment(value: true, label: Text('Percent %')),
                    ],
                    selected: {isPercent},
                    onSelectionChanged: (s) =>
                        setDlg(() => isPercent = s.first),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: valCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText:
                          isPercent ? 'Discount Percentage (%)' : 'Discount ₹',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                TextField(
                  controller: reasonCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Approval Reason (Required)',
                    hintText: 'e.g. VIP Guest, House Comp, Service Delay',
                    border: OutlineInputBorder(),
                  ),
                ),
                if (err != null) ...[
                  const SizedBox(height: 8),
                  Text(err!, style: const TextStyle(color: Color(0xFFC62828))),
                ],
              ],
            ),
          ),
          actions: [
            if (store.adHocDiscountValue > 0 || store.isCompBill)
              TextButton(
                onPressed: () {
                  store.clearAdHocDiscount();
                  Navigator.pop(ctx);
                },
                child: const Text('Clear Discount',
                    style: TextStyle(color: Color(0xFFC62828))),
              ),
            OutlinedButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                final val = double.tryParse(valCtrl.text.trim()) ?? 0.0;
                if (!isComp && val <= 0) {
                  setDlg(() => err = 'Enter a discount value > 0 or toggle 100% Comp.');
                  return;
                }
                if (reasonCtrl.text.trim().isEmpty) {
                  setDlg(() => err = 'Approval reason is required.');
                  return;
                }
                store.setAdHocDiscount(
                  value: val,
                  isPercent: isPercent,
                  isComp: isComp,
                  reason: reasonCtrl.text.trim(),
                );
                Navigator.pop(ctx);
              },
              child: const Text('Apply'),
            ),
          ],
        ),
      ),
    );
    } finally {
      valCtrl.dispose();
      reasonCtrl.dispose();
    }
  }

  Future<void> _openGuestCouponDialog(BuildContext context, POSStore store) async {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final couponCtrl =
        TextEditingController(text: store.appliedCoupon?.code ?? '');
    String? couponErr;

    try {
      await showDialog(
        context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: const Text('Guest CRM & Promo Coupon'),
          content: SizedBox(
            width: 380,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Select Returning Guest',
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF374151))),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ChoiceChip(
                        label: const Text('Walk-In (None)'),
                        selected: store.selectedGuest == null,
                        onSelected: (_) {
                          store.setSelectedGuest(null);
                          setDlgState(() {});
                        },
                      ),
                      ...store.customers.map((c) {
                        final sel = store.selectedGuest?.id == c.id;
                        return ChoiceChip(
                          label: Text('${c.name} (${c.loyaltyPoints} pts)'),
                          selected: sel,
                          onSelected: (_) {
                            store.setSelectedGuest(c);
                            setDlgState(() {});
                          },
                        );
                      }),
                    ],
                  ),
                  const Divider(height: 24),
                  const Text('Or Add New Guest',
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF374151))),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: nameCtrl,
                          decoration: const InputDecoration(
                              hintText: 'Guest Name', isDense: true),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: phoneCtrl,
                          keyboardType: TextInputType.phone,
                          decoration: const InputDecoration(
                              hintText: 'Phone', isDense: true),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.person_add,
                            size: 26, color: Color(0xFFB45309)),
                        onPressed: () async {
                          if (nameCtrl.text.trim().isNotEmpty &&
                              phoneCtrl.text.trim().isNotEmpty) {
                            final g = await store.addCustomer(
                                nameCtrl.text, phoneCtrl.text);
                            store.setSelectedGuest(g);
                            nameCtrl.clear();
                            phoneCtrl.clear();
                            setDlgState(() {});
                          }
                        },
                      ),
                    ],
                  ),
                  const Divider(height: 24),
                  const Text('Discount Code (e.g. PARK10, WELCOME50)',
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF374151))),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: couponCtrl,
                          decoration: InputDecoration(
                            hintText: 'Enter code...',
                            isDense: true,
                            errorText: couponErr,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFFFC107),
                          foregroundColor: const Color(0xFF111827),
                        ),
                        onPressed: () {
                          final err = store.applyCouponCode(couponCtrl.text);
                          setDlgState(() => couponErr = err);
                        },
                        child: const Text('Apply'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          actions: [
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFC62828),
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
    } finally {
      nameCtrl.dispose();
      phoneCtrl.dispose();
      couponCtrl.dispose();
    }
  }

  void _openTransferTableDialog(BuildContext context, POSStore store) {
    final openOrder = store.openOrderForTable(store.activeTable);
    if (openOrder == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('No unpaid bill on this table to move or merge.')),
      );
      return;
    }
    final others = store.allTables
        .where((t) => t != store.activeTable)
        .toList();
    String target = others.first;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          final isMerge = store.openOrderForTable(target) != null;
          return AlertDialog(
            title: Text('Move / Merge ${store.activeTable}'),
            content: SizedBox(
              width: 360,
              child: DropdownButtonFormField<String>(
                initialValue: target,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Destination Table (Bar or Dining)',
                  border: OutlineInputBorder(),
                ),
                items: others
                    .map((t) => DropdownMenuItem(
                          value: t,
                          child: Text(
                            store.openOrderForTable(t) != null
                                ? '$t (Merge with existing bill)'
                                : '$t (Empty)',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setDlgState(() => target = v);
                },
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
                  Navigator.pop(ctx);
                  await store.transferTable(store.activeTable, target);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(isMerge
                            ? 'Merged bill into $target'
                            : 'Moved order to $target'),
                      ),
                    );
                  }
                },
                child: Text(isMerge ? 'Merge Tables' : 'Move Table'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<hotel_models.Reservation?> _pickCheckedInRoomForBilling(
    BuildContext context,
    POSStore store,
  ) async {
    final rooms = await store.fetchInHouseHotelRooms();
    if (!context.mounted) return null;
    if (rooms.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No active booked or checked-in hotel rooms right now (checked-out / expired rooms are hidden).',
          ),
        ),
      );
      return null;
    }

    return showDialog<hotel_models.Reservation>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Charge to Booked / Active Room'),
        content: SizedBox(
          width: 420,
          height: 300,
          child: ListView.separated(
            itemCount: rooms.length,
            separatorBuilder: (_, _) => const Divider(),
            itemBuilder: (_, i) {
              final r = rooms[i];
              final isCheckedIn = r.status.trim().toUpperCase() == 'CHECKED_IN';
              return ListTile(
                leading: CircleAvatar(
                  backgroundColor: const Color(0xFFDBEAFE),
                  child: Text(
                    r.roomNumber,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF1D4ED8),
                    ),
                  ),
                ),
                title: Text(
                  store.formatRoomLabelForStaff(r),
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: Text(
                  '${r.reservationNumber} • ${isCheckedIn ? 'Checked-In' : 'Booked'} (${r.checkInDate} → ${r.checkOutDate})',
                  style: const TextStyle(fontSize: 12.5),
                ),
                onTap: () => Navigator.pop(ctx, r),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
  }

  Future<void> _openInlineCartNoteDialog(
    BuildContext context,
    POSStore store,
    CartItem item,
  ) async {
    final ctrl = TextEditingController(text: item.note);
    try {
      final saved = await showDialog<String>(
        context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Note • ${item.displayName}'),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: ['Less Ice', 'No Ice', 'Less Spicy', 'Extra Spicy', 'No Onion']
                    .map((tag) => ActionChip(
                          label: Text(tag, style: const TextStyle(fontSize: 12)),
                          onPressed: () {
                            final cur = ctrl.text.trim();
                            ctrl.text = cur.isEmpty ? tag : '$cur, $tag';
                          },
                        ))
                    .toList(),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Special Instruction for Bar / Kitchen',
                  hintText: 'e.g. Less Ice, Extra Lemon',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Save Note'),
          ),
        ],
      ),
    );
      if (saved != null) {
        store.updateCartItemNote(item.cartKey, saved);
      }
    } finally {
      ctrl.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<POSStore>();
    final isBar = store.activeSection == 'bar';
    final role = store.currentUser?.role;
    final canSettleBills = role?.canSettleBills ?? true;
    final canDiscounts = role?.canManageDiscounts ?? true;
    const barGold = Color(0xFFFFC107);
    const barDarkGold = Color(0xFFB45309);
    const restRed = Color(0xFFC62828);
    final accentColor = isBar ? barDarkGold : restRed;
    final openOrder = store.activeTargetOpenOrder;

    return Container(
      color: const Color(0xFFF8FAFC),
      child: Column(
        children: [
          Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: store.isRestaurantVenueActive
                            ? const Color(0xFFFEE2E2)
                            : const Color(0xFFFEF3C7),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: store.isRestaurantVenueActive
                              ? restRed
                              : barDarkGold,
                        ),
                      ),
                      child: Text(
                        store.storeProfile.venueLabel(store.activeVenue),
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: store.isRestaurantVenueActive
                              ? const Color(0xFF991B1B)
                              : const Color(0xFF92400E),
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEFF6FF),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFF93C5FD)),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.receipt_long,
                              size: 13, color: Color(0xFF1D4ED8)),
                          SizedBox(width: 4),
                          Text(
                            'Order Entry',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF1D4ED8),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: store.orderType == PosOrderType.room
                        ? const Color(0xFFEFF6FF)
                        : (store.orderType == PosOrderType.takeaway
                            ? const Color(0xFFF0FDF4)
                            : const Color(0xFFFEF3C7)),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: store.orderType == PosOrderType.room
                          ? const Color(0xFF2563EB)
                          : (store.orderType == PosOrderType.takeaway
                              ? const Color(0xFF15803D)
                              : barDarkGold),
                      width: 1.5,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        store.orderType == PosOrderType.room
                            ? Icons.king_bed_outlined
                            : (store.orderType == PosOrderType.takeaway
                                ? Icons.shopping_bag_outlined
                                : Icons.table_bar_outlined),
                        size: 18,
                        color: store.orderType == PosOrderType.room
                            ? const Color(0xFF1D4ED8)
                            : (store.orderType == PosOrderType.takeaway
                                ? const Color(0xFF15803D)
                                : barDarkGold),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              store.orderType == PosOrderType.room
                                  ? (store.roomNumber.trim().isNotEmpty
                                      ? 'Room ${store.roomNumber}'
                                      : 'Room Service')
                                  : (store.orderType == PosOrderType.takeaway
                                      ? 'Takeaway / Counter Order'
                                      : 'Table ${store.activeTable}'),
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                                color: store.orderType == PosOrderType.room
                                    ? const Color(0xFF1E3A8A)
                                    : (store.orderType == PosOrderType.takeaway
                                        ? const Color(0xFF166534)
                                        : accentColor),
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (store.orderType == PosOrderType.room &&
                                store.selectedInHouseRoom != null)
                              Text(
                                store.hideRoomOccupantName
                                    ? 'Ref: ${store.selectedInHouseRoom!.reservationNumber}'
                                    : '${store.selectedInHouseRoom!.guestName} • ${store.selectedInHouseRoom!.reservationNumber}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF1E40AF),
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                          ],
                        ),
                      ),
                      if (store.orderType == PosOrderType.table &&
                          openOrder != null)
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: 'Move / Merge Table',
                          icon: Icon(Icons.swap_horiz,
                              color: barDarkGold, size: 20),
                          onPressed: () =>
                              _openTransferTableDialog(context, store),
                        ),
                      TextButton(
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        onPressed: () {
                          if (store.orderType == PosOrderType.room) {
                            store.openFloorForRooms();
                          } else {
                            store.setWaiterFloorMode(true);
                          }
                        },
                        child: const Text(
                          'Change',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1.5),

          // New Customer indicator or Running Open Table Banner
          if (store.orderType == PosOrderType.table && store.forceNewCustomerOrder)
            Container(
              margin: const EdgeInsets.fromLTRB(12, 10, 12, 4),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: const Color(0xFFF0FDF4),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFF15803D), width: 1.5),
              ),
              child: Row(
                children: [
                  const Icon(Icons.person_add_alt_1,
                      size: 18, color: Color(0xFF15803D)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'New Customer on ${store.activeTable}${store.selectedGuest != null ? ' • ${store.selectedGuest!.name}' : ''} (Separate Bill)',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF166534),
                      ),
                    ),
                  ),
                ],
              ),
            )
          else if (openOrder != null)
            Container(
              margin: const EdgeInsets.fromLTRB(12, 10, 12, 4),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF3C7),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: barDarkGold, width: 1.5),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.table_restaurant,
                          size: 20, color: barDarkGold),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Open Bill ${openOrder.id} • ₹${openOrder.total.toStringAsFixed(2)} sent',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF92400E),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: () =>
                            ReceiptPreviewDialog.show(context, openOrder),
                        child: const Text('View Bill',
                            style: TextStyle(
                                fontSize: 13, fontWeight: FontWeight.bold)),
                      ),
                      if (canSettleBills) ...[
                        const SizedBox(width: 6),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF15803D),
                            foregroundColor: Colors.white,
                            minimumSize: const Size(0, 34),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 6),
                          ),
                          onPressed: () => store.setNavKey('bills'),
                          icon: const Icon(Icons.receipt_long, size: 15),
                          label: const Text('Go to Bills',
                              style: TextStyle(
                                  fontSize: 13, fontWeight: FontWeight.bold)),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),

          Expanded(
            child: store.cart.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            isBar
                                ? Icons.local_bar_outlined
                                : Icons.restaurant_outlined,
                            size: 56,
                            color: const Color(0xFF94A3B8),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            isBar
                                ? 'Tap any drink on the left to add it to this bill'
                                : 'Tap any dish on the left to add it to this bill',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Color(0xFF374151),
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    itemCount: store.cart.length,
                    itemBuilder: (context, index) {
                      final item = store.cart[index];
                      return Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 5),
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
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
                                  Expanded(
                                    child: Text(
                                      item.displayName,
                                      style: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w800,
                                        color: Color(0xFF111827),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Text(
                                    '₹${(item.priceOverride * item.quantity).toStringAsFixed(0)}',
                                    style: const TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF111827),
                                    ),
                                  ),
                                ],
                              ),
                              if (item.note.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 3),
                                  child: Text(
                                    'Note: ${item.note}',
                                    style: const TextStyle(
                                      fontSize: 13,
                                      color: barDarkGold,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              const SizedBox(height: 4),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Row(
                                    children: [
                                      Semantics(
                                        button: true,
                                        label: 'Decrease quantity of ${item.displayName}',
                                        child: InkWell(
                                          onTap: () => store.updateQuantityByKey(
                                              item.cartKey, -1),
                                          borderRadius: BorderRadius.circular(8),
                                          child: Container(
                                            width: 36,
                                            height: 36,
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFFEE2E2),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                              border: Border.all(
                                                  color: const Color(0xFFC62828),
                                                  width: 1.5),
                                            ),
                                            child: const Icon(
                                              Icons.remove,
                                              size: 22,
                                              color: Color(0xFFC62828),
                                            ),
                                          ),
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 14, vertical: 2),
                                        child: Text(
                                          '${item.quantity}',
                                          style: const TextStyle(
                                            fontSize: 19,
                                            fontWeight: FontWeight.w800,
                                            color: Color(0xFF111827),
                                          ),
                                        ),
                                      ),
                                      Semantics(
                                        button: true,
                                        label: 'Increase quantity of ${item.displayName}',
                                        child: InkWell(
                                          onTap: () => store.updateQuantityByKey(
                                              item.cartKey, 1),
                                          borderRadius: BorderRadius.circular(8),
                                          child: Container(
                                            width: 36,
                                            height: 36,
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFDCFCE7),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                              border: Border.all(
                                                  color: const Color(0xFF15803D),
                                                  width: 1.5),
                                            ),
                                            child: const Icon(
                                              Icons.add,
                                              size: 22,
                                              color: Color(0xFF15803D),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        tooltip: 'Add / Edit Bar or Kitchen Note',
                                        icon: Icon(
                                          Icons.edit_note,
                                          size: 24,
                                          color: item.note.isNotEmpty
                                              ? barDarkGold
                                              : const Color(0xFF475569),
                                        ),
                                        onPressed: () =>
                                            _openInlineCartNoteDialog(
                                                context, store, item),
                                      ),
                                      IconButton(
                                        tooltip: 'Remove item',
                                        icon: const Icon(
                                          Icons.delete_outline,
                                          size: 24,
                                          color: Color(0xFFC62828),
                                        ),
                                        onPressed: () => store
                                            .removeFromCartByKey(item.cartKey),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),

          Container(
            padding: const EdgeInsets.all(14),
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(
                top: BorderSide(color: Color(0xFFCBD5E1), width: 1.5),
              ),
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(context).size.height * 0.62,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                // Guest CRM & Coupon selector
                Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        onTap: () => _openGuestCouponDialog(context, store),
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 9),
                          margin: const EdgeInsets.only(bottom: 10),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFF94A3B8)),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Flexible(
                                child: Text(
                                  store.selectedGuest != null
                                      ? ((store.hideRoomOccupantName &&
                                              store.selectedGuest!.id
                                                  .startsWith('room_'))
                                          ? 'Room ${store.roomNumber}${store.appliedCoupon != null ? ' • ${store.appliedCoupon!.code}' : ''}'
                                          : 'Guest: ${store.selectedGuest!.name}${store.appliedCoupon != null ? ' • ${store.appliedCoupon!.code}' : ''}')
                                      : (store.appliedCoupon != null
                                          ? 'Promo: ${store.appliedCoupon!.code}'
                                          : 'Guest / Promo Code >'),
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: (store.selectedGuest != null ||
                                            store.appliedCoupon != null)
                                        ? barDarkGold
                                        : const Color(0xFF111827),
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const Icon(Icons.chevron_right,
                                  size: 18, color: Color(0xFF111827)),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (canDiscounts && store.storeProfile.discountsEnabled) ...[
                      const SizedBox(width: 8),
                      InkWell(
                        onTap: () => _openAdHocDiscountDialog(context, store),
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 9),
                          margin: const EdgeInsets.only(bottom: 10),
                          decoration: BoxDecoration(
                            color: (store.isCompBill ||
                                    store.adHocDiscountValue > 0)
                                ? const Color(0xFFDCFCE7)
                                : const Color(0xFFFEF3C7),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: (store.isCompBill ||
                                      store.adHocDiscountValue > 0)
                                  ? const Color(0xFF15803D)
                                  : barDarkGold,
                            ),
                          ),
                          child: Text(
                            store.isCompBill
                                ? '100% Comp'
                                : (store.adHocDiscountValue > 0
                                    ? 'Disc Applied'
                                    : '% Disc / Comp'),
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF111827),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Expanded(
                      child: Text('Items Total',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              color: Color(0xFF374151),
                              fontSize: 14,
                              fontWeight: FontWeight.w600)),
                    ),
                    Text('₹${store.cartSubtotal.toStringAsFixed(2)}',
                        style: const TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w700)),
                  ],
                ),
                if (store.cartCouponDiscount > 0) ...[
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          'Coupon (${store.appliedCoupon?.code ?? 'PROMO'})',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Color(0xFF15803D),
                              fontSize: 13.5,
                              fontWeight: FontWeight.bold),
                        ),
                      ),
                      Text(
                        '-₹${store.cartCouponDiscount.toStringAsFixed(2)}',
                        style: const TextStyle(
                            color: Color(0xFF15803D),
                            fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ],
                if (store.cartAdHocDiscount > 0) ...[
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          store.isCompBill
                              ? '100% Comp (${store.adHocDiscountReason})'
                              : 'Manager Discount${store.adHocDiscountReason.isNotEmpty ? ' (${store.adHocDiscountReason})' : ''}',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Color(0xFF15803D),
                              fontSize: 13.5,
                              fontWeight: FontWeight.bold),
                        ),
                      ),
                      Text(
                        '-₹${store.cartAdHocDiscount.toStringAsFixed(2)}',
                        style: const TextStyle(
                            color: Color(0xFF15803D),
                            fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ],
                if (store.cartAlcoholSubtotal > 0) ...[
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                            store.storeProfile.liquorTaxPercent > 0
                                ? 'Bar Liquor (${store.storeProfile.liquorTaxLabel})'
                                : 'Liquor / Alcohol (No GST)',
                            overflow: TextOverflow.ellipsis,
                            style:
                                const TextStyle(color: Color(0xFF374151), fontSize: 13)),
                      ),
                      Text(
                          '₹${store.cartAlcoholSubtotal.toStringAsFixed(2)}',
                          style: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w600)),
                    ],
                  ),
                ],
                if (store.cartLiquorTax > 0) ...[
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                            '${store.storeProfile.liquorTaxLabel} (${store.storeProfile.liquorTaxPercent.toStringAsFixed(1)}%)',
                            overflow: TextOverflow.ellipsis,
                            style:
                                const TextStyle(color: Color(0xFF374151), fontSize: 13)),
                      ),
                      Text(
                          '₹${store.cartLiquorTax.toStringAsFixed(2)}',
                          style: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w600)),
                    ],
                  ),
                ],
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                          store.cartAlcoholSubtotal > 0
                              ? 'Food GST (5%)'
                              : 'GST Tax (5%)',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Color(0xFF374151), fontSize: 14)),
                    ),
                    Text(
                        '₹${(store.cartCGST + store.cartSGST).toStringAsFixed(2)}',
                        style: const TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w600)),
                  ],
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Checkbox(
                            value: store.includeServiceCharge,
                            onChanged: (v) =>
                                store.toggleServiceCharge(v ?? false),
                            visualDensity: VisualDensity.compact,
                          ),
                          const Flexible(
                            child: Text('Service Charge (5%)',
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    color: Color(0xFF374151), fontSize: 14)),
                          ),
                        ],
                      ),
                    ),
                    Text('₹${store.cartServiceCharge.toStringAsFixed(2)}',
                        style: const TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w600)),
                  ],
                ),
                if (store.cart.any((c) => c.product.type == 'kitchen'))
                  Row(
                    children: [
                      Checkbox(
                        value: store.cartCourseHold,
                        onChanged: (v) => store.toggleCartCourseHold(v ?? false),
                        visualDensity: VisualDensity.compact,
                      ),
                      const Expanded(
                        child: Text(
                          'Hold Kitchen Course (Fire Later on KDS)',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Color(0xFF92400E),
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                if (store.cartRoundOff.abs() > 0.001) ...[
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Expanded(
                        child: Text('Round-Off',
                            overflow: TextOverflow.ellipsis,
                            style:
                                TextStyle(color: Color(0xFF475569), fontSize: 13)),
                      ),
                      Text(
                        '${store.cartRoundOff >= 0 ? '+' : '-'}₹${store.cartRoundOff.abs().toStringAsFixed(2)}',
                        style: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ],
                const Divider(),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Expanded(
                      child: Text('Total to Pay',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF111827))),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Text(
                          '₹${store.cartGrandTotal.toStringAsFixed(2)}',
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            color: accentColor,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: isBar ? barGold : restRed,
                      foregroundColor:
                          isBar ? const Color(0xFF111827) : Colors.white,
                      minimumSize: const Size(0, 52),
                    ),
                    icon: const Icon(Icons.receipt_long, size: 20),
                    onPressed: store.cart.isEmpty
                        ? null
                        : () => _sendOrderToBilling(context, store),
                    label: Text(
                      store.orderType == PosOrderType.takeaway
                          ? 'Send to Billing (Takeaway) • ₹${store.cartGrandTotal.toStringAsFixed(0)}'
                          : (store.orderType == PosOrderType.room
                              ? 'Send to Billing (${store.roomNumber.isNotEmpty ? 'Rm ${store.roomNumber}' : 'Select Room'}) • ₹${store.cartGrandTotal.toStringAsFixed(0)}'
                              : 'Send to Billing (${store.activeTable}) • ₹${store.cartGrandTotal.toStringAsFixed(0)}'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                      horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFBEB),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFFDE68A)),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.info_outline,
                          size: 15, color: Color(0xFF92400E)),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Sends order to Orders (KOT/BOT) & Bills. Collect payment & print receipt in the Bills section.',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF92400E),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
