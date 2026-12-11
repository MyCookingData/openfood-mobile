import 'package:flutter/material.dart';
import 'package:openfood_models/openfood_models.dart';
import 'package:provider/provider.dart';
import '../../core/theme.dart';
import '../../providers/cart_provider.dart';
import '../providers/location_provider.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'auth/login_screen.dart';
import '../services/analytics_service.dart';
import '../utils/app_clock_notifier.dart';
import '../utils/restaurant_helper.dart';
import '../utils/ui_feedback.dart';
import 'checkout_screen.dart';

class CartScreen extends StatefulWidget {
  const CartScreen({super.key});

  @override
  State<CartScreen> createState() => _CartScreenState();
}

class _CartScreenState extends State<CartScreen> {
  final DateTime _enteredCartAt = DateTime.now();
  RestaurantOpenStatus? _restaurantOpenStatus;
  RestaurantScheduleSnapshot? _restaurantSchedule;
  bool _isCheckingOpenStatus = false;

  @override
  void initState() {
    super.initState();
    AppClockNotifier.instance.addListener(_onClockTick);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final loc = Provider.of<LocationProvider>(context, listen: false);
      final cart = Provider.of<CartProvider>(context, listen: false);
      if (loc.selectedAddress != null) {
        cart.updateRealDistance(loc.selectedAddress!.latitude, loc.selectedAddress!.longitude);
      }
      if (cart.items.isNotEmpty) {
        _refreshRestaurantStatus(cart.items.values.first.restaurantId);
      }
    });
  }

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

  Future<void> _refreshRestaurantStatus(String restaurantId) async {
    if (mounted) setState(() => _isCheckingOpenStatus = true);
    final schedule = await RestaurantHelper.fetchRestaurantSchedule(restaurantId);
    if (!mounted) return;
    final status = schedule?.statusAt(AppClockNotifier.instance.value) ??
        await RestaurantHelper.fetchRestaurantOpenStatus(restaurantId);
    if (!mounted) return;
    setState(() {
      _restaurantSchedule = schedule;
      _restaurantOpenStatus = status;
      _isCheckingOpenStatus = false;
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
    final items = cart.items.values.toList();

    return Stack(
      alignment: Alignment.center,
      children: [
        Scaffold(
      backgroundColor: AppTheme.bg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        title: Text(
          "Mon Panier",
          style: AppTheme.titleStyle.copyWith(fontSize: 18),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: AppTheme.cream),
          onPressed: () => Navigator.pop(context),
        ),
        actions: [
          if (items.isNotEmpty)
            TextButton(
              onPressed: () {
                // Demande de confirmation avant de vider le panier
                showDialog(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    backgroundColor: AppTheme.surface,
                    title: const Text("Vider le panier ?", style: TextStyle(color: AppTheme.cream, fontWeight: FontWeight.bold)),
                    content: const Text("Êtes-vous sûr de vouloir supprimer tous les articles de votre panier ?", style: TextStyle(color: AppTheme.muted)),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text("Annuler", style: TextStyle(color: AppTheme.muted2)),
                      ),
                      TextButton(
                        onPressed: () {
                          Navigator.pop(ctx);
                          cart.clearCart();
                        },
                        child: const Text("Vider", style: TextStyle(color: AppTheme.redL, fontWeight: FontWeight.bold)),
                      ),
                    ],
                  ),
                );
              },
              child: const Text("Vider", style: TextStyle(color: AppTheme.redL, fontSize: 13, fontWeight: FontWeight.w600)),
            ),
        ],
      ),
      body: items.isEmpty
          ? _buildEmptyCart(context)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (items.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(left: 20, right: 20, top: 20),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(color: AppTheme.surface3, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppTheme.border2)),
                      child: Row(
                          children: [
                            const Text("📍 Commande chez", style: TextStyle(color: AppTheme.muted2, fontSize: 13, fontWeight: FontWeight.w600)),
                            const Spacer(),
                            Text(
                              cart.restaurantName, 
                              style: const TextStyle(color: AppTheme.cream, fontSize: 14, fontWeight: FontWeight.bold)
                            ),
                          ],
                      ),
                    ),
                  ),
                Expanded(
                  child: ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
                    itemCount: items.length,
                    separatorBuilder: (context, index) => const SizedBox(height: 16),
                    itemBuilder: (context, i) {
                      final item = items[i];
                      return _buildCartItemLine(context, cart, item);
                    },
                  ),
                ),
                _buildBottomSummary(context, cart),
              ],
            ),
        ),
      ],
    );
  }

  Widget _buildEmptyCart(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 100,
            height: 100,
            decoration: const BoxDecoration(color: AppTheme.surface2, shape: BoxShape.circle),
            child: const Center(child: Text("🛒", style: TextStyle(fontSize: 40))),
          ),
          const SizedBox(height: 24),
          Text("Votre panier est vide", style: AppTheme.titleStyle.copyWith(fontSize: 22)),
          const SizedBox(height: 10),
          const Text("Parcourez nos superbes restaurants pour y ajouter des plats appétissants.", textAlign: TextAlign.center, style: TextStyle(color: AppTheme.muted, fontSize: 14)),
          const SizedBox(height: 30),
          ElevatedButton(
            onPressed: () => Navigator.pop(context),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.greenXl,
              foregroundColor: AppTheme.bg,
              padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
              textStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
            ),
            child: const Text("Trouver à manger"),
          )
        ],
      ),
    );
  }

  Widget _buildCartItemLine(BuildContext context, CartProvider cart, dynamic item) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.border),
      ),
      child: Row(
        children: [
          // Titre et Prix de l'article (TTC total pour cette ligne)
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  style: const TextStyle(color: AppTheme.cream, fontSize: 16, fontWeight: FontWeight.w700),
                ),
                if (item.selectedOptions != null && item.selectedOptions!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    item.selectedOptions!.map((o) => "${o['name']}").join(", "),
                    style: const TextStyle(color: AppTheme.muted, fontSize: 13, fontStyle: FontStyle.italic),
                  ),
                ],
                const SizedBox(height: 4),
                Text(
                  "${item.priceHT.toStringAsFixed(2)} € HT l'unité (+ TVA ${item.vatRate}%)",
                  style: const TextStyle(color: AppTheme.muted2, fontSize: 12),
                ),
                const SizedBox(height: 8),
                Text(
                  "${item.subtotal.toStringAsFixed(2)} € TTC",
                  style: const TextStyle(color: AppTheme.greenXl, fontSize: 15, fontWeight: FontWeight.w800),
                ),
              ],
            ),
          ),
          // Boutons + / -
          Container(
            decoration: BoxDecoration(
              color: AppTheme.surface2,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: AppTheme.border2),
            ),
            child: Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.remove, color: AppTheme.cream, size: 18),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                  onPressed: () {
                    HapticFeedback.lightImpact();
                    cart.decrementQuantity(item.id);
                  },
                ),
                Text(
                  "${item.quantity}",
                  style: const TextStyle(color: AppTheme.cream, fontWeight: FontWeight.bold, fontSize: 16),
                ),
                IconButton(
                  icon: const Icon(Icons.add, color: AppTheme.greenXl, size: 18),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                  onPressed: () {
                    HapticFeedback.lightImpact();
                    try {
                      cart.incrementQuantity(item.id);
                    } catch (e) {
                      UiFeedback.showError(
                        context,
                        "Impossible d'ajouter plus de 20 articles pour une commande.",
                      );
                    }
                  },
                ),
              ],
            ),
          )
        ],
      ),
    );
  }

  Widget _buildSmallOrderPromoBanner(CartProvider cart) {
    if (cart.isClickAndCollect || cart.items.isEmpty || !cart.pricing.smallOrderFeeEnabled) {
      return const SizedBox.shrink();
    }

    final isSmall = cart.isSmallOrder;
    final remaining = cart.remainingForFreeSmallOrder;
    final progress = cart.smallOrderProgress;
    final feeStr = cart.smallOrderFeeAmount.toStringAsFixed(2).replaceAll('.', ',');
    final threshShortStr = cart.smallOrderThreshold % 1 == 0
        ? '${cart.smallOrderThreshold.toStringAsFixed(0)} €'
        : '${cart.smallOrderThreshold.toStringAsFixed(2).replaceAll('.', ',')} €';
    final threshFullStr = '${cart.smallOrderThreshold.toStringAsFixed(2).replaceAll('.', ',')} €';

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isSmall
              ? [const Color(0xFF2E1C0A), const Color(0xFF1E1306)]
              : [const Color(0xFF0C2715), const Color(0xFF091D10)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isSmall ? AppTheme.gold.withValues(alpha: 0.5) : AppTheme.greenXl.withValues(alpha: 0.5),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: (isSmall ? AppTheme.gold : AppTheme.greenXl).withValues(alpha: 0.12),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: (isSmall ? AppTheme.gold : AppTheme.greenXl).withValues(alpha: 0.2),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  isSmall ? Icons.card_giftcard_rounded : Icons.check_circle_outline,
                  color: isSmall ? AppTheme.gold : AppTheme.greenXl,
                  size: 18,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isSmall
                      ? "Bon plan : $feeStr € de frais offerts dès $threshShortStr"
                      : "Bon plan débloqué : Frais de $feeStr € offerts",
                  style: TextStyle(
                    color: isSmall ? AppTheme.gold : AppTheme.greenXl,
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.3,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: isSmall ? AppTheme.gold.withValues(alpha: 0.3) : AppTheme.greenXl.withValues(alpha: 0.3),
                  ),
                ),
                child: Text(
                  isSmall ? "+ $feeStr € si < $threshShortStr" : "$feeStr € OFFERTS",
                  style: TextStyle(
                    color: isSmall ? AppTheme.gold : AppTheme.greenXl,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            isSmall
                ? "Ajoutez encore ${remaining.toStringAsFixed(2).replaceAll('.', ',')} € pour vous faire offrir intégralement les frais petite commande de $feeStr € !"
                : "Félicitations ! Votre commande atteint $threshFullStr : les frais petite commande de $feeStr € vous sont intégralement offerts.",
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.9),
              fontSize: 12,
              height: 1.3,
            ),
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 6,
              backgroundColor: Colors.white.withValues(alpha: 0.1),
              valueColor: AlwaysStoppedAnimation<Color>(
                isSmall ? AppTheme.gold : AppTheme.greenXl,
              ),
            ),
          ),
          const SizedBox(height: 5),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                "${cart.subtotalAmount.toStringAsFixed(2)} €",
                style: const TextStyle(color: Colors.white54, fontSize: 10),
              ),
              Text(
                "Objectif : 15,00 €",
                style: TextStyle(
                  color: isSmall ? AppTheme.gold : AppTheme.greenXl,
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBottomSummary(BuildContext context, CartProvider cart) {
    // Calcul du sous-total TTC des articles avant frais de service
    double subTotal = 0;
    for (var item in cart.items.values) {
      subTotal += item.subtotal;
    }
    final bool isClosed = _restaurantOpenStatus != null && !_restaurantOpenStatus!.isOpen;

    return Container(
      padding: const EdgeInsets.only(top: 24, left: 24, right: 24, bottom: 40),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.5),
            offset: const Offset(0, -10),
            blurRadius: 30,
          )
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSmallOrderPromoBanner(cart),
          Text("Résumé de la commande", style: AppTheme.titleStyle.copyWith(fontSize: 18)),
          const SizedBox(height: 16),
          // Sous-total HT
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text("Sous-total (HT)", style: TextStyle(color: AppTheme.muted, fontSize: 13)),
              Text("${cart.subtotalHT.toStringAsFixed(2)} €", style: const TextStyle(color: AppTheme.cream, fontSize: 13, fontWeight: FontWeight.w600)),
            ],
          ),
          const SizedBox(height: 8),
          // TVA
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text("TVA", style: TextStyle(color: AppTheme.muted, fontSize: 13)),
              Text("${cart.totalVat.toStringAsFixed(2)} €", style: const TextStyle(color: AppTheme.cream, fontSize: 13, fontWeight: FontWeight.w600)),
            ],
          ),
          const SizedBox(height: 8),
          // Sous-total TTC
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text("Sous-total (TTC)", style: TextStyle(color: AppTheme.muted, fontSize: 14)),
              Text("${subTotal.toStringAsFixed(2)} €", style: const TextStyle(color: AppTheme.cream, fontSize: 14, fontWeight: FontWeight.bold)),
            ],
          ),
          const SizedBox(height: 8),
          if (cart.activePromotion != null) ...[
            Builder(
              builder: (_) {
                final promo = cart.activePromotion!;
                final discount = cart.calculateDiscount();
                final String rightLabel = discount > 0
                    ? "-${discount.toStringAsFixed(2)} €"
                    : (promo.minAmount != null && cart.subtotalAmount < promo.minAmount!
                        ? "Min. ${promo.minAmount!.toStringAsFixed(0)} €"
                        : "Actif");
                return Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.local_offer_rounded, color: AppTheme.greenXl, size: 15),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              'Code promo "${promo.code}"',
                              style: const TextStyle(color: AppTheme.greenXl, fontSize: 13, fontWeight: FontWeight.w700),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 6),
                          GestureDetector(
                            onTap: () => cart.applyPromotion(null),
                            child: const Icon(Icons.close, color: AppTheme.muted, size: 15),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      rightLabel,
                      style: const TextStyle(color: AppTheme.greenXl, fontSize: 13, fontWeight: FontWeight.w700),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 8),
          ],
          // Frais de livraison
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text("Frais de livraison", style: TextStyle(color: AppTheme.muted, fontSize: 14)),
              Text(
                cart.deliveryFee < 0 
                  ? "Non disponible" 
                  : "${cart.deliveryFee.toStringAsFixed(2)} €", 
                style: TextStyle(color: cart.deliveryFee < 0 ? AppTheme.red : AppTheme.cream, fontSize: 14, fontWeight: FontWeight.w600)
              ),
            ],
          ),
          const SizedBox(height: 8),
          // Frais de gestion
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                "Frais de service (${cart.serviceFeePercent % 1 == 0 ? cart.serviceFeePercent.toStringAsFixed(0) : cart.serviceFeePercent.toStringAsFixed(1).replaceAll('.', ',')} %)",
                style: const TextStyle(color: AppTheme.muted, fontSize: 14),
              ),
              Text(
                "${cart.managementFee.toStringAsFixed(2)} €", 
                style: const TextStyle(color: AppTheme.cream, fontSize: 14, fontWeight: FontWeight.w600)
              ),
            ],
          ),
          if (!cart.isClickAndCollect && cart.pricing.smallOrderFeeEnabled) ...[
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      "Frais petite commande",
                      style: TextStyle(
                        color: cart.isSmallOrder ? AppTheme.gold : AppTheme.muted,
                        fontSize: 14,
                        fontWeight: cart.isSmallOrder ? FontWeight.w600 : FontWeight.normal,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Tooltip(
                      message:
                          "Frais de ${cart.smallOrderFeeAmount.toStringAsFixed(2).replaceAll('.', ',')} € pour les commandes en livraison inférieures à ${cart.smallOrderThreshold.toStringAsFixed(2).replaceAll('.', ',')} € (offerts dès ${cart.smallOrderThreshold.toStringAsFixed(2).replaceAll('.', ',')} €).",
                      child: Icon(
                        Icons.info_outline,
                        size: 14,
                        color: cart.isSmallOrder ? AppTheme.gold : AppTheme.muted,
                      ),
                    ),
                  ],
                ),
                Text(
                  cart.isSmallOrder
                      ? "+ ${cart.smallOrderFee.toStringAsFixed(2).replaceAll('.', ',')} €"
                      : "Offerts (0,00 €)",
                  style: TextStyle(
                    color: cart.isSmallOrder ? AppTheme.gold : AppTheme.greenXl,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ],
          if (cart.deliveryFee < 0) ...[
            const SizedBox(height: 8),
            Text(
              "Désolé, vous êtes trop loin de ce restaurant (plus de ${cart.maxDeliveryDistanceKm % 1 == 0 ? cart.maxDeliveryDistanceKm.toStringAsFixed(0) : cart.maxDeliveryDistanceKm.toStringAsFixed(1)}km) pour être livré.",
              style: const TextStyle(color: AppTheme.red, fontSize: 13, fontWeight: FontWeight.bold)
            ),
          ],
          const SizedBox(height: 16),
          const Divider(color: AppTheme.surface3, thickness: 1),
          const SizedBox(height: 16),
          // Total
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              const Text("Total à payer", style: TextStyle(color: AppTheme.cream, fontSize: 16, fontWeight: FontWeight.bold)),
              Text(
                cart.deliveryFee < 0 ? "-- €" : "${cart.totalFinal.toStringAsFixed(2)} €",
                style: const TextStyle(color: AppTheme.greenXl, fontSize: 24, fontWeight: FontWeight.w900, fontFamily: 'Bricolage Grotesque'),
              ),
            ],
          ),
          const SizedBox(height: 24),
          if (isClosed)
            Container(
              width: double.infinity,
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
          // CTA
          ElevatedButton(
            onPressed: (cart.deliveryFee < 0 || isClosed || _isCheckingOpenStatus) ? null : () async {
              HapticFeedback.lightImpact();
              if (cart.items.isEmpty) {
                UiFeedback.showWarning(
                  context,
                  "Votre panier est vide.",
                );
                return;
              }
              if (FirebaseAuth.instance.currentUser == null) {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => const LoginScreen(returnToCallerOnClientLogin: true),
                  ),
                );
                UiFeedback.showInfo(
                  context,
                  "Vous devez vous connecter ou créer un compte pour passer commande.",
                );
                return;
              }

              setState(() => _isCheckingOpenStatus = true);
              final liveStatus = await RestaurantHelper.fetchRestaurantOpenStatus(
                cart.items.values.first.restaurantId,
              );
              if (!context.mounted) return;
              if (mounted) {
                setState(() {
                  _restaurantOpenStatus = liveStatus;
                  _isCheckingOpenStatus = false;
                });
              }
              if (!liveStatus.isOpen) {
                UiFeedback.showError(
                  context,
                  RestaurantHelper.closedOrderMessage(cart.restaurantName, liveStatus),
                );
                return;
              }

              AnalyticsService.logCheckoutFunnel(
                "cart_reviewed",
                DateTime.now().difference(_enteredCartAt).inSeconds,
              );
              Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => const CheckoutScreen()),
              );
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.green,
              disabledBackgroundColor: AppTheme.surface3,
              foregroundColor: Colors.white,
              minimumSize: const Size(double.infinity, 56),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              elevation: 4,
              shadowColor: AppTheme.green.withValues(alpha: 0.5),
            ),
            child: isClosed
                ? const Text("Restaurant fermé", style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.muted))
                : const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text("Passer au paiement", style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                      SizedBox(width: 8),
                      Icon(Icons.arrow_forward_rounded, size: 20),
                    ],
                  ),
          )
        ],
      ),
    );
  }
}
