import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:latlong2/latlong.dart';
import 'package:openfood_models/openfood_models.dart';
import '../services/analytics_service.dart';
import '../utils/restaurant_helper.dart';

class CartProvider with ChangeNotifier {
  final bool Function()? _isUserAuthenticated;
  Map<String, CartItem> _items = {};
  PromoCodeModel? _activePromotion;

  bool get _hasAuthenticatedUser =>
      _isUserAuthenticated != null ? _isUserAuthenticated!() : FirebaseAuth.instance.currentUser != null;

  double _distanceKm = 4.5; // Simulate distance
  bool _isClickAndCollect = true; // Par défaut à emporter
  double? _freeDeliveryThreshold;
  String? _restaurantName;
  
  double get distanceKm => _distanceKm;

  String get restaurantName {
    if (_restaurantName != null && _restaurantName!.trim().isNotEmpty && !RestaurantHelper.isRawId(_restaurantName!)) {
      return RestaurantHelper.cleanRestaurantName(_restaurantName!);
    }
    if (_items.isEmpty) return '';
    final first = _items.values.first;
    if (first.restaurantName != null && first.restaurantName!.trim().isNotEmpty && !RestaurantHelper.isRawId(first.restaurantName!)) {
      return RestaurantHelper.cleanRestaurantName(first.restaurantName!);
    }
    return RestaurantHelper.cleanRestaurantName(first.restaurantId);
  }

  void updateLocation(AddressModel? address) {
    if (address != null) {
      updateRealDistance(address.latitude, address.longitude);
    }
  }

  bool get isClickAndCollect {
    // Si aucun utilisateur n'est connecté, SEULE l'option À emporter est active
    if (!_hasAuthenticatedUser) {
      return true;
    }
    return _isClickAndCollect;
  }

  double? get freeDeliveryThreshold => _freeDeliveryThreshold;

  void setDistanceKm(double val) {
    _distanceKm = val;
    notifyListeners();
  }

  void setClickAndCollect(bool val) {
    // Si l'utilisateur n'est pas connecté, forcer obligatoirement à true
    if (!_hasAuthenticatedUser) {
      _isClickAndCollect = true;
    } else {
      _isClickAndCollect = val;
    }
    notifyListeners();
  }

  /// Recalcule la distance réelle entre le client et le restaurant actuel du panier
  Future<void> updateRealDistance(double userLat, double userLng) async {
    if (_items.isEmpty) return;
    
    try {
      // Dans notre MVP, l'ID du restaurant est souvent son nom ou présent dans l'objet
      String restoId = _items.values.first.restaurantId;
      
      // On cherche d'abord par ID (le plus fiable)
      var doc = await FirebaseFirestore.instance.collection('restaurants').doc(restoId).get();
      Map<String, dynamic>? data;

      if (doc.exists) {
        data = doc.data();
      } else {
        // Sinon on cherche par nom
        final snapshot = await FirebaseFirestore.instance
            .collection('restaurants')
            .where('name', isEqualTo: restoId)
            .limit(1)
            .get();
        if (snapshot.docs.isNotEmpty) {
          data = snapshot.docs.first.data();
        }
      }

      if (data != null) {
        if (data.containsKey('name') && data['name'] != null && data['name'].toString().isNotEmpty) {
          final resolvedName = data['name'].toString().trim();
          _restaurantName = resolvedName;
          RestaurantHelper.registerRestaurant(restoId, resolvedName);
        }
        if (data.containsKey('lat') && data.containsKey('lng')) {
          double restoLat = (data['lat'] as num).toDouble();
          double restoLng = (data['lng'] as num).toDouble();
          
          const distance = Distance();
          final double km = distance.as(
            LengthUnit.Kilometer,
            LatLng(userLat, userLng),
            LatLng(restoLat, restoLng)
          );
          
          if (data.containsKey('freeDeliveryThreshold') && data['freeDeliveryThreshold'] != null) {
            _freeDeliveryThreshold = (data['freeDeliveryThreshold'] as num).toDouble();
          } else {
            _freeDeliveryThreshold = null;
          }
          
          setDistanceKm(km);
        }
      }
    } catch (e) {
      debugPrint("Erreur lors du calcul GPS Restaurant: $e");
    }
  }

