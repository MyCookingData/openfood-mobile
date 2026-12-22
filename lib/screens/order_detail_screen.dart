import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:openfood_models/openfood_models.dart';
import 'package:provider/provider.dart';
import '../core/theme.dart';
import '../providers/cart_provider.dart';
import '../services/brevo_events_service.dart';
import '../services/order_email_service.dart';
import '../utils/string_extensions.dart';
import '../utils/ui_feedback.dart';
import 'cart_screen.dart';

/// Ajoute les articles d'une commande passee dans le panier (avec confirmation si autre restaurant).
Future<void> reorderItemsFromOrder(BuildContext context, OrderModel order) async {
  if (order.items.isEmpty) {
    UiFeedback.showWarning(context, 'Aucun article récupérable dans cette commande.');
    return;
  }
  final cart = Provider.of<CartProvider>(context, listen: false);
  if (cart.items.isNotEmpty) {
    final currentResto = cart.items.values.first.restaurantId.split(' · ').first.trim();
    final orderResto = order.restaurantId.split(' · ').first.trim();
    if (currentResto.isNotEmpty && orderResto.isNotEmpty && currentResto != orderResto) {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: AppTheme.surface,
          title: const Text('Remplacer le panier actuel ?', style: TextStyle(color: AppTheme.cream)),
          content: Text(
            'Votre panier contient déjà des articles d\'un autre restaurant. '
            'Voulez-vous le remplacer par votre commande chez ${order.restaurantName.formattedRestaurantName} ?',
            style: const TextStyle(color: AppTheme.muted),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Annuler', style: TextStyle(color: AppTheme.muted2)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: AppTheme.green, foregroundColor: Colors.white),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Remplacer'),
            ),
          ],
        ),
      );
      if (confirm != true || !context.mounted) return;
      cart.clearCart();
    }
  }

  for (var i = 0; i < order.items.length; i++) {
    final raw = order.items[i];
    final vatRate = (raw['vatRate'] as num?)?.toDouble() ?? 2.1;
    final rawPrice = (raw['price'] as num?)?.toDouble();
    final rawHt = (raw['priceHT'] as num?)?.toDouble();
    final double priceHt = rawHt ?? (rawPrice != null ? rawPrice / (1 + vatRate / 100) : 0.0);
    final int qty = ((raw['quantity'] as num?)?.toInt() ?? 1).clamp(1, 99);
    final opts = raw['selectedOptions'] is List
        ? List<Map<String, dynamic>>.from(
            (raw['selectedOptions'] as List).whereType<Map>().map((m) => Map<String, dynamic>.from(m)),
          )
        : null;

    cart.addItem(
      CartItem(
        id: raw['id']?.toString() ?? '${order.id}_item_$i',
        name: raw['name']?.toString() ?? 'Article',
        priceHT: priceHt,
        vatRate: vatRate,
        quantity: qty,
        category: '',
        restaurantId: order.restaurantId,
        restaurantName: order.restaurantName,
        selectedOptions: opts,
      ),
    );
  }

  if (!context.mounted) return;
  Navigator.push(context, MaterialPageRoute(builder: (_) => const CartScreen()));
}

class OrderDetailScreen extends StatefulWidget {
  final OrderModel initialOrder;
  const OrderDetailScreen({super.key, required this.initialOrder});

  @override
  State<OrderDetailScreen> createState() => _OrderDetailScreenState();
}

class _OrderDetailScreenState extends State<OrderDetailScreen> {
  bool _sendingInvoice = false;
  int _selectedMealRating = 5;
  int _selectedDriverRating = 5;
  bool _submittingReview = false;
  final _reviewCommentCtrl = TextEditingController();

  @override
  void dispose() {
    _reviewCommentCtrl.dispose();
    super.dispose();
  }

  Future<void> _submitReview(OrderModel order, bool isClickAndCollect) async {
    setState(() => _submittingReview = true);
    try {
      final hasDriver = !isClickAndCollect && order.hasAssignedDriver;
      await BrevoEventsService.submitOrderReview(
        orderId: order.id,
        rating: _selectedMealRating,
        driverRating: hasDriver ? _selectedDriverRating : null,
        comment: _reviewCommentCtrl.text,
      );
      if (!mounted) return;
      UiFeedback.showSuccess(context, 'Merci pour votre avis !');
    } catch (e) {
      if (!mounted) return;
      UiFeedback.showError(context, e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _submittingReview = false);
    }
  }

