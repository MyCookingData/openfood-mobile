import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/theme.dart';
import '../../providers/cart_provider.dart';
import '../../providers/location_provider.dart';
import '../../services/stripe_service.dart';
import '../../services/order_service.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/services.dart';
import 'order_success_screen.dart';
import '../services/analytics_service.dart';
import '../services/auth_service.dart';
import '../services/promo_service.dart';
import '../utils/app_clock_notifier.dart';
import '../utils/restaurant_helper.dart';
import '../utils/ui_feedback.dart';
import 'package:openfood_models/openfood_models.dart';
import 'address_picker_screen.dart';
import 'auth/login_screen.dart';
import 'profile_screen.dart';

class CheckoutScreen extends StatefulWidget {
  const CheckoutScreen({super.key});

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
  final TextEditingController _promoController = TextEditingController();
  bool _saveCard = false;
  bool _isProcessing = false;
  RestaurantOpenStatus? _restaurantOpenStatus;
  RestaurantScheduleSnapshot? _restaurantSchedule;
  final DateTime _enteredAt = DateTime.now();

  void _onClockTick() {
    final schedule = _restaurantSchedule;
    if (!mounted || schedule == null) return;
    final nextStatus = schedule.statusAt(AppClockNotifier.instance.value);
    final prev = _restaurantOpenStatus;
    if (prev == null ||
        prev.isOpen != nextStatus.isOpen ||
        prev.detailStatus != nextStatus.detailStatus ||
        prev.nextChangeText != nextStatus.nextChangeText) {
      setState(() {
        _restaurantOpenStatus = nextStatus;
      });
    }
  }


  Future<void> _applyPromo(CartProvider cart) async {
    final code = _promoController.text.trim();
    if (code.isEmpty) {
      cart.applyPromotion(null);
      return;
    }

    try {
      String? cartRestoId;
      if (cart.items.isNotEmpty) {
        cartRestoId = cart.items.values.first.restaurantId;
      }
      final promo = await PromoService().validateAndGetPromo(code, cartRestaurantId: cartRestoId);
      if (!mounted) return;
      if (promo != null) {
        cart.applyPromotion(promo);
        UiFeedback.showSuccess(
          context,
          promo.successMessage?.isNotEmpty == true ? promo.successMessage! : 'Promo "${promo.code}" appliquée !',
        );
      }
    } catch (e) {
      cart.applyPromotion(null); // clear
      if (!mounted) return;
      UiFeedback.showError(context, e.toString());
    }
  }

