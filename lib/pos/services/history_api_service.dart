import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../../services/api_service.dart';
import '../models/models.dart';

/// Persists full bills/receipts & KOT history to the local Node SQLite/JSON API
/// (`GET/POST/DELETE /api/orders` and `/api/kots`) when running on localhost Web.
class HistoryApiService {
  static const Duration _timeout = Duration(seconds: 4);

  String? get _baseOrigin {
    if (!kIsWeb) return null;
    if (!ApiService.isLocalhost) return null;
    final origin = Uri.base.origin;
    if (!origin.startsWith('http')) return null;
    return origin;
  }

  Future<List<BillOrder>?> fetchOrders() async {
    final base = _baseOrigin;
    if (base == null) return null;
    try {
      final res = await http
          .get(Uri.parse('$base/api/orders'))
          .timeout(_timeout);
      if (res.statusCode != 200) return null;
      final ctype = (res.headers['content-type'] ?? '').toLowerCase();
      if (!ctype.contains('application/json')) return null;
      final decoded = jsonDecode(res.body) as Map<String, dynamic>;
      final list = (decoded['orders'] as List<dynamic>? ?? [])
          .map((e) => BillOrder.fromMap(Map<String, dynamic>.from(e as Map)))
          .toList();
      return list;
    } catch (_) {
      return null;
    }
  }

  Future<void> upsertOrder(BillOrder order) async {
    final base = _baseOrigin;
    if (base == null) return;
    try {
      await http
          .post(
            Uri.parse('$base/api/orders'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(order.toMap()),
          )
          .timeout(_timeout);
    } catch (_) {}
  }

  Future<void> upsertOrdersBulk(List<BillOrder> orders) async {
    final base = _baseOrigin;
    if (base == null || orders.isEmpty) return;
    try {
      await http
          .post(
            Uri.parse('$base/api/orders/bulk'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'orders': orders.map((o) => o.toMap()).toList()}),
          )
          .timeout(_timeout);
    } catch (_) {}
  }

  Future<void> deleteOrder(String orderId) async {
    final base = _baseOrigin;
    if (base == null) return;
    try {
      await http
          .delete(Uri.parse('$base/api/orders/${Uri.encodeComponent(orderId)}'))
          .timeout(_timeout);
    } catch (_) {}
  }

  Future<List<KOTTicket>?> fetchKOTs() async {
    final base = _baseOrigin;
    if (base == null) return null;
    try {
      final res = await http
          .get(Uri.parse('$base/api/kots'))
          .timeout(_timeout);
      if (res.statusCode != 200) return null;
      final ctype = (res.headers['content-type'] ?? '').toLowerCase();
      if (!ctype.contains('application/json')) return null;
      final decoded = jsonDecode(res.body) as Map<String, dynamic>;
      final list = (decoded['kots'] as List<dynamic>? ?? [])
          .map((e) => KOTTicket.fromMap(Map<String, dynamic>.from(e as Map)))
          .toList();
      return list;
    } catch (_) {
      return null;
    }
  }

  Future<void> upsertKOT(KOTTicket kot) async {
    final base = _baseOrigin;
    if (base == null) return;
    try {
      await http
          .post(
            Uri.parse('$base/api/kots'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(kot.toMap()),
          )
          .timeout(_timeout);
    } catch (_) {}
  }

  Future<void> upsertKOTsBulk(List<KOTTicket> kots) async {
    final base = _baseOrigin;
    if (base == null || kots.isEmpty) return;
    try {
      await http
          .post(
            Uri.parse('$base/api/kots/bulk'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'kots': kots.map((k) => k.toMap()).toList()}),
          )
          .timeout(_timeout);
    } catch (_) {}
  }

  Future<void> deleteKOT(String kotId) async {
    final base = _baseOrigin;
    if (base == null) return;
    try {
      await http
          .delete(Uri.parse('$base/api/kots/${Uri.encodeComponent(kotId)}'))
          .timeout(_timeout);
    } catch (_) {}
  }
}
