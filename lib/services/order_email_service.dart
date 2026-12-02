import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class OrderEmailService {
  static const String _endpoint = 'https://openfood.fr/api/send_order_email.php';

  /// Envoie (ou renvoie) l'e-mail de confirmation (`order_created`) ou de facture (`order_delivered`).
  static Future<Map<String, dynamic>> sendOrderEmail({
    required String orderId,
    required String type,
    bool forceResend = false,
  }) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw Exception('Session utilisateur requise pour envoyer l\'e-mail.');
    }
    final idToken = await user.getIdToken();
    if (idToken == null || idToken.isEmpty) {
      throw Exception('Jeton Firebase indisponible.');
    }

    final response = await http
        .post(
          Uri.parse(_endpoint),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $idToken',
            'X-Firebase-Token': idToken,
          },
          body: jsonEncode({
            'orderId': orderId,
            'type': type,
            'forceResend': forceResend,
          }),
        )
        .timeout(const Duration(seconds: 15));

    dynamic decoded;
    try {
      decoded = jsonDecode(response.body);
    } catch (_) {
      throw Exception('Réponse serveur invalide (HTTP ${response.statusCode}).');
    }

    if (decoded is! Map<String, dynamic>) {
      throw Exception('Format de réponse inattendu (HTTP ${response.statusCode}).');
    }
    if (response.statusCode != 200 || decoded['success'] != true) {
      final err = decoded['error']?.toString() ?? 'Erreur e-mail commande (HTTP ${response.statusCode}).';
      throw Exception(err);
    }
    return decoded;
  }

  /// Best-effort non bloquant lors du passage de commande.
  static Future<void> notifyOrderCreated(String orderId) async {
    try {
      await sendOrderEmail(orderId: orderId, type: 'order_created');
    } catch (e) {
      debugPrint('Info e-mail confirmation commande ($orderId) : $e');
    }
  }

  /// Best-effort non bloquant lors de la livraison / réception de la commande.
  static Future<void> notifyOrderDelivered(String orderId) async {
    try {
      await sendOrderEmail(orderId: orderId, type: 'order_delivered');
    } catch (e) {
      debugPrint('Info e-mail facture commande ($orderId) : $e');
    }
  }
}
