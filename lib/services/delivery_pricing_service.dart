import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:openfood_models/openfood_models.dart';
import 'package:shared_preferences/shared_preferences.dart';

class DeliveryPricingService extends ChangeNotifier {
  static const String _cacheKey = 'delivery_pricing_cache_v1';

  DeliveryPricingModel _current = DeliveryPricingModel.defaultConfig;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _subscription;

  DeliveryPricingModel get current => _current;

  DeliveryPricingService({bool autoInit = true}) {
    if (autoInit) {
      _init();
    }
  }

  Future<void> _init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final cachedStr = prefs.getString(_cacheKey);
      if (cachedStr != null && cachedStr.isNotEmpty) {
        final decoded = json.decode(cachedStr);
        if (decoded is Map) {
          _current = DeliveryPricingModel.fromJson(Map<String, dynamic>.from(decoded));
          notifyListeners();
        }
      }
    } catch (_) {}

    if (Firebase.apps.isEmpty) return;

    _subscription = FirebaseFirestore.instance
        .collection(DeliveryPricingModel.collectionName)
        .doc(DeliveryPricingModel.documentId)
        .snapshots()
        .listen(
      (snap) async {
        if (!snap.exists || snap.data() == null) return;
        final next = DeliveryPricingModel.fromJson(snap.data()!);
        _current = next;
        notifyListeners();
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(_cacheKey, json.encode(next.toJson()));
        } catch (_) {}
      },
      onError: (e) {
        debugPrint('DeliveryPricingService listener error: $e');
      },
    );
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }
}
