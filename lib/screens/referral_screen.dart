import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:openfood_models/openfood_models.dart';
import 'package:provider/provider.dart';
import '../core/theme.dart';
import '../providers/cart_provider.dart';
import '../services/promo_service.dart';
import '../services/referral_service.dart';
import '../utils/ui_feedback.dart';

class ReferralScreen extends StatefulWidget {
  final ReferralUserSummary? overrideSummary;

  const ReferralScreen({super.key, this.overrideSummary});

  @override
  State<ReferralScreen> createState() => _ReferralScreenState();
}

class _ReferralScreenState extends State<ReferralScreen> {
  final _applyCodeCtrl = TextEditingController();
  ReferralUserSummary? _summary;
  bool _isLoading = true;
  bool _isApplyingCode = false;
  String? _applyingVoucherCode;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    if (widget.overrideSummary != null) {
      _summary = widget.overrideSummary;
      _isLoading = false;
    } else {
      _loadSummary();
    }
  }

  @override
  void dispose() {
    _applyCodeCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadSummary() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final summary = await ReferralService.getMySummary();
      if (!mounted) return;
      setState(() {
        _summary = summary;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString().replaceFirst('Exception: ', '').trim();
        _isLoading = false;
      });
    }
  }

  Future<void> _copyText(String text, String label) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    UiFeedback.showSuccess(context, label);
  }

  Future<void> _submitReferralCode() async {
    final code = _applyCodeCtrl.text.trim();
    if (code.isEmpty) {
      UiFeedback.showWarning(context, 'Saisissez un code de parrainage.');
      return;
    }
    setState(() => _isApplyingCode = true);
    try {
      final msg = await ReferralService.applyReferralCode(code);
      if (!mounted) return;
      _applyCodeCtrl.clear();
      UiFeedback.showSuccess(context, msg);
      await _loadSummary();
    } catch (e) {
      if (!mounted) return;
      UiFeedback.showError(
        context,
        e.toString().replaceFirst('Exception: ', '').trim(),
      );
    } finally {
      if (mounted) setState(() => _isApplyingCode = false);
    }
  }

  Future<void> _applyVoucherToCart(ReferralVoucherItem voucher) async {
    setState(() => _applyingVoucherCode = voucher.code);
    try {
      final cart = Provider.of<CartProvider>(context, listen: false);
      final promo = await PromoService().validateAndGetPromo(
        voucher.code,
        cartRestaurantId: cart.restaurantName.isNotEmpty ? cart.restaurantName : null,
      );
      if (promo == null) {
        throw Exception('Bon introuvable.');
      }
      cart.applyPromotion(promo);
      if (!mounted) return;
      UiFeedback.showSuccess(
        context,
        'Bon ${voucher.code} (-${ReferralConfigModel.formatAmountFr(voucher.value)}) appliqué à votre panier !',
      );
    } catch (e) {
      if (!mounted) return;
      UiFeedback.showError(
        context,
        e.toString().replaceFirst('Exception: ', '').trim(),
      );
    } finally {
      if (mounted) setState(() => _applyingVoucherCode = null);
    }
  }

  String _formatDate(DateTime dt) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(dt.day)}/${two(dt.month)}/${dt.year}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.bg,
      appBar: AppBar(
        backgroundColor: AppTheme.surface,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: AppTheme.cream, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Parrainage',
          style: TextStyle(
            fontFamily: 'Plus Jakarta Sans',
            fontWeight: FontWeight.w700,
            fontSize: 18,
            color: AppTheme.cream,
          ),
        ),
        actions: [
          if (widget.overrideSummary == null)
            IconButton(
              icon: const Icon(Icons.refresh_rounded, color: AppTheme.cream),
              onPressed: _isLoading ? null : _loadSummary,
            ),
        ],
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(color: AppTheme.greenXl),
      );
    }

    if (_errorMessage != null && _summary == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline_rounded, color: AppTheme.redL, size: 44),
              const SizedBox(height: 12),
              Text(
                _errorMessage!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppTheme.cream, fontSize: 14),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: _loadSummary,
                style: ElevatedButton.styleFrom(backgroundColor: AppTheme.green),
                icon: const Icon(Icons.refresh, color: Colors.white),
                label: const Text('Réessayer', style: TextStyle(color: Colors.white)),
              ),
            ],
          ),
        ),
      );
    }

    final summary = _summary!;
    final cfg = summary.config;

    return RefreshIndicator(
      color: AppTheme.greenXl,
      backgroundColor: AppTheme.surface,
      onRefresh: widget.overrideSummary != null ? () async {} : _loadSummary,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          _buildHeroCard(cfg),
          const SizedBox(height: 16),
          _buildMyCodeCard(summary),
          if (summary.myReferralAsReferee == null && cfg.isEnabled) ...[
            const SizedBox(height: 16),
            _buildApplyCodeCard(),
          ] else if (summary.myReferralAsReferee != null) ...[
            const SizedBox(height: 16),
            _buildMySponsorBanner(summary.myReferralAsReferee!),
          ],
          const SizedBox(height: 24),
          _buildVouchersSection(summary),
          const SizedBox(height: 24),
          _buildRefereesSection(summary),
          const SizedBox(height: 36),
        ],
      ),
    );
  }

  Widget _buildHeroCard(ReferralConfigModel cfg) {
    final minStr = ReferralConfigModel.formatAmountFr(cfg.minPurchaseAmount);
    final rewardStr = ReferralConfigModel.formatAmountFr(cfg.rewardVoucherAmount);
    final refereeStr = ReferralConfigModel.formatAmountFr(cfg.refereeRewardAmount);

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: cfg.isEnabled
              ? const [Color(0xFF145C26), Color(0xFF0E2914)]
              : const [Color(0xFF2B2B2B), Color(0xFF1A1A1A)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: cfg.isEnabled
              ? AppTheme.greenXl.withValues(alpha: 0.45)
              : AppTheme.border2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: (cfg.isEnabled ? AppTheme.gold : AppTheme.muted)
                      .withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.card_giftcard_rounded,
                  color: cfg.isEnabled ? AppTheme.gold : AppTheme.muted,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  cfg.isEnabled
                      ? 'Gagnez $rewardStr par ami parrainé !'
                      : 'Programme en pause',
                  style: const TextStyle(
                    fontFamily: 'Bricolage Grotesque',
                    color: AppTheme.cream,
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            cfg.isEnabled
                ? 'Partagez votre code à vos proches. Dès que votre filleul réalise son premier achat d\'au moins $minStr, vous recevez un bon de $rewardStr'
                    '${cfg.refereeRewardAmount > 0 ? " (et votre filleul reçoit $refereeStr)" : ""} !'
                : 'Le programme de parrainage est temporairement suspendu. Vos bons déjà obtenus restent utilisables.',
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 13,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMyCodeCard(ReferralUserSummary summary) {
    final code = summary.referralCode;
    final cfg = summary.config;
    final rewardStr = ReferralConfigModel.formatAmountFr(cfg.rewardVoucherAmount);
    final minStr = ReferralConfigModel.formatAmountFr(cfg.minPurchaseAmount);
    final inviteMsg =
        'Rejoins OpenFood avec mon code de parrainage $code ! Commande dès $minStr pour valider mon parrainage (bon de $rewardStr). Télécharge l\'app : https://openfood.fr';

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.border2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Mon code de parrainage',
            style: TextStyle(color: AppTheme.muted, fontSize: 12, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
            decoration: BoxDecoration(
              color: AppTheme.bg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppTheme.greenXl.withValues(alpha: 0.45)),
            ),
            child: SelectableText(
              code.isNotEmpty ? code : '---',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 22,
                fontWeight: FontWeight.w800,
                letterSpacing: 2,
                color: AppTheme.greenXl,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: code.isEmpty
                      ? null
                      : () => _copyText(code, 'Code de parrainage copié !'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.green,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  icon: const Icon(Icons.copy_rounded, size: 17),
                  label: const Text('Copier le code', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: code.isEmpty
                      ? null
                      : () => _copyText(inviteMsg, 'Message d\'invitation copié !'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.gold,
                    side: const BorderSide(color: AppTheme.gold),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  icon: const Icon(Icons.share_rounded, size: 17),
                  label: const Text('Inviter', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildApplyCodeCard() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.border2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Vous avez un code parrain ?',
            style: TextStyle(color: AppTheme.cream, fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          const Text(
            'Valable uniquement avant votre première commande.',
            style: TextStyle(color: AppTheme.muted, fontSize: 12),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _applyCodeCtrl,
                  textCapitalization: TextCapitalization.characters,
                  style: const TextStyle(color: AppTheme.cream, fontWeight: FontWeight.w600),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: 'Ex : OF-MAR4K9',
                    hintStyle: const TextStyle(color: AppTheme.muted),
                    filled: true,
                    fillColor: AppTheme.bg,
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
                      borderSide: const BorderSide(color: AppTheme.greenXl, width: 1.5),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              ElevatedButton(
                onPressed: _isApplyingCode ? null : _submitReferralCode,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.greenXl,
                  foregroundColor: AppTheme.bg,
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: _isApplyingCode
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.bg),
                      )
                    : const Text('Valider', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMySponsorBanner(ReferralRecordModel record) {
    final minStr = ReferralConfigModel.formatAmountFr(record.minPurchaseAmount);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: (record.isRewarded ? AppTheme.green : AppTheme.gold)
            .withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: (record.isRewarded ? AppTheme.greenXl : AppTheme.gold)
              .withValues(alpha: 0.45),
        ),
      ),
      child: Row(
        children: [
          Icon(
            record.isRewarded ? Icons.verified_rounded : Icons.hourglass_bottom_rounded,
            color: record.isRewarded ? AppTheme.greenXl : AppTheme.gold,
            size: 22,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              record.isRewarded
                  ? 'Parrainage validé avec le code ${record.referralCode} ! Merci d\'avoir rejoint OpenFood.'
                  : 'Parrainé avec ${record.referralCode}. Passez une commande d\'au moins $minStr pour valider le parrainage !',
              style: const TextStyle(color: AppTheme.cream, fontSize: 12.5, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVouchersSection(ReferralUserSummary summary) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'MES BONS DE PARRAINAGE (${summary.usableVoucherCount} disponible${summary.usableVoucherCount > 1 ? 's' : ''})',
          style: const TextStyle(
            color: AppTheme.muted,
            fontSize: 11,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.1,
          ),
        ),
        const SizedBox(height: 10),
        if (summary.myVouchers.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppTheme.border),
            ),
            child: const Text(
              'Aucun bon gagné pour l\'instant. Invitez un ami pour débloquer votre première récompense !',
              style: TextStyle(color: AppTheme.muted, fontSize: 13),
            ),
          )
        else
          ...summary.myVouchers.map((v) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _buildVoucherCard(v),
              )),
      ],
    );
  }

  Widget _buildVoucherCard(ReferralVoucherItem v) {
    final statusLabel = v.isUsed
        ? 'Utilisé'
        : (v.isExpired ? 'Expiré' : (v.isUsable ? 'Disponible' : 'Inactif'));
    final statusColor = v.isUsable ? AppTheme.greenXl : AppTheme.muted;
    final isApplying = _applyingVoucherCode == v.code;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: v.isUsable ? AppTheme.greenXl.withValues(alpha: 0.45) : AppTheme.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '-${ReferralConfigModel.formatAmountFr(v.value)}',
                style: TextStyle(
                  fontFamily: 'Bricolage Grotesque',
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: v.isUsable ? AppTheme.greenXl : AppTheme.muted,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      v.code,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        color: AppTheme.cream,
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                      ),
                    ),
                    if (v.expirationDate != null)
                      Text(
                        'Valable jusqu\'au ${_formatDate(v.expirationDate!)}',
                        style: const TextStyle(color: AppTheme.muted, fontSize: 11),
                      ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  statusLabel,
                  style: TextStyle(color: statusColor, fontSize: 10.5, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          if (v.isUsable) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _copyText(v.code, 'Code ${v.code} copié !'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.cream,
                      side: BorderSide(color: AppTheme.border2),
                      padding: const EdgeInsets.symmetric(vertical: 8),
                    ),
                    icon: const Icon(Icons.copy_rounded, size: 15),
                    label: const Text('Copier', style: TextStyle(fontSize: 12)),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: isApplying ? null : () => _applyVoucherToCart(v),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.green,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 8),
                    ),
                    icon: isApplying
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.shopping_bag_outlined, size: 15),
                    label: const Text('Appliquer au panier', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildRefereesSection(ReferralUserSummary summary) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'MES FILLEULS (${summary.myReferralsAsReferrer.length})',
          style: const TextStyle(
            color: AppTheme.muted,
            fontSize: 11,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.1,
          ),
        ),
        const SizedBox(height: 10),
        if (summary.myReferralsAsReferrer.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppTheme.border),
            ),
            child: const Text(
              'Vous n\'avez pas encore de filleul.',
              style: TextStyle(color: AppTheme.muted, fontSize: 13),
            ),
          )
        else
          ...summary.myReferralsAsReferrer.map((r) {
            final label = r.refereeName.isNotEmpty
                ? r.refereeName
                : (r.refereeEmail.isNotEmpty ? r.refereeEmail : 'Nouveau client');
            final subtitle = r.isRewarded
                ? 'Validé • +${ReferralConfigModel.formatAmountFr(r.rewardVoucherAmount)}'
                : 'En attente d\'un achat ≥ ${ReferralConfigModel.formatAmountFr(r.minPurchaseAmount)}';
            final color = r.isRewarded ? AppTheme.greenXl : AppTheme.gold;

            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: AppTheme.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppTheme.border),
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 18,
                    backgroundColor: color.withValues(alpha: 0.16),
                    child: Icon(
                      r.isRewarded ? Icons.check_circle_rounded : Icons.hourglass_top_rounded,
                      color: color,
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          style: const TextStyle(color: AppTheme.cream, fontWeight: FontWeight.w700, fontSize: 13.5),
                        ),
                        Text(
                          subtitle,
                          style: TextStyle(color: color, fontSize: 11.5, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                  if (r.createdAt != null)
                    Text(
                      _formatDate(r.createdAt!),
                      style: const TextStyle(color: AppTheme.muted, fontSize: 11),
                    ),
                ],
              ),
            );
          }),
      ],
    );
  }
}
