import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class OrderTransferService {
  static const String _driverTransferEndpoint = 'https://openfood.fr/api/transfer_order_driver.php';

  /// Declenche le virement Stripe Connect vers le livreur des la livraison (status == 3).
  /// Non bloquant : ne bloque jamais la validation terrain si Stripe est temporairement indisponible.
  static Future<void> triggerDriverTransfer(String orderId) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;
      final idToken = await user.getIdToken();
      if (idToken == null || idToken.isEmpty) return;

      final response = await http
          .post(
            Uri.parse(_driverTransferEndpoint),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $idToken',
              'X-Firebase-Token': idToken,
            },
            body: jsonEncode({'orderId': orderId}),
          )
          .timeout(const Duration(seconds: 15));

      debugPrint('Stripe transfer livreur ($orderId) -> HTTP ${response.statusCode}: ${response.body}');
    } catch (e) {
      debugPrint('Info virement automatique livreur ($orderId) : $e');
    }
  }
}
