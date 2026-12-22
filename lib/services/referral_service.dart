import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:openfood_models/openfood_models.dart';

class ReferralUserSummary {
  final ReferralConfigModel config;
  final String referralCode;
  final ReferralRecordModel? myReferralAsReferee;
  final List<ReferralRecordModel> myReferralsAsReferrer;
  final List<ReferralVoucherItem> myVouchers;

  const ReferralUserSummary({
    required this.config,
    required this.referralCode,
    this.myReferralAsReferee,
    this.myReferralsAsReferrer = const [],
    this.myVouchers = const [],
  });

  int get pendingCount => myReferralsAsReferrer.where((r) => r.isPending).length;
  int get rewardedCount => myReferralsAsReferrer.where((r) => r.isRewarded).length;
  int get usableVoucherCount => myVouchers.where((v) => v.isUsable).length;
}

class ReferralService {
  static const String _endpoint = 'https://openfood.fr/api/referral_api.php';

  /// Écoute en temps réel la configuration du parrainage depuis Firestore.
  static Stream<ReferralConfigModel> watchConfig() {
    return FirebaseFirestore.instance
        .collection('settings')
        .doc(ReferralConfigModel.firestoreDocId)
        .snapshots()
        .map((snap) => ReferralConfigModel.fromJson(snap.data()));
  }

  static Future<Map<String, dynamic>> _postAuthenticated(
    Map<String, dynamic> body,
  ) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw Exception('Veuillez vous connecter pour accéder au parrainage.');
    }
    final idToken = await user.getIdToken();
    if (idToken == null || idToken.isEmpty) {
      throw Exception('Jeton de session indisponible.');
    }

    final response = await http
        .post(
          Uri.parse(_endpoint),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $idToken',
            'X-Firebase-Token': idToken,
          },
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 20));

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
      final err = decoded['error']?.toString() ??
          'Erreur parrainage (HTTP ${response.statusCode}).';
      throw Exception(err);
    }
    return decoded;
  }

  static Future<ReferralUserSummary> getMySummary() async {
    final data = await _postAuthenticated({'action': 'get_summary'});
    final config = ReferralConfigModel.fromJson(
      data['config'] is Map ? Map<String, dynamic>.from(data['config'] as Map) : null,
    );
    final referralCode = (data['referralCode'] ?? '').toString().trim();
    final asReferee = data['myReferralAsReferee'] is Map
        ? ReferralRecordModel.fromJson(
            Map<String, dynamic>.from(data['myReferralAsReferee'] as Map),
          )
        : null;
    final asReferrer = (data['myReferralsAsReferrer'] is List
            ? (data['myReferralsAsReferrer'] as List)
            : const [])
        .whereType<Map>()
        .map((e) => ReferralRecordModel.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final vouchers = (data['myVouchers'] is List
            ? (data['myVouchers'] as List)
            : const [])
        .whereType<Map>()
        .map((e) => ReferralVoucherItem.fromJson(Map<String, dynamic>.from(e)))
        .toList();

    return ReferralUserSummary(
      config: config,
      referralCode: referralCode,
      myReferralAsReferee: asReferee,
      myReferralsAsReferrer: asReferrer,
      myVouchers: vouchers,
    );
  }

  static Future<String> applyReferralCode(String rawCode) async {
    final code = ReferralConfigModel.normalizeReferralCode(rawCode);
    if (code.length < 4) {
      throw Exception('Veuillez saisir un code de parrainage valide.');
    }
    final data = await _postAuthenticated({
      'action': 'apply_code',
      'code': code,
    });
    return data['message']?.toString() ?? 'Code de parrainage enregistré !';
  }

  /// Déclenchement best-effort non bloquant lors de la validation d'une commande.
  static Future<void> evaluateOrder(String orderId) async {
    try {
      await _postAuthenticated({
        'action': 'evaluate_order',
        'orderId': orderId,
      });
    } catch (e) {
      debugPrint('Info évaluation parrainage ($orderId) : $e');
    }
  }
}
