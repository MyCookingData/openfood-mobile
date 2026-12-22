import 'package:flutter/material.dart';
import 'package:openfood_models/openfood_models.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../core/theme.dart';
import '../services/database_service.dart';
import '../widgets/dish_card.dart';
import '../widgets/perso_modal.dart';
import 'search_modal.dart';
import '../utils/restaurant_helper.dart';

class ExplorerScreen extends StatelessWidget {
  final String category;
  final AppParentCategory? parentCategory;

  const ExplorerScreen({
    super.key,
    required this.category,
    this.parentCategory,
  });

  @override
  Widget build(BuildContext context) {
    final bool isAllMode = category == "Tout" && parentCategory == null;

    return Scaffold(
      backgroundColor: AppTheme.bg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          isAllMode ? "Explorer" : (parentCategory?.name ?? category),
          style: AppTheme.titleStyle.copyWith(fontSize: 18),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.search, color: Colors.white),
            onPressed: () => SearchModal.show(context),
          ),
        ],
      ),
      body: StreamBuilder<Set<String>>(
        stream: DatabaseService().getVisibleRestaurantKeys(),
        builder: (context, visibleSnap) {
          if (!visibleSnap.hasData) {
            return const Center(child: CircularProgressIndicator(color: AppTheme.greenXl));
          }
          final visibleKeys = visibleSnap.data!;

          return StreamBuilder<QuerySnapshot>(
            stream: isAllMode
                ? null
                : FirebaseFirestore.instance.collection('categories').snapshots(),
            builder: (context, catSnap) {
              if (!isAllMode && !catSnap.hasData && catSnap.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator(color: AppTheme.greenXl));
              }

              final List<CategoryModel> dishCategories = (catSnap.data?.docs ?? const [])
                  .map((d) {
                    final m = Map<String, dynamic>.from(d.data() as Map);
                    m['id'] = d.id;
                    return CategoryModel.fromJson(m);
                  })
                  .toList();

              return StreamBuilder<QuerySnapshot>(
                stream: FirebaseFirestore.instance.collection('products').snapshots(),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Center(child: CircularProgressIndicator(color: AppTheme.greenXl));
                  }

                  if (snapshot.hasError) {
                    return const Center(
                      child: Text("Erreur de chargement", style: TextStyle(color: AppTheme.redL)),
                    );
                  }

                  final docs = (snapshot.data?.docs ?? []).where((doc) {
                    final data = doc.data() as Map<String, dynamic>;
                    if (!DatabaseService.isProductFromVisibleRestaurant(data, visibleKeys)) {
                      return false;
                    }
                    if (isAllMode) return true;
                    final prodCat = (data['category'] ?? '').toString();
                    final prodCatId = (data['categoryId'] ?? '').toString();
                    return ParentCategoryMatchHelper.matchesProductCategories(
                      [prodCat, prodCatId],
                      parent: parentCategory,
                      fallbackCategoryName: category,
                      allDishCategories: dishCategories,
                    );
                  }).toList();

                  docs.sort((a, b) {
                    final da = a.data() as Map<String, dynamic>;
                    final db = b.data() as Map<String, dynamic>;
                    final bool availA = da['isAvailable'] != false;
                    final bool availB = db['isAvailable'] != false;
                    if (availA != availB) return availA ? -1 : 1;
                    final String restoA = (da['restaurantName'] ?? da['restaurantId'] ?? '').toString().toLowerCase();
                    final String restoB = (db['restaurantName'] ?? db['restaurantId'] ?? '').toString().toLowerCase();
                    final int cmpResto = restoA.compareTo(restoB);
                    if (cmpResto != 0) return cmpResto;
                    return (da['name'] ?? '').toString().toLowerCase().compareTo(
                          (db['name'] ?? '').toString().toLowerCase(),
                        );
                  });

                  if (docs.isEmpty) {
                    return Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.restaurant, color: AppTheme.muted, size: 40),
                          const SizedBox(height: 16),
                          Text(
                            "Aucun plat trouvé dans cette catégorie.",
                            style: AppTheme.titleStyle.copyWith(color: AppTheme.muted, fontSize: 16),
                          ),
                        ],
                      ),
                    );
                  }

                  final rawProducts = docs.map((doc) {
                    final data = Map<String, dynamic>.from(doc.data() as Map);
                    data['id'] = doc.id;
                    final rId = (data['restaurantId'] ?? '').toString();
                    if (data['restaurantName'] == null ||
                        data['restaurantName'].toString().trim().isEmpty ||
                        RestaurantHelper.isRawId(data['restaurantName'].toString())) {
                      data['restaurantName'] = RestaurantHelper.cleanRestaurantName(rId);
                    }
                    return ProductModel.fromJson(data);
                  }).toList();
                  final products = ProductBadgeHelper.deduplicateProducts(rawProducts);

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
                        child: Text(
                          "${products.length} plat${products.length > 1 ? 's' : ''} disponible${products.length > 1 ? 's' : ''}",
                          style: const TextStyle(color: AppTheme.muted, fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                      ),
                      Expanded(
                        child: GridView.builder(
                          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            crossAxisSpacing: 14,
                            mainAxisSpacing: 14,
                            mainAxisExtent: 196,
                          ),
                          itemCount: products.length,
                          itemBuilder: (context, index) {
                            final product = products[index];
                            final rId = product.restaurantId;
                            final displayResto = RestaurantHelper.cleanRestaurantName(product.restaurantName ?? rId);
                            final menuTypes = RestaurantHelper.getMenuTypes(rId);
                            final priceTTC = ProductMenuHelper.resolveDisplayPriceTTC(product, menuTypes);

                            return GestureDetector(
                              onTap: product.isAvailable
                                  ? () {
                                      PersoModal.show(
                                        context,
                                        product: product,
                                        emoji: "",
                                        restaurantMenuTypes: menuTypes.isNotEmpty ? menuTypes : null,
                                      );
                                    }
                                  : () {},
                              child: DishCard(
                                width: double.infinity,
                                margin: EdgeInsets.zero,
                                title: product.name,
                                restaurant: displayResto,
                                price: priceTTC,
                                emoji: "",
                                badgeText: product.badgeText,
                                badgeColorHex: product.badgeColorHex,
                                badgeTextColorHex: product.badgeTextColorHex,
                                isAvailable: product.isAvailable,
                                imageGradient: const [Color(0xFF080D14), Color(0xFF141E30)],
                                imageUrl: product.image,
                                onAdd: product.isAvailable
                                    ? () => PersoModal.show(
                                          context,
                                          product: product,
                                          emoji: "",
                                          restaurantMenuTypes: menuTypes.isNotEmpty ? menuTypes : null,
                                        )
                                    : null,
                              ),
                            ).animate().fade(duration: 280.ms, delay: ((index % 6) * 35).ms).slideY(begin: 0.06, curve: Curves.easeOutQuad);
                          },
                        ),
                      ),
                    ],
                  );
                },
              );
            },
          );
        },
      ),
    );
  }
}
