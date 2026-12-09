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
                    return ParentCategoryMatchHelper.matchesProductCategory(
                      prodCat,
                      parent: parentCategory,
                      fallbackCategoryName: category,
                      allDishCategories: dishCategories,
                    );
                  }).toList();

                  if (docs.isEmpty) {
                    return Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.restaurant, color: AppTheme.muted, size: 40),
                          const SizedBox(height: 16),
                          Text(
                            "Aucun plat trouvé !",
                            style: AppTheme.titleStyle.copyWith(color: AppTheme.muted, fontSize: 16),
                          ),
                        ],
                      ),
                    );
                  }

                  return GridView.builder(
                    padding: const EdgeInsets.all(20),
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      crossAxisSpacing: 16,
                      mainAxisSpacing: 16,
                      childAspectRatio: 0.82,
                    ),
                    itemCount: docs.length,
                    itemBuilder: (context, index) {
                      final doc = docs[index];
                      final data = Map<String, dynamic>.from(doc.data() as Map);
                      data['id'] = doc.id;
                      final rId = (data['restaurantId'] ?? '').toString();
                      if (data['restaurantName'] == null ||
                          data['restaurantName'].toString().trim().isEmpty ||
                          RestaurantHelper.isRawId(data['restaurantName'].toString())) {
                        data['restaurantName'] = RestaurantHelper.cleanRestaurantName(rId);
                      }
                      final product = ProductModel.fromJson(data);
                      final displayResto = RestaurantHelper.cleanRestaurantName(product.restaurantName ?? rId);
                      final priceTTC = product.priceHT * (1 + product.vatRate / 100);

                      return GestureDetector(
                        onTap: product.isAvailable
                            ? () {
                                PersoModal.show(
                                  context,
                                  product: product,
                                  emoji: "",
                                );
                              }
                            : () {},
                        child: DishCard(
                          title: product.name,
                          restaurant: displayResto,
                          price: priceTTC,
                          emoji: "",
                          badgeText: product.badgeText.isNotEmpty ? product.badgeText : "NOUVEAU",
                          isAvailable: product.isAvailable,
                          imageGradient: const [Color(0xFF080D14), Color(0xFF141E30)],
                          imageUrl: product.image,
                          onAdd: product.isAvailable
                              ? () => PersoModal.show(context, product: product, emoji: "")
                              : null,
                        ),
                      ).animate().fade(duration: 400.ms, delay: (index * 50).ms).slideY(begin: 0.1, curve: Curves.easeOutQuad);
                    },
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
