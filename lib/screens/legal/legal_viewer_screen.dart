import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:openfood_models/openfood_models.dart';
import '../../core/theme.dart';

class LegalViewerScreen extends StatelessWidget {
  final int initialTabIndex;
  final LegalDocumentsConfig? overrideConfig;

  const LegalViewerScreen({
    super.key,
    this.initialTabIndex = 0,
    this.overrideConfig,
  });

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      initialIndex: initialTabIndex.clamp(0, 3),
      child: Scaffold(
        backgroundColor: AppTheme.bg,
        appBar: AppBar(
          backgroundColor: AppTheme.surface,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_ios_new_rounded, color: AppTheme.cream, size: 20),
            onPressed: () => Navigator.pop(context),
          ),
          title: const Text(
            "Informations Légales & CGU",
            style: TextStyle(
              fontFamily: 'Plus Jakarta Sans',
              fontWeight: FontWeight.w700,
              fontSize: 17,
              color: AppTheme.cream,
            ),
          ),
          bottom: const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            indicatorColor: AppTheme.greenXl,
            indicatorWeight: 3,
            labelColor: AppTheme.greenXl,
            unselectedLabelColor: AppTheme.muted2,
            labelStyle: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
            unselectedLabelStyle: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
            tabs: [
              Tab(text: "CGU / CGV"),
              Tab(text: "Remboursements"),
              Tab(text: "Abonnements Win"),
              Tab(text: "Mentions & RGPD"),
            ],
          ),
        ),
        body: overrideConfig != null
            ? _buildTabs(overrideConfig!)
            : StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                stream: FirebaseFirestore.instance
                    .collection('settings')
                    .doc(LegalDocumentsConfig.firestoreDocId)
                    .snapshots(),
                builder: (context, snapshot) {
                  final config = snapshot.hasData
                      ? LegalDocumentsConfig.fromJson(snapshot.data!.data())
                      : LegalDocumentsConfig.defaults;
                  return _buildTabs(config);
                },
              ),
      ),
    );
  }

  Widget _buildTabs(LegalDocumentsConfig config) {
    final String? versionSubtitle = _buildVersionSubtitle(config);
    return TabBarView(
      children: [
        _SectionsTab(
          headerTitle: config.cguHeaderTitle,
          headerIcon: Icons.gavel_rounded,
          headerSubtitle: versionSubtitle,
          sections: config.cguSections,
        ),
        _SectionsTab(
          headerTitle: config.refundHeaderTitle,
          headerIcon: Icons.assignment_return_rounded,
          sections: config.refundSections,
        ),
        _AbonnementsTab(
          headerTitle: config.subscriptionsHeaderTitle,
          plans: config.subscriptionPlans,
          note: config.subscriptionsNote,
        ),
        _SectionsTab(
          headerTitle: config.mentionsHeaderTitle,
          headerIcon: Icons.security_rounded,
          sections: config.mentionsSections,
          footer: _buildCookingDataCard(),
        ),
      ],
    );
  }

  static String? _buildVersionSubtitle(LegalDocumentsConfig config) {
    final version = config.version.trim();
    final updated = config.updatedAt;
    if (updated == null && version.isEmpty) return null;
    if (updated == null) return 'Version $version';
    String two(int n) => n.toString().padLeft(2, '0');
    final dateStr = '${two(updated.day)}/${two(updated.month)}/${updated.year}';
    if (version.isEmpty) return 'Mis à jour le $dateStr';
    return 'Version $version • Mis à jour le $dateStr';
  }
}

class _SectionsTab extends StatelessWidget {
  final String headerTitle;
  final IconData headerIcon;
  final String? headerSubtitle;
  final List<LegalSectionItem> sections;
  final Widget? footer;

  const _SectionsTab({
    required this.headerTitle,
    required this.headerIcon,
    this.headerSubtitle,
    required this.sections,
    this.footer,
  });

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (headerTitle.trim().isNotEmpty) ...[
            _buildHeaderBadge(
              headerTitle,
              headerIcon,
              subtitle: headerSubtitle,
            ),
            const SizedBox(height: 16),
          ],
          for (int i = 0; i < sections.length; i++) ...[
            _buildSectionCard(
              title: sections[i].title,
              content: sections[i].content,
              isWarning: sections[i].isWarning,
            ),
            if (i < sections.length - 1) const SizedBox(height: 14),
          ],
          if (footer != null) ...[
            if (sections.isNotEmpty) const SizedBox(height: 14),
            footer!,
          ],
          const SizedBox(height: 40),
        ],
      ),
    );
  }
}

class _AbonnementsTab extends StatelessWidget {
  final String headerTitle;
  final List<LegalSubscriptionPlanItem> plans;
  final String note;