  String _fmtEur(double amount) => '${amount.toStringAsFixed(2).replaceAll('.', ',')} €';

  String _fmtDateTime(DateTime dt) {
    final d = dt.toLocal();
    return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year} à '
        '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  (String label, Color color, IconData icon, double progress) _statusMeta(int status) {
    switch (status) {
      case 0:
        return ('En attente du restaurant', AppTheme.gold, Icons.schedule, 0.2);
      case 1:
        return ('En cuisine', const Color(0xFFF2994A), Icons.restaurant, 0.5);
      case 2:
        return ('En route vers vous', AppTheme.greenXl, Icons.moped, 0.8);
      case 3:
        return ('Livrée / Réceptionnée', AppTheme.greenXl, Icons.check_circle, 1.0);
      case 4:
        return ('Annulée', AppTheme.red, Icons.cancel, 0.0);
      default:
        return ('En attente', AppTheme.muted2, Icons.help_outline, 0.0);
    }
  }

  String _formatOptions(dynamic rawOpts) {
    if (rawOpts == null) return '';
    if (rawOpts is List) {
      final parts = <String>[];
      for (final opt in rawOpts) {
        if (opt is String && opt.trim().isNotEmpty) {
          parts.add(opt.trim());
        } else if (opt is Map) {
          final label = (opt['name'] ?? opt['label'] ?? opt['title'] ?? opt['value'] ?? '').toString().trim();
          if (label.isNotEmpty) parts.add(label);
        }
      }
      return parts.join(', ');
    }
    if (rawOpts is Map) {
      return rawOpts.values.map((v) => v.toString().trim()).where((s) => s.isNotEmpty).join(', ');
    }
    return '';
  }

  Future<void> _resendInvoiceEmail(OrderModel order) async {
    setState(() => _sendingInvoice = true);
    try {
      final res = await OrderEmailService.sendOrderEmail(
        orderId: order.id,
        type: 'order_delivered',
        forceResend: true,
      );
      if (!mounted) return;
      if (res['skipped'] == true) {
        UiFeedback.showWarning(
          context,
          'Aucune adresse e-mail n\'est associée à votre compte pour recevoir la facture.',
        );
      } else {
        final to = res['to']?.toString() ?? 'votre adresse e-mail';
        UiFeedback.showSuccess(context, 'Facture envoyée à $to !');
      }
    } catch (e) {
      if (!mounted) return;
      UiFeedback.showError(context, e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _sendingInvoice = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.bg,
      appBar: AppBar(
        backgroundColor: AppTheme.bg,
        elevation: 0,
        title: Text(
          'Commande #${widget.initialOrder.shortOrderNumber}',
          style: const TextStyle(fontFamily: 'Plus Jakarta Sans', fontWeight: FontWeight.w800),
        ),
      ),
      body: StreamBuilder<DocumentSnapshot>(
        stream: FirebaseFirestore.instance.collection('orders').doc(widget.initialOrder.id).snapshots(),
        builder: (context, snapshot) {
          OrderModel order = widget.initialOrder;
          if (snapshot.hasData && snapshot.data!.exists) {
            try {
              order = OrderModel.fromFirestore(snapshot.data!);
            } catch (_) {}
          }

          final (statusLabel, statusColor, statusIcon, progress) = _statusMeta(order.status);
          final bool isOngoing = order.status < 3;
          final bool isDelivered = order.status == 3;
          final String address = (order.deliveryAddress ?? '').trim();
          final bool isClickAndCollect = address.isEmpty || address.toLowerCase() == 'à emporter';

          double computedItemsTTC = 0.0;
          double computedItemsHT = 0.0;
          for (final item in order.items) {
            final qty = ((item['quantity'] as num?)?.toInt() ?? 1).clamp(1, 999);
            final vatRate = (item['vatRate'] as num?)?.toDouble() ?? 2.1;
            final unitTTC = (item['price'] as num?)?.toDouble() ??
                (((item['priceHT'] as num?)?.toDouble() ?? 0.0) * (1 + vatRate / 100));
            final unitHT = (item['priceHT'] as num?)?.toDouble() ??
                (vatRate > 0 ? unitTTC / (1 + vatRate / 100) : unitTTC);
            computedItemsTTC += unitTTC * qty;
            computedItemsHT += unitHT * qty;
          }
          final double subtotalTTC = order.subtotalAmount ?? computedItemsTTC;
          final double discount = (order.discountAmount ?? 0.0).clamp(0.0, subtotalTTC);
          final double scale = (computedItemsTTC > 0 && discount > 0)
              ? ((subtotalTTC - discount) / computedItemsTTC).clamp(0.0, 1.0)
              : 1.0;
          final double netItemsHT = computedItemsHT * scale;
          final double netItemsVat = ((subtotalTTC - discount) - netItemsHT).clamp(0.0, double.infinity);

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
            children: [
              // 1. Statut & Références
              _buildCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: statusColor.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(statusIcon, color: statusColor, size: 22),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                statusLabel,
                                style: TextStyle(color: statusColor, fontSize: 16, fontWeight: FontWeight.w800),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Passée le ${_fmtDateTime(order.createdAt)}',
                                style: const TextStyle(color: AppTheme.muted2, fontSize: 12.5),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (isOngoing) ...[
                      const SizedBox(height: 14),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: progress,
                          backgroundColor: AppTheme.surface3,
                          valueColor: const AlwaysStoppedAnimation<Color>(AppTheme.greenXl),
                          minHeight: 6,
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    Divider(color: AppTheme.border, height: 1),
                    const SizedBox(height: 12),
                    _metaLine('Référence commande', '#${order.shortOrderNumber}'),
                    if (isDelivered) _metaLine('N° de facture', order.displayInvoiceNumber),
                    if (order.deliveredAt != null)
                      _metaLine('Réceptionnée le', _fmtDateTime(order.deliveredAt!)),
                    if (isOngoing && order.prepTimeMinutes != null)
                      _metaLine('Temps de préparation estimé', '~${order.prepTimeMinutes} min'),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // 2. Restaurant & Livraison
              _buildCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'RESTAURANT & LIVRAISON',
                      style: TextStyle(color: AppTheme.muted2, fontSize: 11.5, fontWeight: FontWeight.w700, letterSpacing: 0.8),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        const Icon(Icons.storefront_outlined, color: AppTheme.greenXl, size: 20),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            order.restaurantName.formattedRestaurantName,
                            style: const TextStyle(color: AppTheme.cream, fontSize: 16, fontWeight: FontWeight.w800),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          isClickAndCollect ? Icons.shopping_bag_outlined : Icons.location_on_outlined,
                          color: AppTheme.muted,
                          size: 18,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            isClickAndCollect ? 'À emporter (Click & Collect)' : address,
                            style: const TextStyle(color: AppTheme.cream, fontSize: 13.5, height: 1.4),
                          ),
                        ),
                      ],
                    ),
                    if ((order.driverName ?? '').trim().isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          const Icon(Icons.delivery_dining_outlined, color: AppTheme.greenXl, size: 18),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Livreur : ${order.driverName!}'
                              '${(order.driverPhone ?? '').trim().isNotEmpty ? ' • ${order.driverPhone}' : ''}',
                              style: const TextStyle(color: AppTheme.muted, fontSize: 13),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // 3. Articles commandés
              _buildCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'ARTICLES COMMANDÉS (${order.items.length})',
                      style: const TextStyle(color: AppTheme.muted2, fontSize: 11.5, fontWeight: FontWeight.w700, letterSpacing: 0.8),
                    ),
                    const SizedBox(height: 12),
                    if (order.items.isEmpty)
                      const Text('Aucun détail d\'article enregistré.', style: TextStyle(color: AppTheme.muted))
                    else
                      ...order.items.asMap().entries.map((entry) {
                        final idx = entry.key;
                        final item = entry.value;
                        final qty = (item['quantity'] as num?)?.toInt() ?? 1;
                        final name = (item['name'] ?? 'Article').toString();
                        final vatRate = (item['vatRate'] as num?)?.toDouble() ?? 2.1;
                        final unitTTC = (item['price'] as num?)?.toDouble() ??
                            (((item['priceHT'] as num?)?.toDouble() ?? 0.0) * (1 + vatRate / 100));
                        final lineTTC = unitTTC * qty;
                        final optionsText = _formatOptions(item['selectedOptions']);

                        return Column(
                          children: [
                            if (idx > 0) Divider(color: AppTheme.border, height: 18),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: AppTheme.surface3,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    '${qty}x',
                                    style: const TextStyle(color: AppTheme.greenXl, fontWeight: FontWeight.w800, fontSize: 13),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        name,
                                        style: const TextStyle(color: AppTheme.cream, fontSize: 14.5, fontWeight: FontWeight.w700),
                                      ),
                                      if (optionsText.isNotEmpty) ...[
                                        const SizedBox(height: 3),
                                        Text(
                                          optionsText,
                                          style: const TextStyle(color: AppTheme.muted, fontSize: 12.5),
                                        ),
                                      ],
                                      if (qty > 1) ...[
                                        const SizedBox(height: 2),
                                        Text(
                                          '${_fmtEur(unitTTC)} / unité',
                                          style: const TextStyle(color: AppTheme.muted2, fontSize: 11.5),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  _fmtEur(lineTTC),
                                  style: const TextStyle(color: AppTheme.cream, fontSize: 14.5, fontWeight: FontWeight.w700),
                                ),
                              ],
                            ),
                          ],
                        );
                      }),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // 4. Récapitulatif / Facture détaillée
              _buildCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isDelivered ? 'RÉCAPITULATIF DE FACTURE' : 'DÉTAIL DU PAIEMENT',
                      style: const TextStyle(color: AppTheme.muted2, fontSize: 11.5, fontWeight: FontWeight.w700, letterSpacing: 0.8),
                    ),
                    const SizedBox(height: 12),
                    _summaryRow('Sous-total articles TTC', _fmtEur(subtotalTTC)),
                    if (computedItemsTTC > 0) ...[
                      _summaryRow('  dont Total HT articles', _fmtEur(netItemsHT), muted: true),
                      _summaryRow('  dont TVA articles', _fmtEur(netItemsVat), muted: true),
                    ],
                    if (discount > 0)
                      _summaryRow(
                        'Remise${(order.promoCodeId ?? '').isNotEmpty ? ' (${order.promoCodeId})' : ''}',
                        '-${_fmtEur(discount)}',
                        accent: true,
                      ),
                    if (!isClickAndCollect)
                      _summaryRow(
                        'Frais de livraison',
                        (order.deliveryFee ?? 0) > 0 ? _fmtEur(order.deliveryFee!) : 'Offerts',
                      ),
                    if ((order.smallOrderFee ?? 0) > 0)
                      _summaryRow('Frais petite commande', _fmtEur(order.smallOrderFee!)),
                    if ((order.managementFee ?? 0) > 0)
                      _summaryRow('Frais de service', _fmtEur(order.managementFee!)),
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Divider(color: Colors.white24, height: 1),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          isDelivered ? 'TOTAL PAYÉ TTC' : 'TOTAL TTC',
                          style: const TextStyle(color: AppTheme.cream, fontSize: 15.5, fontWeight: FontWeight.w800),
                        ),
                        Text(
                          _fmtEur(order.totalAmount),
                          style: const TextStyle(color: AppTheme.greenXl, fontSize: 20, fontWeight: FontWeight.w900),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Règlement : ${order.paymentStatus == 'captured' || isDelivered ? 'Payé (Stripe)' : order.paymentStatus == 'cancelled' ? 'Annulé' : 'Pré-autorisé (Stripe)'}',
                      style: const TextStyle(color: AppTheme.muted2, fontSize: 12),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // 5. Notation & Avis client (commandes livrées)
              if (isDelivered) ...[
                _buildReviewCard(order, isClickAndCollect),
                const SizedBox(height: 14),
              ],

              // 6. Actions
              if (isDelivered) ...[
                OutlinedButton.icon(
                  onPressed: _sendingInvoice ? null : () => _resendInvoiceEmail(order),
                  icon: _sendingInvoice
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.greenXl),
                        )
                      : const Icon(Icons.receipt_long_outlined),
                  label: Text(_sendingInvoice ? 'Envoi en cours...' : 'Recevoir / Renvoyer la facture par e-mail'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.greenXl,
                    side: const BorderSide(color: AppTheme.greenXl),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (!isOngoing && order.items.isNotEmpty)
                ElevatedButton.icon(
                  onPressed: () => reorderItemsFromOrder(context, order),
                  icon: const Icon(Icons.replay, color: Colors.white),
                  label: const Text(
                    'Recommander ces articles',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.green,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildReviewCard(OrderModel order, bool isClickAndCollect) {
    final alreadyRated = order.clientRating != null && order.clientRating! >= 1;
    final hasDriver = !isClickAndCollect && order.hasAssignedDriver;

    Widget starRow(int value, ValueChanged<int>? onChanged) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: List.generate(5, (i) {
          final starNum = i + 1;
          final active = starNum <= value;
          return IconButton(
            onPressed: onChanged == null ? null : () => onChanged(starNum),
            icon: Icon(
              active ? Icons.star_rounded : Icons.star_outline_rounded,
              color: active ? AppTheme.gold : AppTheme.muted2,
              size: 30,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 2),
            constraints: const BoxConstraints(),
          );
        }),
      );
    }

    if (alreadyRated) {
      return _buildCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.check_circle, color: AppTheme.greenXl, size: 18),
                SizedBox(width: 8),
                Text(
                  'Avis enregistré — merci !',
                  style: TextStyle(color: AppTheme.greenXl, fontSize: 13, fontWeight: FontWeight.w800),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Repas / Restaurant', style: TextStyle(color: AppTheme.muted, fontSize: 13)),
                Text('${order.clientRating} / 5 ⭐', style: const TextStyle(color: AppTheme.cream, fontWeight: FontWeight.w700)),
              ],
            ),
            if (order.driverRating != null) ...[
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Livreur', style: TextStyle(color: AppTheme.muted, fontSize: 13)),
                  Text('${order.driverRating} / 5 ⭐', style: const TextStyle(color: AppTheme.cream, fontWeight: FontWeight.w700)),
                ],
              ),
            ],
            if ((order.reviewComment ?? '').trim().isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                '"${order.reviewComment!.trim()}"',
                style: const TextStyle(color: AppTheme.muted, fontSize: 12.5, fontStyle: FontStyle.italic),
              ),
            ],
          ],
        ),
      );
    }

    return _buildCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'NOTER MA COMMANDE',
            style: TextStyle(color: AppTheme.muted2, fontSize: 11.5, fontWeight: FontWeight.w700, letterSpacing: 0.8),
          ),
          const SizedBox(height: 10),
          const Text('Repas & Restaurant', style: TextStyle(color: AppTheme.cream, fontSize: 13.5, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          starRow(_selectedMealRating, (v) => setState(() => _selectedMealRating = v)),
          if (hasDriver) ...[
            const SizedBox(height: 10),
            Text(
              'Livreur${(order.driverName ?? '').trim().isNotEmpty ? ' (${order.driverName!.trim()})' : ''}',
              style: const TextStyle(color: AppTheme.cream, fontSize: 13.5, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            starRow(_selectedDriverRating, (v) => setState(() => _selectedDriverRating = v)),
          ],
          const SizedBox(height: 12),
          TextField(
            controller: _reviewCommentCtrl,
            maxLines: 2,
            maxLength: 500,
            style: const TextStyle(color: AppTheme.cream, fontSize: 13),
            decoration: InputDecoration(
              hintText: 'Votre commentaire (optionnel)',
              hintStyle: const TextStyle(color: AppTheme.muted2, fontSize: 12.5),
              filled: true,
              fillColor: AppTheme.surface3,
              counterStyle: const TextStyle(color: AppTheme.muted2, fontSize: 10.5),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: AppTheme.border),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: AppTheme.border),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: AppTheme.greenXl),
              ),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _submittingReview ? null : () => _submitReview(order, isClickAndCollect),
              icon: _submittingReview
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.star_rounded, color: Colors.white, size: 18),
              label: Text(
                _submittingReview ? 'Envoi...' : 'Envoyer mon avis',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.green,
                padding: const EdgeInsets.symmetric(vertical: 13),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCard({required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.border2),
      ),
      child: child,
    );
  }

  Widget _metaLine(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(color: AppTheme.muted2, fontSize: 13)),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(color: AppTheme.cream, fontSize: 13, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  Widget _summaryRow(String label, String value, {bool muted = false, bool accent = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              color: accent ? AppTheme.greenXl : (muted ? AppTheme.muted2 : AppTheme.muted),
              fontSize: muted ? 12.5 : 13.5,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              color: accent ? AppTheme.greenXl : (muted ? AppTheme.muted2 : AppTheme.cream),
              fontSize: muted ? 12.5 : 14,
              fontWeight: muted ? FontWeight.normal : FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
