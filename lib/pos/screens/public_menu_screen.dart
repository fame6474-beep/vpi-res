import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../services/api_service.dart';
import '../models/models.dart';
import '../services/pdf_export_service.dart';
import '../state/pos_store.dart';

/// Read-only public Digital Menu & Tariff card opened via Table/Room QR codes.
/// Intentionally displays menu items and rates only (no ordering or booking UI).
class PublicMenuScreen extends StatefulWidget {
  final String? tableName;
  final String? roomNumber;
  final VoidCallback? onClose;

  const PublicMenuScreen({
    super.key,
    this.tableName,
    this.roomNumber,
    this.onClose,
  });

  @override
  State<PublicMenuScreen> createState() => _PublicMenuScreenState();
}

class _PublicMenuScreenState extends State<PublicMenuScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  late String _selectedVenue;
  String _sectionFilter = 'all'; // 'all' | 'bar' | 'restaurant'
  String _categoryFilter = 'All';
  String _dietaryFilter = 'All'; // 'All' | 'Veg' | 'Non-Veg'
  StoreProfile? _remoteProfile;

  @override
  void initState() {
    super.initState();
    final t = (widget.tableName ?? '').trim().toLowerCase();
    if ((widget.roomNumber ?? '').trim().isNotEmpty) {
      _selectedVenue = 'restaurant_2';
    } else if (t.startsWith('eb-') || t.contains('exec')) {
      _selectedVenue = 'restaurant_1';
    } else if (t.contains('table') ||
        t.contains('family') ||
        t.contains('rooftop') ||
        t.contains('poolside') ||
        t.contains('garden')) {
      _selectedVenue = 'restaurant_2';
    } else {
      _selectedVenue = 'local_bar';
    }
    if (!WidgetsBinding.instance.runtimeType.toString().contains('Test')) {
      _loadRemoteProfile();
    }
  }

  Future<void> _loadRemoteProfile() async {
    try {
      final raw = await ApiService().getPosStoreProfile();
      if (!mounted || raw == null || raw.isEmpty) return;
      setState(() {
        _remoteProfile = StoreProfile.fromMap(raw);
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  String get _targetDisplay {
    final rm = (widget.roomNumber ?? '').trim();
    if (rm.isNotEmpty) return 'Room $rm';
    final tb = (widget.tableName ?? '').trim();
    if (tb.isNotEmpty) return tb;
    return 'Guest Digital Menu';
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<POSStore>();
    final activeProfile = _remoteProfile ?? store.storeProfile;
    final headerStore = PdfExportService.resolveStoreProfile(activeProfile);

    final barEnabled = activeProfile.barBillingEnabled;
    final kitchenEnabled = activeProfile.kitchenBillingEnabled;
    if (_sectionFilter == 'bar' && !barEnabled && kitchenEnabled) {
      _sectionFilter = 'restaurant';
    } else if (_sectionFilter == 'restaurant' && !kitchenEnabled && barEnabled) {
      _sectionFilter = 'bar';
    }

    final disabledCats =
        activeProfile.disabledCategories.map((c) => c.toLowerCase()).toSet();

    final baseProducts = store.allProducts.where((p) {
      if (!p.isAvailable) return false;
      if (disabledCats.contains(p.category.toLowerCase())) return false;
      if (p.section == 'bar' && !barEnabled) return false;
      if (p.section == 'restaurant' && !kitchenEnabled) return false;
      if (_sectionFilter == 'bar' && p.section != 'bar') return false;
      if (_sectionFilter == 'restaurant' && p.section != 'restaurant') {
        return false;
      }
      return true;
    }).toList();

    final categorySet = <String>{'All'};
    for (final p in baseProducts) {
      categorySet.add(p.category);
    }
    final categories = categorySet.toList();
    if (!categories.contains(_categoryFilter)) {
      _categoryFilter = 'All';
    }

    final q = _searchCtrl.text.trim().toLowerCase();
    final filtered = baseProducts.where((p) {
      if (_categoryFilter != 'All' && p.category != _categoryFilter) {
        return false;
      }
      if (_dietaryFilter == 'Veg' && !p.isVeg) return false;
      if (_dietaryFilter == 'Non-Veg' &&
          (p.isVeg ||
              (p.section == 'bar' && p.category != 'Mixers & Snacks'))) {
        return false;
      }
      if (q.isNotEmpty &&
          !p.name.toLowerCase().contains(q) &&
          !p.category.toLowerCase().contains(q)) {
        return false;
      }
      return true;
    }).toList();

    const gold = Color(0xFFFFC107);
    const darkGold = Color(0xFFB45309);
    const restRed = Color(0xFFC62828);

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 1,
        leading: widget.onClose != null
            ? IconButton(
                tooltip: 'Back to QR Codes',
                icon: const Icon(Icons.arrow_back, color: Color(0xFF111827)),
                onPressed: widget.onClose,
              )
            : Padding(
                padding: const EdgeInsets.only(left: 14),
                child: Image.asset(
                  'assets/images/logo.png',
                  width: 32,
                  height: 32,
                  errorBuilder: (_, _, _) => const Icon(
                    Icons.restaurant_menu,
                    color: darkGold,
                    size: 26,
                  ),
                ),
              ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              headerStore.hotelName,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: Color(0xFF111827),
              ),
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              '$_targetDisplay • Menu & Rates Only',
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: Color(0xFF475569),
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
        actions: [
          Container(
            margin: const EdgeInsets.only(right: 14),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: const Color(0xFFFEF3C7),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: darkGold),
            ),
            child: const Text(
              'RATES ONLY',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: darkGold,
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (barEnabled && kitchenEnabled)
                      SegmentedButton<String>(
                        segments: const [
                          ButtonSegment(value: 'all', label: Text('All')),
                          ButtonSegment(value: 'bar', label: Text('Bar')),
                          ButtonSegment(
                              value: 'restaurant', label: Text('Food & Juice')),
                        ],
                        selected: {_sectionFilter},
                        onSelectionChanged: (s) => setState(() {
                          _sectionFilter = s.first;
                          _categoryFilter = 'All';
                        }),
                      ),
                    ChoiceChip(
                      selected: _selectedVenue == 'local_bar',
                      selectedColor: gold,
                      label: Text(
                        '${activeProfile.localBarName} Rates',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                        ),
                      ),
                      onSelected: (_) =>
                          setState(() => _selectedVenue = 'local_bar'),
                    ),
                    ChoiceChip(
                      selected: _selectedVenue != 'local_bar',
                      selectedColor: const Color(0xFFFEE2E2),
                      label: Text(
                        '${activeProfile.restaurant1Name} / ${activeProfile.restaurant2Name} (+₹${activeProfile.restaurantAlcoholSurcharge.toStringAsFixed(0)} Alc)',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                        ),
                      ),
                      onSelected: (_) =>
                          setState(() => _selectedVenue = 'restaurant_1'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _searchCtrl,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          isDense: true,
                          prefixIcon: const Icon(Icons.search, size: 20),
                          hintText: 'Search dishes, drinks, or juices...',
                          filled: true,
                          fillColor: const Color(0xFFF1F5F9),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide.none,
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    DropdownButton<String>(
                      value: _dietaryFilter,
                      items: const [
                        DropdownMenuItem(value: 'All', child: Text('All')),
                        DropdownMenuItem(value: 'Veg', child: Text('Veg')),
                        DropdownMenuItem(
                            value: 'Non-Veg', child: Text('Non-Veg')),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _dietaryFilter = v);
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 36,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: categories.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (_, i) {
                      final cat = categories[i];
                      final sel = cat == _categoryFilter;
                      return ChoiceChip(
                        selected: sel,
                        selectedColor: restRed,
                        label: Text(
                          cat,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: sel ? Colors.white : const Color(0xFF1F2937),
                          ),
                        ),
                        onSelected: (_) =>
                            setState(() => _categoryFilter = cat),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: filtered.isEmpty
                ? const Center(
                    child: Text(
                      'No menu items match this filter.',
                      style: TextStyle(fontSize: 15, color: Color(0xFF475569)),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(14),
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (_, idx) {
                      final p = filtered[idx];
                      final isMlSpirit =
                          p.unit == 'ml' && p.deductionPerUnit == 30;
                      final effPrice = store.effectivePriceForProduct(
                        p,
                        venueId: _selectedVenue,
                      );
                      final p60 = isMlSpirit
                          ? store.pourPrice(p, 60, venueId: _selectedVenue)
                          : 0.0;
                      final p90 = isMlSpirit
                          ? store.pourPrice(p, 90, venueId: _selectedVenue)
                          : 0.0;
                      final p750 = isMlSpirit
                          ? store.pourPrice(p, 750, venueId: _selectedVenue)
                          : 0.0;

                      final customRates = (!isMlSpirit &&
                              p.customModifiers.isNotEmpty)
                          ? p.customModifiers
                              .where((m) =>
                                  (m['price'] as num?) != null &&
                                  (m['price'] as num).toDouble() > 0)
                              .map((m) {
                                final lbl = m['label']?.toString() ?? '';
                                final pr = (m['price'] as num).toDouble() +
                                    store.venueAlcoholSurchargeForProduct(
                                      p,
                                      venueId: _selectedVenue,
                                    );
                                return '$lbl: ₹${pr.toStringAsFixed(0)}';
                              })
                              .join(' • ')
                          : '';

                      return Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: SizedBox(
                                width: 68,
                                height: 68,
                                child: p.imageUrl.isNotEmpty
                                    ? Image.network(
                                        p.imageUrl,
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, _, _) => Image.asset(
                                          'assets/images/${p.id}.jpg',
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, _, _) =>
                                              _placeholderThumb(p),
                                        ),
                                      )
                                    : Image.asset(
                                        'assets/images/${p.id}.jpg',
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, _, _) =>
                                            _placeholderThumb(p),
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
                                        width: 12,
                                        height: 12,
                                        decoration: BoxDecoration(
                                          border: Border.all(
                                            color: p.isVeg
                                                ? const Color(0xFF15803D)
                                                : (p.section == 'bar' &&
                                                        p.category !=
                                                            'Mixers & Snacks'
                                                    ? darkGold
                                                    : restRed),
                                            width: 1.5,
                                          ),
                                          borderRadius:
                                              BorderRadius.circular(3),
                                        ),
                                        child: Center(
                                          child: CircleAvatar(
                                            radius: 3,
                                            backgroundColor: p.isVeg
                                                ? const Color(0xFF15803D)
                                                : (p.section == 'bar' &&
                                                        p.category !=
                                                            'Mixers & Snacks'
                                                    ? darkGold
                                                    : restRed),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          p.name,
                                          style: const TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w800,
                                            color: Color(0xFF111827),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    p.category,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF64748B),
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  if (isMlSpirit)
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 4,
                                      children: [
                                        _ratePill(
                                            '30ml ₹${effPrice.toStringAsFixed(0)}'),
                                        _ratePill(
                                            '60ml ₹${p60.toStringAsFixed(0)}'),
                                        _ratePill(
                                            '90ml ₹${p90.toStringAsFixed(0)}'),
                                        _ratePill(
                                            '750ml ₹${p750.toStringAsFixed(0)}'),
                                      ],
                                    )
                                  else
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 4,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 4,
                                          ),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFFEF3C7),
                                            borderRadius:
                                                BorderRadius.circular(8),
                                          ),
                                          child: Text(
                                            '₹${effPrice.toStringAsFixed(0)}',
                                            style: const TextStyle(
                                              fontSize: 14.5,
                                              fontWeight: FontWeight.w900,
                                              color: Color(0xFF92400E),
                                            ),
                                          ),
                                        ),
                                        if (customRates.isNotEmpty)
                                          Text(
                                            customRates,
                                            style: const TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                              color: Color(0xFF374151),
                                            ),
                                          ),
                                      ],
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
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: const BoxDecoration(
              color: Color(0xFF0F172A),
            ),
            child: Text(
              'Digital Menu & Tariff Card only • For orders call steward / Reception (${headerStore.phone})',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _ratePill(String label) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: const Color(0xFFCBD5E1)),
        ),
        child: Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            color: Color(0xFF111827),
          ),
        ),
      );

  Widget _placeholderThumb(Product p) => Container(
        color: const Color(0xFFF1F5F9),
        child: Icon(
          p.section == 'bar' ? Icons.local_bar : Icons.restaurant,
          color: const Color(0xFF94A3B8),
          size: 28,
        ),
      );
}
