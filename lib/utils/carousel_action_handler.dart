import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:openfood_models/openfood_models.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../providers/cart_provider.dart';
import '../screens/explorer_screen.dart';
import '../screens/resto/resto_screen.dart';
import '../services/promo_service.dart';
import '../widgets/perso_modal.dart';
import 'restaurant_helper.dart';
import 'ui_feedback.dart';

class CarouselActionHandler {
  static bool _isHandling = false;

  static List<Color> parseGradientColors(List<String> hexList) {
    const fallback = [Color(0xFF061209), Color(0xFF1B6035)];
    if (hexList.isEmpty) return fallback;
    final parsed = <Color>[];
    for (final raw in hexList) {
      var clean = raw.trim().replaceAll('#', '');
      if (clean.length == 6) {
        clean = 'FF$clean';
      }
      final value = clean.length == 8 ? int.tryParse(clean, radix: 16) : null;
      if (value != null) {
        parsed.add(Color(value));
      }
    }
    if (parsed.isEmpty) return fallback;
    if (parsed.length == 1) return [parsed.first, parsed.first];
    return parsed;
  }

  static Future<Map<String, dynamic>> _resolveRestaurantInfo(String rawIdentifier) async {
    final clean = rawIdentifier.trim();
    if (clean.isEmpty) return {'id': '', 'name': 'Restaurant', 'visible': false};
    final firestore = FirebaseFirestore.instance;

    try {
      final byId = await firestore.collection('restaurants').doc(clean).get();
      if (byId.exists) {
        final data = byId.data();
        final name = (data?['name'] as String?)?.trim();
        return {
          'id': byId.id,
          'name': (name != null && name.isNotEmpty) ? name : clean,
          'visible': !RestaurantModel.isHiddenMap(data),
        };
      }
      final byName = await firestore
          .collection('restaurants')
          .where('name', isEqualTo: clean)
          .limit(1)
          .get();
      if (byName.docs.isNotEmpty) {
        final doc = byName.docs.first;
        final data = doc.data();
        final name = (data['name'] as String?)?.trim();
        return {
          'id': doc.id,
          'name': (name != null && name.isNotEmpty) ? name : clean,
          'visible': !RestaurantModel.isHiddenMap(data),
        };
      }
    } catch (_) {}

    return {'id': clean, 'name': clean, 'visible': false};
  }

  static Future<void> handleTap(
    BuildContext context,
    CarouselModel carousel, {
    String? currentRestaurantId,
    String? currentRestaurantName,
    bool? currentRestaurantIsOpen,
    String? currentRestaurantClosedMessage,
  }) async {
    if (_isHandling) return;
    _isHandling = true;
    HapticFeedback.lightImpact();

    try {
      switch (carousel.actionType) {
        case CarouselActionType.none:
          return;
        case CarouselActionType.open_restaurant:
          await _handleOpenRestaurant(
            context,
            carousel,
            currentRestaurantId: currentRestaurantId,
          );
          break;
        case CarouselActionType.open_product:
          await _handleOpenProduct(
            context,
            carousel,
            currentRestaurantId: currentRestaurantId,
            currentRestaurantName: currentRestaurantName,
            currentRestaurantIsOpen: currentRestaurantIsOpen,
            currentRestaurantClosedMessage: currentRestaurantClosedMessage,
          );
          break;
        case CarouselActionType.open_promo_code:
          await _handleOpenPromoCode(
            context,
            carousel,
            currentRestaurantId: currentRestaurantId,
          );
          break;
        case CarouselActionType.open_url:
          await _handleOpenUrl(carousel);
          break;
      }
    } finally {
      _isHandling = false;
    }
  }