  const _AbonnementsTab({
    required this.headerTitle,
    required this.plans,
    this.note = '',
  });

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (headerTitle.trim().isNotEmpty) ...[
            _buildHeaderBadge(headerTitle, Icons.workspace_premium_rounded),
            const SizedBox(height: 16),
          ],
          for (int i = 0; i < plans.length; i++) ...[
            _buildPlanCard(
              title: plans[i].title,
              price: plans[i].price,
              periodLabel: plans[i].periodLabel,
              color: Color(
                ProductBadgeHelper.parseHexColorInt(
                  plans[i].accentColorHex,
                  fallback: 0xFFF59E0B,
                ),
              ),
              features: plans[i].features,
              isPopular: plans[i].isPopular,
            ),
            if (i < plans.length - 1) const SizedBox(height: 14),
          ],
          if (note.trim().isNotEmpty) ...[
            if (plans.isNotEmpty) const SizedBox(height: 14),
            _buildSectionCard(
              title: "Informations complémentaires",
              content: note.trim(),
            ),
          ],
          const SizedBox(height: 40),
        ],
      ),
    );
  }
}

Widget _buildCookingDataCard() {
  return Container(
    width: double.infinity,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: AppTheme.surface,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: AppTheme.gold.withValues(alpha: 0.35)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: AppTheme.gold.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.rocket_launch_rounded, color: AppTheme.gold, size: 18),
            ),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                "Conception & Ingénierie Logicielle",
                style: TextStyle(
                  fontFamily: 'Plus Jakarta Sans',
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                  color: AppTheme.gold,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        const Text(
          "Application et plateformes conçues et développées par :",
          style: TextStyle(color: AppTheme.muted2, fontSize: 12),
        ),
        const SizedBox(height: 6),
        const Text(
          "Cooking Data (EIRL)",
          style: TextStyle(
            fontFamily: 'Plus Jakarta Sans',
            color: AppTheme.cream,
            fontWeight: FontWeight.w800,
            fontSize: 15,
          ),
        ),
        const Text(
          "« Créateur de solutions informatiques sur-mesure à votre écoute »",
          style: TextStyle(
            color: AppTheme.gold,
            fontStyle: FontStyle.italic,
            fontSize: 11.5,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          "📍 Le Lamentin (97232) • Martinique 🇲🇶\n✉️ contact@cookingdata.fr\n🌐 cookingdata.fr",
          style: TextStyle(
            color: AppTheme.cream,
            fontSize: 12,
            height: 1.5,
          ),
        ),
      ],
    ),
  );
}

// -------------------------------------------------------------
// HELPERS & WIDGETS DE DESIGN
// -------------------------------------------------------------
Widget _buildHeaderBadge(String title, IconData icon, {String? subtitle}) {
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    decoration: BoxDecoration(
      color: AppTheme.surface,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: AppTheme.border2),
    ),
    child: Row(
      children: [
        Icon(icon, color: AppTheme.greenXl, size: 20),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontFamily: 'Plus Jakarta Sans',
                  color: AppTheme.cream,
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
              if (subtitle != null && subtitle.trim().isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: const TextStyle(
                    color: AppTheme.muted,
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    ),
  );
}

Widget _buildSectionCard({
  required String title,
  required String content,
  bool isWarning = false,
}) {
  return Container(
    width: double.infinity,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: isWarning ? AppTheme.red.withValues(alpha: 0.10) : AppTheme.surface,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(
        color: isWarning ? AppTheme.redL.withValues(alpha: 0.40) : AppTheme.border,
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontFamily: 'Plus Jakarta Sans',
            fontWeight: FontWeight.w700,
            fontSize: 14,
            color: isWarning ? AppTheme.redL : AppTheme.greenXl,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          content,
          style: const TextStyle(
            color: AppTheme.cream,
            fontSize: 12.5,
            height: 1.5,
          ),
        ),
      ],
    ),
  );
}

Widget _buildPlanCard({
  required String title,
  required String price,
  String periodLabel = '/mois',
  required Color color,
  required List<String> features,
  bool isPopular = false,
}) {
  return Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: AppTheme.surface,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(
        color: isPopular ? color.withValues(alpha: 0.6) : AppTheme.border,
        width: isPopular ? 1.5 : 1.0,
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Text(
                title,
                style: TextStyle(
                  fontFamily: 'Plus Jakarta Sans',
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                  color: color,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  price,
                  style: const TextStyle(
                    fontFamily: 'Plus Jakarta Sans',
                    fontWeight: FontWeight.w800,
                    fontSize: 18,
                    color: AppTheme.cream,
                  ),
                ),
                Text(
                  " $periodLabel",
                  style: const TextStyle(color: AppTheme.muted, fontSize: 11),
                ),
              ],
            ),
          ],
        ),
        const Divider(color: AppTheme.surface3, height: 20),
        ...features.map((feat) => Padding(
              padding: const EdgeInsets.only(bottom: 6.0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.check_circle_rounded, color: AppTheme.greenXl, size: 16),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      feat,
                      style: const TextStyle(color: AppTheme.cream, fontSize: 12, height: 1.3),
                    ),
                  ),
                ],
              ),
            )),
      ],
    ),
  );
}