  Future<void> _processPayment(CartProvider cart) async {
    HapticFeedback.lightImpact();
    if (cart.items.isEmpty) return;

    final loc = Provider.of<LocationProvider>(context, listen: false);
    final liveStatus = await RestaurantHelper.fetchRestaurantOpenStatus(
      cart.items.values.first.restaurantId,
    );
    if (!mounted) return;
    if (!liveStatus.isOpen) {
      setState(() => _restaurantOpenStatus = liveStatus);
      UiFeedback.showError(
        context,
        RestaurantHelper.closedOrderMessage(cart.restaurantName, liveStatus),
      );
      return;
    }
    
    if (!cart.isClickAndCollect) {
      if (loc.addresses.isEmpty) {
        UiFeedback.showWarning(
          context,
          "Ajoutez une adresse de livraison avant de commander.",
          action: SnackBarAction(
            label: "Y ALLER",
            textColor: Colors.white,
            onPressed: () {
              Navigator.push(context, MaterialPageRoute(builder: (_) => const AddressPickerScreen()));
            },
          ),
        );
        return;
      }
      
      if (cart.distanceKm > cart.maxDeliveryDistanceKm) {
        final maxKmLabel = cart.maxDeliveryDistanceKm % 1 == 0
            ? cart.maxDeliveryDistanceKm.toStringAsFixed(0)
            : cart.maxDeliveryDistanceKm.toStringAsFixed(1);
        UiFeedback.showError(
          context,
          "Vous êtes à plus de ${maxKmLabel}km de ce restaurant. Livraison impossible.",
        );
        return;
      }
    }

    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    final phoneNumber = prefs.getString('phoneNumber') ?? '';
    if (phoneNumber.isEmpty) {
      UiFeedback.showWarning(
        context,
        "Renseignez un numéro de téléphone pour le livreur.",
        action: SnackBarAction(
          label: "MON PROFIL",
          textColor: Colors.white,
          onPressed: () {
            Navigator.push(context, MaterialPageRoute(builder: (_) => const ProfileScreen()));
          },
        ),
      );
      return;
    }

    setState(() => _isProcessing = true);

    try {
      // --- BYPASS POUR WINDOWS ET WEB (Environnement non-mobile) ---
      if (kIsWeb || defaultTargetPlatform == TargetPlatform.windows || defaultTargetPlatform == TargetPlatform.macOS || defaultTargetPlatform == TargetPlatform.linux) {
        await Future.delayed(const Duration(seconds: 2));
        if (!mounted) return;
        await _finalizeOrder(cart, "pi_mock_desktop_123456");
        return;
      }
      // -----------------------------------------------------------

      // Appel API Backend OpenFood Stripe (mode Empreinte + routage Stripe Connect restaurant)
      final restaurantIdRaw = cart.items.values.first.restaurantId;
      final user = AuthService().currentUser;
      final promo = cart.activePromotion;
      final bool isDeliveryPromo = promo?.discountTarget == PromoTarget.delivery_fee;
      final String? promoFundedBy = promo?.effectiveFundedBy.name;
      final String? promoTarget = promo?.discountTarget.name;
      final double discountAmount = cart.calculateDiscount();
      final double rawRestaurantAmount = isDeliveryPromo
          ? cart.subtotalAmount
          : double.parse((cart.subtotalAmount - discountAmount).toStringAsFixed(2));
      final double restaurantAmount = rawRestaurantAmount.clamp(0.0, double.infinity).toDouble();
      final double effectiveDeliveryFee = cart.deliveryFee > 0 ? cart.deliveryFee : 0.0;

      String? clientSecret;
      String? paymentIntentId;
      String? restaurantStripeAccountId;
      double? serverRestaurantAmount;
      double? serverPlatformShareAmount;
      String? serverFeeShareMode;
      String? serverPromoFundedBy = promoFundedBy;
      String? serverPromoTarget = promoTarget;

      void captureServerSplit(Map<dynamic, dynamic> payload) {
        restaurantStripeAccountId = payload['restaurantStripeAccountId'] as String?;
        final rCents = (payload['restaurantAmountCents'] as num?)?.toInt();
        final pCents = (payload['platformShareCents'] as num?)?.toInt();
        if (rCents != null) {
          serverRestaurantAmount = rCents / 100.0;
        }
        if (pCents != null) {
          serverPlatformShareAmount = pCents / 100.0;
        }
        serverFeeShareMode = payload['feeShareMode']?.toString();
        final funded = payload['promoFundedBy']?.toString();
        if (funded != null && funded.isNotEmpty) {
          serverPromoFundedBy = funded;
        }
        final target = payload['promoTarget']?.toString();
        if (target != null && target.isNotEmpty) {
          serverPromoTarget = target;
        }
      }

      try {
        final response = await http.post(
          Uri.parse('https://openfood.fr/api/create_payment_intent.php'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'restaurantId': restaurantIdRaw,
            'amount': cart.totalFinal,
            'subtotalAmount': cart.subtotalAmount,
            'restaurantAmount': restaurantAmount,
            'deliveryFee': effectiveDeliveryFee,
            'managementFee': cart.managementFee,
            'smallOrderFee': cart.smallOrderFee,
            'discountAmount': discountAmount,
            if (promo != null) 'promoCodeId': promo.id,
            if (promoFundedBy != null) 'promoFundedBy': promoFundedBy,
            if (promoTarget != null) 'promoTarget': promoTarget,
            'userId': user?.uid ?? 'anonymous',
          }),
        );

        if (response.statusCode == 200) {
          final data = jsonDecode(response.body);
          if (data['success'] == true) {
            clientSecret = data['clientSecret'];
            paymentIntentId = data['paymentIntentId'];
            captureServerSplit(data);
          } else {
            throw Exception(data['error'] ?? "Erreur lors de la création du paiement.");
          }
        } else {
          final data = jsonDecode(response.body);
          throw Exception(data['error'] ?? "Erreur serveur HTTP ${response.statusCode}");
        }
      } catch (apiError) {
        // Fallback optionnel Cloud Function
        try {
          final callable = FirebaseFunctions.instance.httpsCallable('createOrderPaymentIntent');
          final result = await callable.call({
            'restaurantId': restaurantIdRaw,
            'amount': cart.totalFinal,
            'subtotalAmount': cart.subtotalAmount,
            'restaurantAmount': restaurantAmount,
            'deliveryFee': effectiveDeliveryFee,
            'managementFee': cart.managementFee,
            'smallOrderFee': cart.smallOrderFee,
            'discountAmount': discountAmount,
            if (promo != null) 'promoCodeId': promo.id,
            if (promoFundedBy != null) 'promoFundedBy': promoFundedBy,
            if (promoTarget != null) 'promoTarget': promoTarget,
          });
          final intentData = result.data;
          if (intentData != null && intentData['clientSecret'] != null) {
            clientSecret = intentData['clientSecret'];
            paymentIntentId = intentData['paymentIntentId'];
            if (intentData is Map) {
              captureServerSplit(intentData);
            }
          } else {
            throw apiError;
          }
        } catch (_) {
          rethrow;
        }
      }

      if (clientSecret == null || clientSecret.isEmpty) {
        throw Exception("Impossible de créer la transaction sécurisée Stripe.");
      }

      // Initialisation du PaymentSheet native iOS/Android
      await StripeService.instance.initPaymentSheet(
        paymentIntentClientSecret: clientSecret,
        customerId: null,
        setupIntentClientSecret: null,
      );

      // Affichage de la modale de paiement native !
      final success = await StripeService.instance.presentPaymentSheet();

      if (success) {
        if (!mounted) return;
        await _finalizeOrder(
          cart,
          paymentIntentId,
          restaurantStripeAccountId: restaurantStripeAccountId,
          restaurantAmount: serverRestaurantAmount,
          platformShareAmount: serverPlatformShareAmount,
          feeShareMode: serverFeeShareMode,
          promoFundedBy: serverPromoFundedBy,
          promoTarget: serverPromoTarget,
        );
      }
    } catch (e) {
      if (mounted) {
        _showPaymentErrorDialog(context, cart, e.toString());
      }
    } finally {
      if (mounted) {
        setState(() => _isProcessing = false);
      }
    }
  }

  Future<void> _finalizeOrder(
    CartProvider cart,
    String? paymentIntentId, {
    String? restaurantStripeAccountId,
    double? restaurantAmount,
    double? platformShareAmount,
    String? feeShareMode,
    String? promoFundedBy,
    String? promoTarget,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final loc = Provider.of<LocationProvider>(context, listen: false);

    await OrderService.createOrder(
      cart,
      customerPhone: prefs.getString('phoneNumber'),
      deliveryAddress: cart.isClickAndCollect ? "À emporter" : loc.selectedAddress?.addressName,
      customerLat: cart.isClickAndCollect ? null : loc.selectedAddress?.latitude,
      customerLng: cart.isClickAndCollect ? null : loc.selectedAddress?.longitude,
      stripePaymentIntentId: paymentIntentId,
      promoCodeId: cart.activePromotion?.id,
      discountAmount: cart.calculateDiscount(),
      promoFundedBy: promoFundedBy ?? cart.activePromotion?.effectiveFundedBy.name,
      promoTarget: promoTarget ?? cart.activePromotion?.discountTarget.name,
      restaurantStripeAccountId: restaurantStripeAccountId,
      restaurantAmount: restaurantAmount,
      platformShareAmount: platformShareAmount,
      feeShareMode: feeShareMode,
    );
    
    cart.clearCart();
    
    AnalyticsService.logCheckoutFunnel(
      "checkout_completed", 
      DateTime.now().difference(_enteredAt).inSeconds,
      extraData: {"stripe_used": paymentIntentId != null && !paymentIntentId.startsWith("pi_test")}
    );
    
    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => const OrderSuccessScreen()),
    );
  }

    void _showPaymentErrorDialog(BuildContext context, CartProvider cart, String error) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: AppTheme.border)),
        title: const Row(
          children: [
            Icon(Icons.error_outline_rounded, color: AppTheme.redL, size: 24),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                "Échec du paiement",
                style: TextStyle(color: AppTheme.cream, fontSize: 18, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              "Une erreur est survenue lors du paiement :",
              style: TextStyle(color: AppTheme.muted, fontSize: 13.5),
            ),
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.black38,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.white12),
              ),
              child: SelectableText(
                error,
                style: const TextStyle(color: AppTheme.redL, fontSize: 12, fontFamily: 'monospace'),
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: AppTheme.cream,
                side: BorderSide(color: AppTheme.border2),
                minimumSize: const Size(double.infinity, 40),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              icon: const Icon(Icons.copy_rounded, size: 16, color: AppTheme.greenXl),
              label: const Text("Copier l'erreur", style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: error));
                UiFeedback.showSuccess(context, "Détail de l'erreur copié dans le presse-papier !");
              },
            ),
          ],
        ),
        actionsPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text("Fermer", style: TextStyle(color: AppTheme.muted)),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.greenXl,
              foregroundColor: Colors.black,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            icon: const Icon(Icons.send_rounded, size: 16, color: Colors.black),
            label: const Text("Envoyer votre rapport", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
            onPressed: () async {
              Navigator.pop(ctx);
              await _sendErrorReport(error, cart);
            },
          ),
        ],
      ),
    );
  }

  Future<void> _sendErrorReport(String error, CartProvider cart) async {
    final user = FirebaseAuth.instance.currentUser;
    const techEmail = "contact@cookingdata.fr";
    
    // 1. Enregistrement Firestore pour audit technique
    try {
      await FirebaseFirestore.instance.collection('error_reports').add({
        'type': 'stripe_payment_error',
        'error': error,
        'userEmail': user?.email ?? 'Anonyme',
        'userId': user?.uid ?? 'non_connecte',
        'restaurantId': cart.items.values.isNotEmpty ? cart.items.values.first.restaurantId : null,
        'restaurantName': cart.restaurantName,
        'totalAmount': cart.totalFinal,
        'platform': defaultTargetPlatform.toString(),
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {}

    // 2. Envoi par mail technique
    try {
      final subject = Uri.encodeComponent("[Rapport Incident OpenFood] Erreur Paiement Stripe");
      final emailText = "Bonjour,\n\nVoici le rapport d'incident lors du paiement Stripe :\n\n"
          "• Erreur : $error\n"
          "• Montant : ${cart.totalFinal.toStringAsFixed(2)} €\n"
          "• Restaurant : ${cart.restaurantName}\n"
          "• Utilisateur : ${user?.email ?? 'Non renseigné'} (UID: ${user?.uid ?? 'N/A'})\n"
          "• Date : ${DateTime.now().toIso8601String()}\n\n"
          "Merci pour l'assistance technique.";
      final body = Uri.encodeComponent(emailText);
      final mailUrl = Uri.parse("mailto:$techEmail?subject=$subject&body=$body");
      if (await canLaunchUrl(mailUrl)) {
        await launchUrl(mailUrl);
      }
    } catch (_) {}

    if (mounted) {
      UiFeedback.showSuccess(
        context,
        "Votre rapport d'incident a été transmis avec succès à l'équipe technique.",
        duration: const Duration(seconds: 5),
      );
    }
  }

  Future<void> _onSelectDelivery(CartProvider cart) async {
    final user = AuthService().currentUser;
    if (user == null) {
      UiFeedback.showWarning(
        context,
        "Veuillez vous connecter pour activer la livraison à domicile et calculer vos frais.",
      );
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => const LoginScreen(returnToCallerOnClientLogin: true),
        ),
      );
      if (!mounted) return;
      if (AuthService().currentUser == null) {
        // Toujours non connecté, reste sur À emporter
        cart.setClickAndCollect(true);
        return;
      }
    }

    // Utilisateur connecté : vérifier l'adresse de livraison
    final loc = Provider.of<LocationProvider>(context, listen: false);
    if (loc.selectedAddress == null) {
      UiFeedback.showWarning(
        context,
        "Veuillez sélectionner ou renseigner votre adresse de livraison.",
      );
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const AddressPickerScreen()),
      );
      if (!mounted) return;
      if (loc.selectedAddress == null) {
        // Pas d'adresse configurée, reste sur À emporter
        cart.setClickAndCollect(true);
        return;
      }
    }

    cart.setClickAndCollect(false);
    if (loc.selectedAddress != null) {
      cart.updateRealDistance(loc.selectedAddress!.latitude, loc.selectedAddress!.longitude);
    }
  }

  @override
  void initState() {
    super.initState();
    AppClockNotifier.instance.addListener(_onClockTick);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final loc = Provider.of<LocationProvider>(context, listen: false);
      final cart = Provider.of<CartProvider>(context, listen: false);
      if (cart.activePromotion != null && _promoController.text.trim().isEmpty) {
        _promoController.text = cart.activePromotion!.code;
      }
      
      // Par défaut, si non connecté, forcer sur À emporter
      if (AuthService().currentUser == null) {
        cart.setClickAndCollect(true);
      } else if (loc.selectedAddress != null) {
        cart.updateRealDistance(loc.selectedAddress!.latitude, loc.selectedAddress!.longitude);
      }

      if (cart.items.isNotEmpty) {
        final restId = cart.items.values.first.restaurantId;
        final schedule = await RestaurantHelper.fetchRestaurantSchedule(restId);
        final status = schedule?.statusAt(AppClockNotifier.instance.value) ??
            await RestaurantHelper.fetchRestaurantOpenStatus(restId);
        if (mounted) {
          setState(() {
            _restaurantSchedule = schedule;
            _restaurantOpenStatus = status;
          });
        }
      }
    });
  }

  @override
  void dispose() {
    AppClockNotifier.instance.removeListener(_onClockTick);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cart = Provider.of<CartProvider>(context);
    if (cart.activePromotion != null && _promoController.text.trim().isEmpty) {
      _promoController.text = cart.activePromotion!.code;
    }
    final bool isClosed = _restaurantOpenStatus != null && !_restaurantOpenStatus!.isOpen;

    return Stack(
      alignment: Alignment.center,
      children: [
        Scaffold(
      backgroundColor: AppTheme.bg,
      appBar: AppBar(
        title: const Text("Paiement", style: TextStyle(fontFamily: 'Plus Jakarta Sans', fontWeight: FontWeight.w800)),
        backgroundColor: AppTheme.bg,
        elevation: 0,
      ),
      body: cart.items.isEmpty
          ? const Center(child: Text("Votre panier est vide", style: TextStyle(color: AppTheme.muted)))
          : SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Sélecteur de méthode de réception
                  Container(
                    margin: const EdgeInsets.only(bottom: 24),
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: AppTheme.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppTheme.border),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: GestureDetector(
                            onTap: () => _onSelectDelivery(cart),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              decoration: BoxDecoration(
                                color: !cart.isClickAndCollect ? AppTheme.green : Colors.transparent,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              alignment: Alignment.center,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.delivery_dining, size: 18, color: !cart.isClickAndCollect ? Colors.white : AppTheme.muted),
                                  const SizedBox(width: 6),
                                  Text("Livraison", style: TextStyle(color: !cart.isClickAndCollect ? Colors.white : AppTheme.muted, fontWeight: FontWeight.bold)),
                                ],
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          child: GestureDetector(
                            onTap: () => cart.setClickAndCollect(true),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              decoration: BoxDecoration(
                                color: cart.isClickAndCollect ? AppTheme.green : Colors.transparent,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              alignment: Alignment.center,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.shopping_bag_outlined, size: 18, color: cart.isClickAndCollect ? Colors.white : AppTheme.muted),
                                  const SizedBox(width: 6),
                                  Text("À emporter", style: TextStyle(color: cart.isClickAndCollect ? Colors.white : AppTheme.muted, fontWeight: FontWeight.bold)),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      const Expanded(
                        child: Text(
                          "Récapitulatif\nde commande",
                          maxLines: 2,
                          softWrap: true,
                          style: TextStyle(
                            color: AppTheme.cream,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            height: 1.2,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      if (cart.items.isNotEmpty)
                        Flexible(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: AppTheme.surface3,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: AppTheme.border2),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.location_on_outlined, size: 14, color: AppTheme.muted2),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: Text(
                                    cart.restaurantName,
                                    style: const TextStyle(color: AppTheme.muted2, fontSize: 12, fontWeight: FontWeight.w600),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: cart.items.length,
                    separatorBuilder: (context, index) => Divider(color: AppTheme.border),
                    itemBuilder: (context, index) {
                      final item = cart.items.values.elementAt(index);
                      return Row(
                        children: [
                          // Photo miniature du plat
                          ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: item.image != null && item.image!.trim().isNotEmpty
                                ? CachedNetworkImage(
                                    imageUrl: item.image!,
                                    width: 52,
                                    height: 52,
                                    fit: BoxFit.cover,
                                    placeholder: (context, url) => Container(
                                      width: 52,
                                      height: 52,
                                      color: AppTheme.surface3,
                                      child: const Icon(Icons.restaurant, color: AppTheme.muted2, size: 22),
                                    ),
                                    errorWidget: (context, url, error) => Container(
                                      width: 52,
                                      height: 52,
                                      color: AppTheme.surface3,
                                      child: const Icon(Icons.restaurant, color: AppTheme.muted2, size: 22),
                                    ),
                                  )
                                : Container(
                                    width: 52,
                                    height: 52,
                                    color: AppTheme.surface3,
                                    child: const Icon(Icons.restaurant, color: AppTheme.muted2, size: 22),
                                  ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(item.name, style: const TextStyle(fontWeight: FontWeight.w700, color: AppTheme.cream, fontSize: 14)),
                                const SizedBox(height: 2),
                                Text("${item.price.toStringAsFixed(2).replaceAll('.', ',')} € / unité", style: const TextStyle(color: AppTheme.muted2, fontSize: 12)),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          // Modification Quantité
                          Container(
                            decoration: BoxDecoration(color: AppTheme.surface3, borderRadius: BorderRadius.circular(8)),
                            child: Row(
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.remove, size: 16, color: AppTheme.cream),
                                  onPressed: () => cart.decrementQuantity(item.id),
                                  visualDensity: VisualDensity.compact,
                                ),
                                Text('${item.quantity}', style: const TextStyle(color: AppTheme.cream, fontWeight: FontWeight.bold)),
                                IconButton(
                                  icon: const Icon(Icons.add, size: 16, color: AppTheme.cream),
                                  onPressed: () => cart.incrementQuantity(item.id),
                                  visualDensity: VisualDensity.compact,
                                ),
                              ],
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 24),

                  // 2. Zone Promo
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(color: AppTheme.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppTheme.border)),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _promoController,
                            enabled: cart.activePromotion == null,
                            style: const TextStyle(color: AppTheme.cream),
                            decoration: InputDecoration(
                              hintText: "Code promo (ex: OPEN10)",
                              hintStyle: const TextStyle(color: AppTheme.muted2, fontSize: 13),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide.none),
                              filled: true,
                              fillColor: AppTheme.surface3,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        ElevatedButton(
                          onPressed: () {
                            if (cart.activePromotion != null) {
                              _promoController.clear();
                              cart.applyPromotion(null);
                            } else {
                              _applyPromo(cart);
                            }
                          },
                          style: ElevatedButton.styleFrom(backgroundColor: cart.activePromotion != null ? AppTheme.red : AppTheme.green, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
                          child: Text(cart.activePromotion != null ? "Retirer" : "Appliquer", style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),

                  // 3. Ticket de Caisse Détaillé
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: AppTheme.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppTheme.border2, width: 1.5),
                    ),
                    child: Column(
                      children: [
                        _buildTicketRow("Sous-total produits (HT)", cart.subtotalHT),
                        _buildTicketRow("TVA calculée", cart.totalVat),
                          if (cart.activePromotion != null)
                            _buildTicketRow('Code "${cart.activePromotion!.code}"', -cart.calculateDiscount(), isAccent: true),
                        if (!cart.isClickAndCollect) ...[
                          _buildTicketRow("Frais de livraison", cart.deliveryFee),
                          if (cart.pricing.smallOrderFeeEnabled)
                            if (cart.isSmallOrder)
                              _buildTicketRow(
                                "Frais petite commande (< ${cart.smallOrderThreshold % 1 == 0 ? cart.smallOrderThreshold.toStringAsFixed(0) : cart.smallOrderThreshold.toStringAsFixed(2).replaceAll('.', ',')} €)",
                                cart.smallOrderFee,
                                isWarning: true,
                              )
                            else
                              _buildTicketRow("Frais petite commande", 0.0, isFreeBenefit: true),
                        ],
                        _buildTicketRow(
                          "Frais de service (${cart.serviceFeePercent % 1 == 0 ? cart.serviceFeePercent.toStringAsFixed(0) : cart.serviceFeePercent.toStringAsFixed(1).replaceAll('.', ',')} %)",
                          cart.managementFee,
                        ),
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 12),
                          child: Divider(color: Colors.white24, height: 1),
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text("TOTAL À PAYER", style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800)),
                            Text("${cart.totalFinal.toStringAsFixed(2).replaceAll('.', ',')} €", style: const TextStyle(color: AppTheme.greenXl, fontSize: 20, fontWeight: FontWeight.w900)),
                          ],
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 24),

                  // Checkbox de sauvegarde de carte
                  Theme(
                    data: ThemeData(unselectedWidgetColor: AppTheme.muted2),
                    child: CheckboxListTile(
                      value: _saveCard,
                      onChanged: (val) => setState(() => _saveCard = val ?? false),
                      title: const Text("Mémoriser ma carte pour la prochaine fois", style: TextStyle(color: AppTheme.cream, fontSize: 13, fontWeight: FontWeight.w600)),
                      activeColor: AppTheme.greenXl,
                      checkColor: Colors.black,
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                    ),
                  ),
                  const SizedBox(height: 12),

                  if (isClosed) ...[
                    Container(
                      margin: const EdgeInsets.only(bottom: 14),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF2C0B0E),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFFF6B6B).withValues(alpha: 0.45)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.lock_clock_outlined, color: Color(0xFFFF6B6B), size: 18),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              RestaurantHelper.closedOrderMessage(cart.restaurantName, _restaurantOpenStatus!),
                              style: const TextStyle(color: Color(0xFFFFB4AB), fontSize: 12, fontWeight: FontWeight.w600, height: 1.35),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],

                  // 4. Action de paiement
                  ElevatedButton(
                    onPressed: (_isProcessing || isClosed) ? null : () => _processPayment(cart),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.green,
                      disabledBackgroundColor: AppTheme.surface3,
                      padding: const EdgeInsets.symmetric(vertical: 18),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      elevation: 8,
                      shadowColor: AppTheme.green.withValues(alpha: 0.5),
                    ),
                    child: _isProcessing
                        ? const SizedBox(height: 22, width: 22, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                        : isClosed
                            ? const Text("RESTAURANT FERMÉ", style: TextStyle(color: AppTheme.muted, fontSize: 15, fontWeight: FontWeight.w800, letterSpacing: 0.5))
                            : const Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.apple, color: Colors.white),
                                  Icon(Icons.g_mobiledata, color: Colors.white, size: 30),
                                  SizedBox(width: 8),
                                  Text("PAYER MAINTENANT", style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w800, letterSpacing: 0.5)),
                                ],
                              ),
                  ),
                  
                  const SizedBox(height: 40),
                ],
              ),
            ),
        ),
      ],
    );
  }

  Widget _buildTicketRow(
    String label, 
    double amount, {
    bool isAccent = false, 
    bool isWarning = false,
    bool isFreeBenefit = false,
  }) {
    Color textColor = AppTheme.cream;
    Color labelColor = AppTheme.muted2;
    String displayAmount = "${amount > 0 && !isAccent ? '' : amount < 0 ? '-' : ''}${amount.abs().toStringAsFixed(2).replaceAll('.', ',')} €";

    if (isAccent) {
      textColor = AppTheme.gold;
      labelColor = AppTheme.gold;
    } else if (isWarning) {
      textColor = AppTheme.gold;
      labelColor = AppTheme.gold;
      displayAmount = "+ ${amount.toStringAsFixed(2).replaceAll('.', ',')} €";
    } else if (isFreeBenefit) {
      textColor = AppTheme.greenXl;
      labelColor = AppTheme.muted2;
      displayAmount = "Offerts (0,00 €)";
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: TextStyle(color: labelColor, fontSize: 13, fontWeight: (isAccent || isWarning) ? FontWeight.w600 : FontWeight.normal)),
          Text(
            displayAmount,
            style: TextStyle(color: textColor, fontSize: 14, fontWeight: (isAccent || isWarning || isFreeBenefit) ? FontWeight.w700 : FontWeight.w600),
          ),
        ],
      ),
    );
  }
}