  double get deliveryFee {
    if (isClickAndCollect) return 0.0;
    if (_freeDeliveryThreshold != null && subtotalAmount >= _freeDeliveryThreshold!) return 0.0;
    if (_distanceKm > 14.0) return -1.0; // Indique UI error
    
    if (_distanceKm <= 2.0) return 2.50;
    
    double fee = 2.50;
    double remaining = _distanceKm - 2.0;

    // 2km à 5km (+0.80€/km)
    if (remaining > 0) {
      double tier = remaining > 3.0 ? 3.0 : remaining;
      fee += tier * 0.80;
      remaining -= tier;
    }

    // 5km à 10km (+0.70€/km)
    if (remaining > 0) {
      double tier = remaining > 5.0 ? 5.0 : remaining;
      fee += tier * 0.70;
      remaining -= tier;
    }

    // 10km à 14km (+0.60€/km)
    if (remaining > 0) {
      fee += remaining * 0.60;
    }

    return double.parse(fee.toStringAsFixed(2));
  }

  bool get isDeliveryDiscount => _activePromotion?.discountTarget == PromoTarget.delivery_fee;

  /// Frais de livraison effectivement facturés au client (après éventuelle remise livraison)
  double get effectiveDeliveryFee {
    final double rawDelivery = deliveryFee > 0 ? deliveryFee : 0.0;
    if (!isDeliveryDiscount) return rawDelivery;
    return (rawDelivery - calculateDiscount()).clamp(0.0, rawDelivery).toDouble();
  }

  /// Frais de gestion/service : 5% du total du panier (produits après remise + livraison nette + petite commande)
  double get managementFee {
    if (_items.isEmpty) return 0.0;
    final double foodDiscount = isDeliveryDiscount ? 0.0 : calculateDiscount();
    final double discountedSubtotal = (subtotalAmount - foodDiscount).clamp(0.0, double.infinity);
    final double base = discountedSubtotal + effectiveDeliveryFee + smallOrderFee;
    return double.parse((base * 0.05).toStringAsFixed(2));
  }

  /// Seuil de commande minimum en livraison pour exemption des frais de petite commande
  static const double smallOrderThreshold = 15.0;

  /// Montant de la taxe / supplément "Petite commande"
  static const double smallOrderFeeAmount = 2.0;

  /// Indique si la commande est soumise aux frais de petite commande (< 15€ et uniquement en livraison)
  bool get isSmallOrder => !isClickAndCollect && _items.isNotEmpty && subtotalAmount < smallOrderThreshold;

  /// Montant effectif des frais de petite commande (2.00 € si sous-total < 15 € en livraison, 0 € sinon)
  double get smallOrderFee => isSmallOrder ? smallOrderFeeAmount : 0.0;

  /// Montant restant à ajouter au panier pour annuler les frais petite commande (Reverse promo)
  double get remainingForFreeSmallOrder {
    if (!isSmallOrder) return 0.0;
    final diff = smallOrderThreshold - subtotalAmount;
    return diff > 0 ? double.parse(diff.toStringAsFixed(2)) : 0.0;
  }

  /// Progression vers l'exemption des frais petite commande (0.0 -> 1.0)
  double get smallOrderProgress {
    if (_items.isEmpty) return 0.0;
    if (subtotalAmount >= smallOrderThreshold) return 1.0;
    return (subtotalAmount / smallOrderThreshold).clamp(0.0, 1.0);
  }

  CartProvider({bool Function()? isUserAuthenticated}) : _isUserAuthenticated = isUserAuthenticated {
    _loadCartFromPrefs();
  }

  Map<String, CartItem> get items => {..._items};

  int get itemCount => _items.length;

  int get totalQuantity {
    var total = 0;
    _items.forEach((key, item) {
      total += item.quantity;
    });
    return total;
  }

  /// Somme brute des articles TTC
  double get subtotalAmount {
    var total = 0.0;
    _items.forEach((key, item) {
      total += item.subtotal;
    });
    return double.parse(total.toStringAsFixed(2));
  }

  /// Somme brute des articles HT
  double get subtotalHT {
    var total = 0.0;
    _items.forEach((key, item) {
      total += item.subtotalHT;
    });
    return double.parse(total.toStringAsFixed(2));
  }

  /// Montant total de la TVA de tous les articles
  double get totalVat {
    var total = 0.0;
    _items.forEach((key, item) {
      total += item.totalVatAmount;
    });
    return double.parse(total.toStringAsFixed(2));
  }

