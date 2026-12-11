import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/models.dart';
import '../state/pos_store.dart';

/// Shared Menu, Pricing, COGS, Allergens & Combo/BOM CRUD Manager used in both POS & Hotel Admin.
class MenuManagerPanel extends StatefulWidget {
  const MenuManagerPanel({super.key});

  static Future<void> showModal(BuildContext context) {
    return showDialog(
      context: context,
      builder: (_) => Dialog(
        insetPadding: const EdgeInsets.all(24),
        backgroundColor: const Color(0xFFF5F6F8),
        surfaceTintColor: const Color(0xFFF5F6F8),
        child: SizedBox(
          width: 1120,
          height: 760,
          child: Scaffold(
            backgroundColor: const Color(0xFFF5F6F8),
            appBar: AppBar(
              backgroundColor: Colors.white,
              title: const Text(
                'Menu, Catalog, Pricing & Combo Builder',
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
    );
  }

  static Future<void> openItemEditor(
    BuildContext context,
    POSStore store, {
    Product? existing,
  }) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final priceCtrl = TextEditingController(
      text: existing != null ? existing.price.toStringAsFixed(0) : '',
    );
    final costCtrl = TextEditingController(
      text: existing != null && existing.costPrice > 0
          ? existing.costPrice.toStringAsFixed(0)
          : '',
    );
    final stockCtrl = TextEditingController(
      text: existing != null ? '${existing.stockLeft}' : '50',
    );
    final imgCtrl = TextEditingController(text: existing?.imageUrl ?? '');
    final variantLabelCtrl = TextEditingController();
    final variantPriceCtrl = TextEditingController();

    String section = existing?.section ?? store.activeSection;
    String category = existing?.category ??
        (section == 'bar' ? 'Spirits' : 'Kerala Specials');
    bool isVeg = existing?.isVeg ?? false;
    bool isAvailable = existing?.isAvailable ?? true;
    String unit =
        existing?.unit ?? (section == 'bar' && category == 'Spirits' ? 'ml' : 'pcs');
    int deduction = existing?.deductionPerUnit ?? (unit == 'ml' ? 30 : 1);
    final Set<String> selectedAllergens = {...?existing?.allergens};
    final List<Map<String, dynamic>> bomList =
        existing?.recipeBom.map((e) => Map<String, dynamic>.from(e)).toList() ??
            [];
    final List<Map<String, dynamic>> modifiersList =
        existing?.customModifiers
                .map((e) => Map<String, dynamic>.from(e))
                .toList() ??
            [];

    final bomCandidates = store.allProducts
        .where((p) => p.id != existing?.id)
        .toList();
    String? bomProdId =
        bomCandidates.isNotEmpty ? bomCandidates.first.id : null;
    final bomQtyCtrl = TextEditingController(text: '1');

    const availableAllergens = [
      'Dairy',
      'Nuts',
      'Gluten',
      'Shellfish',
      'Seafood',
      'Egg',
      'Soy',
    ];

    try {
      await showDialog(
        context: context,
        useRootNavigator: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          final cats = (section == 'bar'
                  ? store.barCategories
                  : store.restaurantCategories)
              .where((c) => c != 'All')
              .toSet()
              .toList();
          if (!cats.contains(category) && cats.isNotEmpty) {
            category = cats.first;
          }
          return AlertDialog(
            title: Text(
              existing == null ? 'Add Menu Item / Combo' : 'Edit ${existing.name}',
            ),
            content: SizedBox(
              width: 560,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: SegmentedButton<String>(
                            segments: const [
                              ButtonSegment(value: 'bar', label: Text('Bar')),
                              ButtonSegment(
                                  value: 'restaurant', label: Text('Restaurant')),
                            ],
                            selected: {section},
                            onSelectionChanged: (s) => setDlgState(() {
                              section = s.first;
                              unit = section == 'bar' ? 'ml' : 'pcs';
                              deduction = unit == 'ml' ? 30 : 1;
                            }),
                          ),
                        ),
                        const SizedBox(width: 12),
                        FilterChip(
                          label: Text(isAvailable ? 'Enabled' : 'Disabled'),
                          selected: isAvailable,
                          selectedColor: const Color(0xFFDCFCE7),
                          onSelected: (v) => setDlgState(() => isAvailable = v),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Dish / Drink / Combo Name',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: priceCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Sale Price (₹)',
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
                              labelText: 'COGS / Cost (₹)',
                              hintText: 'Auto 35-45% if blank',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: stockCtrl,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: 'Stock ($unit)',
                              border: const OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: category,
                            decoration: const InputDecoration(
                              labelText: 'Category',
                              border: OutlineInputBorder(),
                            ),
                            items: cats
                                .map((c) => DropdownMenuItem(
                                    value: c, child: Text(c)))
                                .toList(),
                            onChanged: (v) {
                              if (v != null) setDlgState(() => category = v);
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: unit,
                            decoration: const InputDecoration(
                              labelText: 'Unit',
                              border: OutlineInputBorder(),
                            ),
                            items: const [
                              DropdownMenuItem(value: 'pcs', child: Text('pcs (Portion/Bottle)')),
                              DropdownMenuItem(value: 'ml', child: Text('ml (Peg Pour)')),
                            ],
                            onChanged: (v) {
                              if (v != null) {
                                setDlgState(() {
                                  unit = v;
                                  deduction = v == 'ml' ? 30 : 1;
                                });
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          section == 'restaurant'
                              ? 'Dietary Type (Veg / Non-Veg)'
                              : 'Dietary Tag (Food / Bar Snack)',
                          style: const TextStyle(
                              fontWeight: FontWeight.w700, fontSize: 13),
                        ),
                        const SizedBox(height: 6),
                        SizedBox(
                          width: double.infinity,
                          child: SegmentedButton<bool>(
                            segments: const [
                              ButtonSegment(
                                value: true,
                                icon: Icon(Icons.eco,
                                    size: 16, color: Color(0xFF15803D)),
                                label: Text('Veg'),
                              ),
                              ButtonSegment(
                                value: false,
                                icon: Icon(Icons.restaurant,
                                    size: 16, color: Color(0xFFC62828)),
                                label: Text('Non-Veg'),
                              ),
                            ],
                            selected: {isVeg},
                            onSelectionChanged: (s) =>
                                setDlgState(() => isVeg = s.first),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: imgCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Image URL / Path (Optional)',
                        hintText: 'https://... or leave blank for built-in photo',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Allergen Tags',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: availableAllergens.map((alg) {
                        final has = selectedAllergens.contains(alg);
                        return FilterChip(
                          label: Text(alg, style: const TextStyle(fontSize: 12)),
                          selected: has,
                          selectedColor: const Color(0xFFFEE2E2),
                          onSelected: (v) => setDlgState(() {
                            if (v) {
                              selectedAllergens.add(alg);
                            } else {
                              selectedAllergens.remove(alg);
                            }
                          }),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Custom Variants / Add-ons (Optional)',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: variantLabelCtrl,
                            decoration: const InputDecoration(
                              isDense: true,
                              labelText: 'Variant Label (e.g. Family Pack)',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: variantPriceCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              isDense: true,
                              labelText: 'Price ₹',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          onPressed: () {
                            final lbl = variantLabelCtrl.text.trim();
                            final p =
                                double.tryParse(variantPriceCtrl.text.trim()) ??
                                    0.0;
                            if (lbl.isEmpty || p <= 0) return;
                            setDlgState(() {
                              modifiersList.add({'label': lbl, 'price': p});
                              variantLabelCtrl.clear();
                              variantPriceCtrl.clear();
                            });
                          },
                          child: const Text('+ Variant'),
                        ),
                      ],
                    ),
                    if (modifiersList.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        children: List.generate(modifiersList.length, (i) {
                          final m = modifiersList[i];
                          return Chip(
                            label: Text('${m['label']} (₹${m['price']})',
                                style: const TextStyle(fontSize: 11.5)),
                            onDeleted: () =>
                                setDlgState(() => modifiersList.removeAt(i)),
                          );
                        }),
                      ),
                    ],
                    const SizedBox(height: 12),
                    const Text(
                      'Combo / Recipe BOM Components (Auto-Deduct on Sale)',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                    const SizedBox(height: 6),
                    if (store.allProducts.isNotEmpty)
                      Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: DropdownButtonFormField<String>(
                              initialValue: bomProdId,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                isDense: true,
                                labelText: 'Component Item',
                                border: OutlineInputBorder(),
                              ),
                              items: bomCandidates
                                  .map((p) => DropdownMenuItem(
                                        value: p.id,
                                        child: Text(
                                          '${p.name} (${p.unit})',
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ))
                                  .toList(),
                              onChanged: (v) => setDlgState(() => bomProdId = v),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: bomQtyCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                isDense: true,
                                labelText: 'Qty/ml',
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          ElevatedButton(
                            onPressed: () {
                              final qty = int.tryParse(bomQtyCtrl.text.trim()) ?? 0;
                              if (bomProdId == null || qty <= 0) return;
                              final ing = store.allProducts
                                  .where((p) => p.id == bomProdId)
                                  .firstOrNull;
                              if (ing == null) return;
                              setDlgState(() {
                                bomList.add({
                                  'productId': ing.id,
                                  'qty': qty,
                                  'label': '${ing.name} $qty${ing.unit}',
                                });
                              });
                            },
                            child: const Text('+ Add'),
                          ),
                        ],
                      ),
                    if (bomList.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        children: List.generate(bomList.length, (i) {
                          final b = bomList[i];
                          return Chip(
                            label: Text('${b['label'] ?? b['productId']}',
                                style: const TextStyle(fontSize: 11.5)),
                            onDeleted: () =>
                                setDlgState(() => bomList.removeAt(i)),
                          );
                        }),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              if (existing != null)
                TextButton(
                  onPressed: () {
                    store.deleteProduct(existing.id);
                    Navigator.pop(ctx);
                  },
                  child: const Text('Delete',
                      style: TextStyle(
                        color: Color(0xFFC62828),
                        fontWeight: FontWeight.bold,
                      )),
                ),
              OutlinedButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: () {
                  final name = nameCtrl.text.trim();
                  final price = double.tryParse(priceCtrl.text.trim()) ?? 0;
                  final cost = double.tryParse(costCtrl.text.trim()) ?? 0;
                  final stock = int.tryParse(stockCtrl.text.trim()) ?? 50;
                  if (name.isEmpty || price <= 0) return;
                  if (existing != null) {
                    store.updateProduct(
                      existing.copyWith(
                        name: name,
                        price: price,
                        costPrice: cost,
                        category: category,
                        section: section,
                        type: section == 'bar' ? 'bar' : 'kitchen',
                        isVeg: isVeg,
                        isAvailable: isAvailable,
                        imageUrl: imgCtrl.text.trim(),
                        allergens: selectedAllergens.toList(),
                        customModifiers: modifiersList,
                        recipeBom: bomList,
                        unit: unit,
                        deductionPerUnit: deduction,
                        stockLeft: stock,
                        maxStock: stock > existing.maxStock
                            ? stock
                            : existing.maxStock,
                      ),
                    );
                  } else {
                    store.addProduct(
                      Product(
                        id: DateTime.now().millisecondsSinceEpoch.toString(),
                        name: name,
                        price: price,
                        costPrice: cost,
                        category: category,
                        section: section,
                        type: section == 'bar' ? 'bar' : 'kitchen',
                        isVeg: isVeg,
                        isAvailable: isAvailable,
                        imageUrl: imgCtrl.text.trim(),
                        allergens: selectedAllergens.toList(),
                        customModifiers: modifiersList,
                        recipeBom: bomList,
                        stockLeft: stock,
                        maxStock: stock < 100 ? 100 : stock,
                        unit: unit,
                        deductionPerUnit: deduction,
                      ),
                    );
                  }
                  Navigator.pop(ctx);
                },
                child: const Text('Save Item'),
              ),
            ],
          );
        },
      ),
    );
    } finally {
      nameCtrl.dispose();
      priceCtrl.dispose();
      costCtrl.dispose();
      stockCtrl.dispose();
      imgCtrl.dispose();
      variantLabelCtrl.dispose();
      variantPriceCtrl.dispose();
      bomQtyCtrl.dispose();
    }
  }

  @override
  State<MenuManagerPanel> createState() => _MenuManagerPanelState();
}

class _MenuManagerPanelState extends State<MenuManagerPanel> {
  String _sectionFilter = 'all'; // 'all' | 'bar' | 'restaurant'
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final store = context.watch<POSStore>();
    final items = store.allProducts.where((p) {
      if (_sectionFilter != 'all' && p.section != _sectionFilter) return false;
      if (_query.isNotEmpty &&
          !p.name.toLowerCase().contains(_query.toLowerCase()) &&
          !p.category.toLowerCase().contains(_query.toLowerCase())) {
        return false;
      }
      return true;
    }).toList();

    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 10,
            children: [
              SizedBox(
                width: 280,
                child: TextField(
                  onChanged: (v) => setState(() => _query = v),
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Search menu items or categories...',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'all', label: Text('All')),
                  ButtonSegment(value: 'bar', label: Text('Bar')),
                  ButtonSegment(value: 'restaurant', label: Text('Restaurant')),
                ],
                selected: {_sectionFilter},
                onSelectionChanged: (s) =>
                    setState(() => _sectionFilter = s.first),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFC62828),
                  foregroundColor: Colors.white,
                ),
                onPressed: () =>
                    MenuManagerPanel.openItemEditor(context, store),
                icon: const Icon(Icons.add),
                label: const Text('Add Item / Build Combo'),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Expanded(
            child: ListView.separated(
              itemCount: items.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, idx) {
                final p = items[idx];
                final cost = p.effectiveCostPrice;
                final marginPct =
                    p.price > 0 ? ((p.price - cost) / p.price * 100) : 0.0;
                return Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: p.isAvailable ? Colors.white : const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: p.isAvailable
                          ? const Color(0xFFCBD5E1)
                          : const Color(0xFF94A3B8),
                    ),
                  ),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          width: 48,
                          height: 48,
                          color: const Color(0xFFF8FAFC),
                          child: p.imageUrl.isNotEmpty
                              ? Image.network(
                                  p.imageUrl,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) => Icon(
                                    p.section == 'bar'
                                        ? Icons.local_bar
                                        : Icons.restaurant,
                                  ),
                                )
                              : Image.asset(
                                  'assets/images/${p.id}.jpg',
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) => Icon(
                                    p.section == 'bar'
                                        ? Icons.local_bar
                                        : Icons.restaurant,
                                  ),
                                ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 6,
                              children: [
                                Text(
                                  p.name,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 15,
                                    color: p.isAvailable
                                        ? const Color(0xFF111827)
                                        : const Color(0xFF64748B),
                                  ),
                                ),
                                if (!p.isAvailable)
                                  const Text(
                                    '[DISABLED]',
                                    style: TextStyle(
                                      color: Color(0xFFC62828),
                                      fontSize: 11,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                              ],
                            ),
                            Text(
                              '${p.section.toUpperCase()} • ${p.category} • Price ₹${p.price.toStringAsFixed(0)} • COGS ₹${cost.toStringAsFixed(0)} (${marginPct.toStringAsFixed(0)}% margin)',
                              style: const TextStyle(
                                  fontSize: 12.5, color: Color(0xFF475569)),
                            ),
                            if (p.allergens.isNotEmpty || p.recipeBom.isNotEmpty)
                              Text(
                                '${p.allergens.isNotEmpty ? 'Allergens: ${p.allergens.join(', ')}' : ''}'
                                '${p.allergens.isNotEmpty && p.recipeBom.isNotEmpty ? ' • ' : ''}'
                                '${p.recipeBom.isNotEmpty ? 'Combo BOM: ${p.recipeBom.map((b) => b['label']).join(' + ')}' : ''}',
                                style: const TextStyle(
                                    fontSize: 11.5,
                                    color: Color(0xFF6D28D9),
                                    fontWeight: FontWeight.w600),
                              ),
                          ],
                        ),
                      ),
                      Switch(
                        value: p.isAvailable,
                        onChanged: (v) =>
                            store.updateProduct(p.copyWith(isAvailable: v)),
                      ),
                      IconButton(
                        tooltip: 'Edit Item',
                        icon: const Icon(Icons.edit_outlined),
                        onPressed: () => MenuManagerPanel.openItemEditor(
                          context,
                          store,
                          existing: p,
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