  static Future<void> _handleOpenRestaurant(
    BuildContext context,
    CarouselModel carousel, {
    String? currentRestaurantId,
  }) async {
    final payload = (carousel.actionPayload ?? carousel.targetRestaurantId ?? '').trim();
    if (payload.isEmpty) return;

    final resolved = await _resolveRestaurantInfo(payload);
    if (resolved['visible'] != true) {
      if (context.mounted) {
        UiFeedback.showWarning(context, 'Ce restaurant n\'est actuellement plus disponible.');
      }
      return;
    }
    final restoId = (resolved['id'] ?? payload).toString();
    final restoName = (resolved['name'] ?? payload).toString();

    if (currentRestaurantId != null &&
        currentRestaurantId.trim().isNotEmpty &&
        currentRestaurantId.trim() == restoId) {
      return;
    }
    if (!context.mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RestoScreen(
          restaurantName: restoName,
          restaurantId: restoId.isNotEmpty ? restoId : null,
        ),
      ),
    );
  }

  static Future<void> _handleOpenProduct(
    BuildContext context,
    CarouselModel carousel, {
    String? currentRestaurantId,
    String? currentRestaurantName,
    bool? currentRestaurantIsOpen,
    String? currentRestaurantClosedMessage,
  }) async {
    final payload = (carousel.actionPayload ?? '').trim();
    if (payload.isEmpty) {
      if ((carousel.targetRestaurantId ?? '').trim().isNotEmpty) {
        await _handleOpenRestaurant(
          context,
          carousel,
          currentRestaurantId: currentRestaurantId,
        );
      }
      return;
    }

    try {
      final prodDoc = await FirebaseFirestore.instance.collection('products').doc(payload).get();
      if (prodDoc.exists && prodDoc.data() != null) {
        final prodData = Map<String, dynamic>.from(prodDoc.data()!);
        prodData['id'] = prodDoc.id;

        final rawRestoId = (prodData['restaurantId']?.toString().trim().isNotEmpty == true)
            ? prodData['restaurantId'].toString().trim()
            : (carousel.targetRestaurantId?.trim() ?? '');

        String resolvedRestoId = rawRestoId;
        String resolvedRestoName = (prodData['restaurantName']?.toString().trim() ?? '');
        if (rawRestoId.isNotEmpty) {
          final resolved = await _resolveRestaurantInfo(rawRestoId);
          if (resolved['visible'] != true) {
            if (context.mounted) {
              UiFeedback.showWarning(context, 'Ce restaurant n\'est actuellement plus disponible.');
            }
            return;
          }
          resolvedRestoId = (resolved['id'] ?? rawRestoId).toString();
          if (resolvedRestoName.isEmpty || RestaurantHelper.isRawId(resolvedRestoName)) {
            resolvedRestoName = (resolved['name'] ?? rawRestoId).toString();
          }
        } else if (resolvedRestoName.isEmpty) {
          resolvedRestoName = currentRestaurantName ?? 'Restaurant';
        }

        prodData['restaurantId'] = resolvedRestoId;
        prodData['restaurantName'] = resolvedRestoName;
        final product = ProductModel.fromJson(prodData);

        if (!context.mounted) return;
        if (currentRestaurantId != null &&
            currentRestaurantId.trim().isNotEmpty &&
            resolvedRestoId == currentRestaurantId.trim()) {
          PersoModal.show(
            context,
            product: product,
            emoji: '',
            isRestaurantOpen: currentRestaurantIsOpen,
            closedStatusMessage: currentRestaurantClosedMessage,
          );
          return;
        }

        if (resolvedRestoId.isNotEmpty) {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => RestoScreen(
                restaurantName: resolvedRestoName,
                restaurantId: resolvedRestoId,
                initialProductId: prodDoc.id,
                initialProduct: product,
              ),
            ),
          );
          return;
        }

        PersoModal.show(context, product: product, emoji: '');
        return;
      }
    } catch (_) {}

    final targetResto = (carousel.targetRestaurantId ?? '').trim();
    if (targetResto.isNotEmpty) {
      final resolved = await _resolveRestaurantInfo(targetResto);
      if (!context.mounted) return;
      if (resolved['visible'] != true) {
        UiFeedback.showWarning(context, 'Ce restaurant n\'est actuellement plus disponible.');
        return;
      }
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => RestoScreen(
            restaurantName: (resolved['name'] ?? targetResto).toString(),
            restaurantId: (resolved['id'] ?? targetResto).toString(),
          ),
        ),
      );
      return;
    }

    if (!context.mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const ExplorerScreen(category: 'Tout')),
    );
  }

  static Future<void> _handleOpenPromoCode(
    BuildContext context,
    CarouselModel carousel, {
    String? currentRestaurantId,
  }) async {
    final payload = (carousel.actionPayload ?? '').trim();
    if (payload.isEmpty) {
      UiFeedback.showWarning(context, 'Aucun code promo configuré sur cette bannière.');
      return;
    }

    final cart = Provider.of<CartProvider>(context, listen: false);
    final String? cartRestoId =
        cart.items.isNotEmpty ? cart.items.values.first.restaurantId : null;

    try {
      final promo = await PromoService().validateAndGetPromo(
        payload,
        cartRestaurantId: cartRestoId,
      );
      if (promo == null) {
        if (!context.mounted) return;
        UiFeedback.showError(context, 'Code promo introuvable ou inactif.');
        return;
      }

      cart.applyPromotion(promo);
      try {
        await Clipboard.setData(ClipboardData(text: promo.code));
      } catch (_) {}

      final baseMessage = (promo.successMessage != null && promo.successMessage!.trim().isNotEmpty)
          ? promo.successMessage!.trim()
          : 'Code promo "${promo.code}" ajouté à votre panier !';
      final suffix = (promo.minAmount != null && cart.subtotalAmount < promo.minAmount!)
          ? ' (valable dès ${promo.minAmount!.toStringAsFixed(0)} €)'
          : '';

      if (!context.mounted) return;
      UiFeedback.showSuccess(context, '$baseMessage$suffix');

      if (cart.items.isEmpty) {
        final targetResto = (promo.requiredRestaurantId ?? carousel.targetRestaurantId ?? '').trim();
        if (targetResto.isNotEmpty && targetResto != currentRestaurantId?.trim()) {
          final resolved = await _resolveRestaurantInfo(targetResto);
          if (!context.mounted) return;
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => RestoScreen(
                restaurantName: resolved['name'] ?? targetResto,
                restaurantId: resolved['id'] ?? targetResto,
              ),
            ),
          );
        }
      }
    } catch (e) {
      if (!context.mounted) return;
      UiFeedback.showError(context, e.toString());
    }
  }

  static Future<void> _handleOpenUrl(CarouselModel carousel) async {
    final rawUrl = (carousel.actionPayload ?? '').trim();
    if (rawUrl.isEmpty) return;
    final url = Uri.tryParse(rawUrl);
    if (url != null && await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    }
  }
}