  /// Total après remise, livraison, gestion et supplément petite commande
  double get totalFinal {
    if (_items.isEmpty) return 0.0;
    
    final double foodDiscount = isDeliveryDiscount ? 0.0 : calculateDiscount();
    double discountedSubtotal = subtotalAmount - foodDiscount;
    if (discountedSubtotal < 0) discountedSubtotal = 0; // Sécurité

    double finalAmt = discountedSubtotal + effectiveDeliveryFee + managementFee + smallOrderFee;
    return double.parse(finalAmt.toStringAsFixed(2));
  }

  /// Applique explicitement un code promo
  void applyPromotion(PromoCodeModel? promo) {
    _activePromotion = promo;
    _savePromoToPrefs();
    notifyListeners();
  }

  PromoCodeModel? get activePromotion => _activePromotion;

  /// Calcule le montant total de la remise en fonction des règles
  double calculateDiscount() {
    if (_activePromotion == null) return 0.0;

    double discount = 0.0;

    // Vérification du seuil en euros (sous-total des produits)
    if (_activePromotion!.minAmount != null && subtotalAmount < _activePromotion!.minAmount!) {
      return 0.0; // Seuil non atteint
    }

    // Vérification de la quantité d'articles minimum
    if (_activePromotion!.minQuantity != null && totalQuantity < _activePromotion!.minQuantity!) {
      return 0.0; // Volume non atteint
    }

    // Calcul de la base sur laquelle s'applique la réduction
    double discountBase = 0.0;

    List<CartItem> applicableItems = _items.values.toList();
    // Vérification du restaurant requis (utile si le code a été appliqué depuis une bannière avant ajout d'articles)
    final reqResto = _activePromotion!.requiredRestaurantId?.trim();
    if (reqResto != null && reqResto.isNotEmpty && _items.isNotEmpty) {
      final firstItem = _items.values.first;
      final itemRestoId = firstItem.restaurantId.trim();
      final itemRestoName = (firstItem.restaurantName ?? '').trim();
      if (itemRestoId != reqResto && itemRestoName != reqResto) {
        return 0.0;
      }
    }

    // Filtre par produits applicables
    if (_activePromotion!.applicableProductIds != null && _activePromotion!.applicableProductIds!.isNotEmpty) {
      applicableItems = applicableItems.where((item) => 
        _activePromotion!.applicableProductIds!.contains(item.id.split('_').first) // item.id may have option signatures
      ).toList();

      if (applicableItems.isEmpty) return 0.0; // Aucun produit applicable dans le panier
    }

    switch (_activePromotion!.discountTarget) {
      case PromoTarget.cart_subtotal:
        discountBase = subtotalAmount;
        break;
      case PromoTarget.selected_products:
        discountBase = applicableItems.fold(0.0, (acc, item) => acc + (item.priceHT * (1 + item.vatRate / 100)) * item.quantity);
        break;
      case PromoTarget.most_expensive:
        if (applicableItems.isNotEmpty) {
          applicableItems.sort((a, b) => (b.priceHT * (1 + b.vatRate / 100)).compareTo((a.priceHT * (1 + a.vatRate / 100))));
          discountBase = applicableItems.first.priceHT * (1 + applicableItems.first.vatRate / 100);
        }
        break;
      case PromoTarget.least_expensive:
        if (applicableItems.isNotEmpty) {
          applicableItems.sort((a, b) => (a.priceHT * (1 + a.vatRate / 100)).compareTo((b.priceHT * (1 + b.vatRate / 100))));
          discountBase = applicableItems.first.priceHT * (1 + applicableItems.first.vatRate / 100);
        }
        break;
      case PromoTarget.delivery_fee:
        discountBase = deliveryFee > 0 ? deliveryFee : 0.0;
        break;
    }

    // Calcul de la réduction finale
    if (_activePromotion!.type == PromotionType.fixed) {
      discount = _activePromotion!.value;
      if (discount > discountBase) discount = discountBase; // Ne peut pas dépasser la base de réduction
    } else if (_activePromotion!.type == PromotionType.percentage) {
      discount = discountBase * (_activePromotion!.value / 100);
    }

    return double.parse(discount.toStringAsFixed(2));
  }

