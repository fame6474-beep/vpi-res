import '../models/models.dart';

class AIInventoryService {
  /// Generates intelligent stock tracking & auto-reorder suggestions
  /// based on remaining stock ratio, deduction unit, and recent sales velocity.
  static List<ReorderSuggestion> generateReorderSuggestions(
    List<Product> products,
    List<BillOrder> orders,
  ) {
    // Count units sold per product from recent orders
    final Map<String, int> recentUnitsSold = {};
    for (final order in orders) {
      for (final item in order.items) {
        final pid = item['productId']?.toString() ?? '';
        final qty = (item['quantity'] as num?)?.toInt() ?? 0;
        recentUnitsSold[pid] = (recentUnitsSold[pid] ?? 0) + qty;
      }
    }

    final List<ReorderSuggestion> suggestions = [];

    for (final p in products) {
      final ratio = p.stockRatio;
      final soldCount = (recentUnitsSold[p.id] ?? 0) + p.totalSoldUnits;

      // Baseline daily burn rate: at least 2 servings/day or observed velocity
      final dailyServings = soldCount > 0 ? (soldCount / 1.0).clamp(2.0, 60.0) : 3.0;
      final dailyVolumeBurn = dailyServings * p.deductionPerUnit;
      final daysLeft = dailyVolumeBurn > 0 ? (p.stockLeft / dailyVolumeBurn) : 99.0;

      if (ratio <= 0.40 || daysLeft <= 4.0) {
        String urgency = 'WATCH';
        if (ratio <= 0.15 || daysLeft <= 1.5) {
          urgency = 'CRITICAL';
        } else if (ratio <= 0.28 || daysLeft <= 3.0) {
          urgency = 'LOW';
        }

        // Target 7-day buffer up to maxStock, rounded to bottle/case increments
        final deficit = (p.maxStock - p.stockLeft).clamp(0, p.maxStock);
        int suggested = deficit;
        if (p.unit == 'ml') {
          // Round up to nearest 750ml bottle
          final bottles = ((deficit > 0 ? deficit : 1500) / 750).ceil();
          suggested = bottles * 750;
        } else {
          // Round up to nearest 12-pack case for beers or 10 pcs for others
          final pack = p.category == 'Beers' ? 12 : 10;
          final packs = ((deficit > 0 ? deficit : pack) / pack).ceil();
          suggested = packs * pack;
        }

        final reason = soldCount > 0
            ? 'High velocity ($soldCount sold recently) • ~${daysLeft.toStringAsFixed(1)} days left'
            : 'Stock at ${(ratio * 100).toStringAsFixed(0)}% capacity • ~${daysLeft.toStringAsFixed(1)} days left';

        suggestions.add(
          ReorderSuggestion(
            product: p,
            estimatedDaysLeft: daysLeft,
            suggestedReorderAmount: suggested,
            urgency: urgency,
            reason: reason,
          ),
        );
      }
    }

    suggestions.sort((a, b) {
      const rank = {'CRITICAL': 0, 'LOW': 1, 'WATCH': 2};
      final r = (rank[a.urgency] ?? 3).compareTo(rank[b.urgency] ?? 3);
      if (r != 0) return r;
      return a.estimatedDaysLeft.compareTo(b.estimatedDaysLeft);
    });

    return suggestions;
  }
}
