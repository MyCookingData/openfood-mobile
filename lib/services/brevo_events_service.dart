import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

/// Relais mobile sécurisé vers l'API OVH Brevo (aucune clé API Brevo dans l'app).
class BrevoEventsService {
  static const String _endpoint = 'https://openfood.fr/api/brevo_client_events.php';
  static final String _sessionId = const Uuid().v4();

  static String _currentPlatform() {
    if (kIsWeb) return 'Web';
    if (defaultTargetPlatform == TargetPlatform.iOS) return 'iOS';
    if (defaultTargetPlatform == TargetPlatform.android) return 'Android';
    return 'Mobile';
  }

  /// Émet l'événement temps réel `app_opened` (best-effort, non bloquant).
  static Future<void> trackAppOpened() async {
    try {
      final token = await FirebaseAuth.instance.currentUser?.getIdToken();
      if (token == null || token.isEmpty) return;

      await http
          .post(
            Uri.parse(_endpoint),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
              'X-Firebase-Token': token,
            },
            body: jsonEncode({
              'action': 'app_opened',
              'platform': _currentPlatform(),
              'sessionId': _sessionId,
            }),
          )
          .timeout(const Duration(seconds: 8));
    } catch (_) {
      // Silencieux pour ne jamais bloquer le démarrage de l'application
    }
  }

  /// Soumet une note client (1-5 étoiles) sur une commande livrée et émet `review_submitted`.
  static Future<void> submitOrderReview({
    required String orderId,
    required int rating,
    int? driverRating,
    String? comment,
  }) async {
    final token = await FirebaseAuth.instance.currentUser?.getIdToken(true);
    if (token == null || token.isEmpty) {
      throw Exception('Veuillez vous reconnecter pour envoyer votre avis.');
    }

    final cleanComment = (comment ?? '').trim();
    final response = await http
        .post(
          Uri.parse(_endpoint),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
            'X-Firebase-Token': token,
          },
          body: jsonEncode({
            'action': 'submit_review',
            'orderId': orderId,
            'rating': rating,
            if (driverRating != null) 'driverRating': driverRating,
            if (cleanComment.isNotEmpty) 'comment': cleanComment,
          }),
        )
        .timeout(const Duration(seconds: 15));

    Map<String, dynamic> decoded = {};
    try {
      final raw = jsonDecode(response.body);
      if (raw is Map<String, dynamic>) {
        decoded = raw;
      }
    } catch (_) {
      throw Exception('Réponse serveur invalide (HTTP ${response.statusCode}).');
    }

    if (response.statusCode != 200 || decoded['success'] != true) {
      throw Exception(decoded['error']?.toString() ?? 'Impossible d\'enregistrer votre avis.');
    }
  }
}
