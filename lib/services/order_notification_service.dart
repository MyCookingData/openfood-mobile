import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Envoie les notifications Push FCM (via OVH PHP) aux clients, restaurateurs, admins et livreurs.
class OrderNotificationService {
  static const String endpoint = 'https://openfood.fr/api/send_order_notification.php';

  static Map<String, dynamic> buildNotificationPayload({
    required String orderId,
    required String event,
    int? status,
    int? prepTimeMinutes,
    String? driverName,
  }) {
    return <String, dynamic>{
      'orderId': orderId,
      'event': event,
      if (status != null) 'status': status,
      if (prepTimeMinutes != null && prepTimeMinutes > 0) 'prepTimeMinutes': prepTimeMinutes,
      if (driverName != null && driverName.trim().isNotEmpty) 'driverName': driverName.trim(),
    };
  }

  static Future<void> _send({
    required String orderId,
    required String event,
    int? status,
    int? prepTimeMinutes,
    String? driverName,
  }) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;
      final idToken = await user.getIdToken();
      if (idToken == null || idToken.isEmpty) return;

      final payload = buildNotificationPayload(
        orderId: orderId,
        event: event,
        status: status,
        prepTimeMinutes: prepTimeMinutes,
        driverName: driverName,
      );

      await http
          .post(
            Uri.parse(endpoint),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $idToken',
              'X-Firebase-Token': idToken,
            },
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 10));
    } catch (e) {
      debugPrint('OrderNotificationService warning ($orderId / $event): $e');
    }
  }

  static Future<void> notifyOrderCreated(String orderId) {
    return _send(orderId: orderId, event: 'order_created', status: 0);
  }

  static Future<void> notifyStatusChanged({
    required String orderId,
    required int status,
    int? prepTimeMinutes,
  }) {
    return _send(
      orderId: orderId,
      event: 'status_changed',
      status: status,
      prepTimeMinutes: prepTimeMinutes,
    );
  }

  static Future<void> notifyDriverAssigned({
    required String orderId,
    String? driverName,
  }) {
    return _send(
      orderId: orderId,
      event: 'driver_assigned',
      status: 2,
      driverName: driverName,
    );
  }

  static Future<void> notifyOrderPickedUp({
    required String orderId,
    String? driverName,
  }) {
    return _send(
      orderId: orderId,
      event: 'order_picked_up',
      status: 2,
      driverName: driverName,
    );
  }
}
