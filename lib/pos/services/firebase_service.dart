import 'dart:async';
import '../models/models.dart';

/// Lightweight POS cloud sync stub (Firestore optional; hotel RTDB sync handled by ApiService).
class FirebaseService {
  bool get isConnected => false;

  String? fcmToken;
  String statusMessage = 'Integrated Local + RTDB Sandbox Active';

  Future<void> init({
    void Function(String title, String body)? onForegroundMessage,
  }) async {
    statusMessage = 'Integrated POS + Hotel PMS Sync Active';
  }

  Stream<List<Product>>? productsStream() => null;

  Stream<List<KOTTicket>>? kotsStream() => null;

  Stream<List<BillOrder>>? ordersStream() => null;

  Future<void> deleteOrder(String orderId) async {}

  Future<void> seedProductsIfEmpty(List<Product> defaults) async {}

  Future<void> syncCheckout({
    required BillOrder order,
    required List<KOTTicket> kots,
    required List<Product> updatedProducts,
  }) async {}

  Future<void> syncRestock(Product product) async {}

  Future<void> syncKOTStatus(String kotId, KOTStatus status) async {}

  Future<dynamic> signInWithEmail(String email, String password) async => null;

  Future<void> signOut() async {}
}