  /// Ajout d'un produit (bloque si restaurantId diffère)
  void addItem(CartItem newItem) {
    if (_items.isNotEmpty) {
      final currentRestoId = _items.values.first.restaurantId.split(' · ').first.trim();
      final newRestoId = newItem.restaurantId.split(' · ').first.trim();
      if (currentRestoId.isNotEmpty && newRestoId.isNotEmpty && currentRestoId != newRestoId) {
        throw Exception("DIFF_RESTAURANT"); // Rattrapé par l'UI pour proposer de vider
      }
    }

    if (newItem.restaurantName != null && newItem.restaurantName!.trim().isNotEmpty && !RestaurantHelper.isRawId(newItem.restaurantName!)) {
      _restaurantName = RestaurantHelper.cleanRestaurantName(newItem.restaurantName!);
      RestaurantHelper.registerRestaurant(newItem.restaurantId, _restaurantName);
    }

    if (_items.containsKey(newItem.id)) {
      _items.update(
        newItem.id,
        (existingItem) {
          existingItem.quantity += newItem.quantity;
          return existingItem;
        },
      );
    } else {
      _items.putIfAbsent(newItem.id, () => newItem);
    }
    
    AnalyticsService.logCartAction("added", newItem.name, newItem.priceHT);

    _saveCartToPrefs();
    notifyListeners();
  }

  /// Incrémenter manuellement
  void incrementQuantity(String productId) {
    if (_items.containsKey(productId)) {
      _items.update(
        productId,
        (existingItem) {
          existingItem.quantity += 1;
          return existingItem;
        },
      );
      _saveCartToPrefs();
      notifyListeners();
    }
  }

  /// Décrémenter manuellement
  void decrementQuantity(String productId) {
    if (!_items.containsKey(productId)) return;

    if (!_items.containsKey(productId)) return; // Safety logic
    
    final itemName = _items[productId]!.name;
    final itemPrice = _items[productId]!.priceHT;
    
    if (_items[productId]!.quantity > 1) {
      _items.update(
        productId,
        (existingItem) {
          existingItem.quantity -= 1;
          return existingItem;
        },
      );
      AnalyticsService.logCartAction("decreased", itemName, itemPrice);
    } else {
      _items.remove(productId);
      AnalyticsService.logCartAction("removed", itemName, itemPrice);
    }
    
    // Si on vide le panier, on enlève aussi la promo active
    if (_items.isEmpty) {
      _activePromotion = null;
      _savePromoToPrefs();
    }

    _saveCartToPrefs();
    notifyListeners();
  }

  /// Vider le panier
  void clearCart() {
    _items.clear();
    _activePromotion = null;
    _saveCartToPrefs();
    _savePromoToPrefs();
    notifyListeners();
  }

  /// Persistance: Chargement
  Future<void> _loadCartFromPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    bool changed = false;
    final cartDataStr = prefs.getString('cart_data');
    if (cartDataStr != null) {
      try {
        final decodedData = json.decode(cartDataStr) as Map<String, dynamic>;
        _items = decodedData.map((key, value) => MapEntry(key, CartItem.fromJson(value)));
        changed = true;
      } catch (e) {
        // Fallback en cas de changement de structure
        _items = {};
      }
    }
    final promoStr = prefs.getString('cart_active_promo');
    if (promoStr != null && promoStr.isNotEmpty) {
      try {
        final promo = PromoCodeModel.fromJson(
          Map<String, dynamic>.from(json.decode(promoStr) as Map),
        );
        if (promo.isValid()) {
          _activePromotion = promo;
          changed = true;
        } else {
          await prefs.remove('cart_active_promo');
        }
      } catch (_) {
        await prefs.remove('cart_active_promo');
      }
    }
    if (changed) {
      notifyListeners();
    }
  }

  /// Persistance: Sauvegarde promo active
  Future<void> _savePromoToPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    if (_activePromotion == null) {
      await prefs.remove('cart_active_promo');
    } else {
      await prefs.setString('cart_active_promo', json.encode(_activePromotion!.toJson()));
    }
  }

  /// Persistance: Sauvegarde
  Future<void> _saveCartToPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    final encodedData = json.encode(
      _items.map((key, value) => MapEntry(key, value.toJson())),
    );
    await prefs.setString('cart_data', encodedData);
  }
}
