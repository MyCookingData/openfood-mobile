import 'package:flutter/material.dart';
import 'package:openfood_models/openfood_models.dart';
import 'core/theme.dart';
import 'widgets/restaurant_card.dart';
import 'widgets/dish_card.dart';
import 'widgets/category_icon.dart';
import 'screens/resto/resto_screen.dart';
import 'package:provider/provider.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'screens/search_modal.dart';
import 'widgets/perso_modal.dart';
import 'services/analytics_service.dart';
import 'utils/restaurant_helper.dart';

import 'screens/profile_screen.dart';
import 'widgets/address_selector_modal.dart';
import 'screens/cart_screen.dart';
import 'services/database_service.dart';
import 'providers/cart_provider.dart';
import 'providers/location_provider.dart';
import 'package:latlong2/latlong.dart';

import 'screens/explorer_screen.dart';
import 'screens/filter_modal.dart';
import 'widgets/home_carousel_widget.dart';
import 'utils/app_clock_notifier.dart';
import 'utils/parent_category_icons.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  String _restaurantFilter = "Tout";
  final String userEmail = "contact@example.com"; // Mock de l'email client
  late final Stream<DocumentSnapshot<Map<String, dynamic>>> _parentCatsStream;
  late final Stream<Set<String>> _visibleKeysStream;
  late final Stream<QuerySnapshot> _productsStream;
  late final Stream<List<Map<String, dynamic>>> _restaurantsStream;

  @override
  void initState() {
    super.initState();
    _parentCatsStream = FirebaseFirestore.instance
        .collection('settings')
        .doc(AppParentCategoriesConfig.firestoreDocId)
        .snapshots();
    _visibleKeysStream = DatabaseService().getVisibleRestaurantKeys();
    _productsStream = FirebaseFirestore.instance
        .collection('products')
        .where('isFeatured', isEqualTo: true)
        .snapshots();
    _restaurantsStream = DatabaseService().getRestaurants().asBroadcastStream();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final loc = Provider.of<LocationProvider>(context, listen: false);
      if (loc.selectedAddress == null) {
        AddressSelectorModal.show(context);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final initialLetter = userEmail.isNotEmpty ? userEmail[0].toUpperCase() : "?";

    return Scaffold(
      backgroundColor: Colors
          .transparent, // Car le parent MainWrapper gère le fond / Scaffold global
      body: Stack(
        children: [
          // Effet glow arrière-plan (pseudo radial-gradient)
          Positioned(
            top: -80,
            right: -60,
            child: Container(
              width: 300,
              height: 300,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    const Color(0xFF1E8B3A).withValues(alpha: 0.09),
                    Colors.transparent
                  ],
                  stops: const [0.0, 0.7],
                ),
              ),
            ),
          ),
          SafeArea(
            bottom: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(
                  bottom:
                      150), // Pour ne pas cacher le contenu avec BottomBar+Jauge
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // --- Custom Header ---
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
                    child: Column(
                      children: [
                        // Top row: Brand Logo + Action Icons (Cart & Profile)
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Image.asset(
                              'assets/logo_openfood.png',
                              height: 36,
                              fit: BoxFit.contain,
                              filterQuality: FilterQuality.high,
                              errorBuilder: (context, error, stackTrace) => Image.asset(
                                'assets/logo_long.png',
                                height: 36,
                                fit: BoxFit.contain,
                                filterQuality: FilterQuality.high,
                              ),
                            ),
                            Row(
                              children: [
                                // ICÔNE BAG / PANIER
                                GestureDetector(
                                  onTap: () {
                                    Navigator.push(context, MaterialPageRoute(builder: (_) => const CartScreen()));
                                  },
                                  child: Container(
                                    width: 38,
                                    height: 38,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: AppTheme.surface,
                                      border: Border.all(color: AppTheme.border2),
                                    ),
                                    child: Stack(
                                      alignment: Alignment.center,
                                      clipBehavior: Clip.none,
                                      children: [
                                        const Icon(Icons.shopping_bag_outlined, color: AppTheme.cream, size: 20),
                                        Consumer<CartProvider>(
                                          builder: (context, cart, child) {
                                            if (cart.totalQuantity == 0) return const SizedBox.shrink();
                                            return Positioned(
                                              top: -4,
                                              right: -4,
                                              child: Container(
                                                padding: const EdgeInsets.all(4),
                                                decoration: const BoxDecoration(
                                                  color: AppTheme.greenXl,
                                                  shape: BoxShape.circle,
                                                ),
                                                child: Text(
                                                  "${cart.totalQuantity}",
                                                  style: const TextStyle(
                                                    color: AppTheme.bg,
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w900,
                                                  ),
                                                ),
                                              ),
                                            );
                                          },
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                GestureDetector(
                                  onTap: () {
                                    Navigator.push(context, MaterialPageRoute(builder: (_) => const ProfileScreen()));
                                  },
                                  child: Container(
                                    width: 38,
                                    height: 38,
                                    decoration: const BoxDecoration(
                                      shape: BoxShape.circle,
                                      gradient: LinearGradient(
                                        colors: [AppTheme.green, Color(0xFF145C26)],
                                        begin: Alignment.topLeft,
                                        end: Alignment.bottomRight,
                                      ),
                                    ),
                                    child: Center(
                                      child: Text(initialLetter,
                                          style: AppTheme.titleStyle.copyWith(
                                              fontSize: 16, color: Colors.white)),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        // Location bar
                        GestureDetector(
                          onTap: () {
                            AddressSelectorModal.show(context);
                          },
                          child: Consumer<LocationProvider>(
                            builder: (context, loc, child) {
                              if (loc.selectedAddress == null) {
                                return Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                  decoration: BoxDecoration(
                                    color: AppTheme.redL.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: AppTheme.redL.withValues(alpha: 0.3)),
                                  ),
                                  child: const Row(
                                    children: [
                                      Icon(Icons.warning_amber_rounded, color: AppTheme.redL, size: 18),
                                      SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          "Sélectionner une adresse de livraison",
                                          style: TextStyle(color: AppTheme.redL, fontSize: 13, fontWeight: FontWeight.bold),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      Icon(Icons.chevron_right, color: AppTheme.redL, size: 18),
                                    ],
                                  ),
                                );
                              }

                              return Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                decoration: BoxDecoration(
                                  color: AppTheme.surface,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: AppTheme.border2),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(Icons.location_on, color: AppTheme.greenXl, size: 16),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          const Text(
                                            "LIVRAISON À",
                                            style: TextStyle(color: AppTheme.muted, fontSize: 9, fontWeight: FontWeight.w700, letterSpacing: 0.8),
                                          ),
                                          Text(
                                            loc.selectedAddress!.label,
                                            style: const TextStyle(color: AppTheme.cream, fontSize: 13, fontWeight: FontWeight.bold),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ],
                                      ),
                                    ),
                                    const Icon(Icons.arrow_drop_down, color: AppTheme.greenL, size: 20),
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),

                  // --- Search Bar ---
                  Padding(
                    padding:
                        const EdgeInsets.only(left: 20, right: 20, bottom: 20),
                    child: Container(
                      decoration: BoxDecoration(
                        color: AppTheme.surface,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: AppTheme.border2),
                      ),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 11),
                      child: Row(
                        children: [
                          const Icon(Icons.search, color: AppTheme.muted, size: 18),
                          const SizedBox(width: 9),
                          Expanded(
                            child: GestureDetector(
                              onTap: () => SearchModal.show(context),
                              child: const Text(
                                "Plat, restaurant, cuisine...",
                                style: TextStyle(color: AppTheme.muted, fontSize: 14),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // --- Carousel ---
                  const HomeCarouselWidget(),
                  const SizedBox(height: 12),

                  // --- Explorer Section ---
                  Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 20, vertical: 0),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text("Explorer",
                            style: AppTheme.titleStyle.copyWith(fontSize: 18)),
                        JuicyWrapper(
                          onTap: () => FilterModal.show(context),
                          child: const Text("Filtrer ▾",
                              style: TextStyle(
                                  color: AppTheme.greenXl,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 95,
                    child: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                      stream: _parentCatsStream,
                      builder: (context, snapshot) {
                        final config = (snapshot.hasData && snapshot.data!.exists)
                            ? AppParentCategoriesConfig.fromJson(snapshot.data!.data())
                            : AppParentCategoriesConfig.defaults;
                        final parentCategories = config.activeItems;

                        return ListView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          physics: const BouncingScrollPhysics(),
                          children: [
                            JuicyWrapper(
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => const ExplorerScreen(category: "Tout"),
                                ),
                              ),
                              child: const CategoryIcon(
                                label: "Tout",
                                iconData: Icons.restaurant_menu,
                                isSelected: true,
                              ),
                            ),
                            ...parentCategories.map(
                              (parent) => JuicyWrapper(
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => ExplorerScreen(
                                      category: parent.name,
                                      parentCategory: parent,
                                    ),
                                  ),
                                ),
                                child: CategoryIcon(
                                  label: parent.name,
                                  iconData: appParentCategoryIcon(parent.iconKey),
                                ),
                              ),
                            ),
                          ].animate(interval: 50.ms).fade(duration: 300.ms).slideY(begin: 0.2, curve: Curves.easeOutQuad),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Chips / SubFilters
                  SizedBox(
                    height: 40,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      physics: const BouncingScrollPhysics(),
                      children: [
                        _buildFilterChip("Tout", _restaurantFilter == "Tout", () => setState(() => _restaurantFilter = "Tout")),
                        _buildFilterChip("Rapide", _restaurantFilter == "Rapide", () => setState(() => _restaurantFilter = "Rapide")),
                        _buildFilterChip("Créole", _restaurantFilter == "Créole", () => setState(() => _restaurantFilter = "Créole")),
                        _buildFilterChip("Asiatique", _restaurantFilter == "Asiatique", () => setState(() => _restaurantFilter = "Asiatique")),
                        _buildFilterChip("Fusion", _restaurantFilter == "Fusion", () => setState(() => _restaurantFilter = "Fusion")),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),

                  // --- À la une Section (100 % manuel) ---
                  StreamBuilder<Set<String>>(
                    stream: _visibleKeysStream,
                    builder: (context, visibleSnap) {
                      if (!visibleSnap.hasData) return const SizedBox.shrink();
                      final visibleKeys = visibleSnap.data!;
                      return StreamBuilder<QuerySnapshot>(
                        stream: _productsStream,
                        builder: (context, snapshot) {
                          if (!snapshot.hasData) return const SizedBox.shrink();
                          final rawFeatured = snapshot.data!.docs
                              .where((doc) => DatabaseService.isProductFromVisibleRestaurant(
                                    doc.data() as Map<String, dynamic>,
                                    visibleKeys,
                                  ))
                              .map((doc) {
                                final data = Map<String, dynamic>.from(doc.data() as Map);
                                data['id'] = doc.id;
                                final rId = (data['restaurantId'] ?? '').toString();
                                if (data['restaurantName'] == null ||
                                    data['restaurantName'].toString().trim().isEmpty ||
                                    RestaurantHelper.isRawId(data['restaurantName'].toString())) {
                                  data['restaurantName'] = RestaurantHelper.cleanRestaurantName(rId);
                                }
                                return ProductModel.fromJson(data);
                              })
                              .where((p) => p.isFeatured && p.isAvailable)
                              .toList();

                          final featuredProducts = ProductBadgeHelper.deduplicateProducts(rawFeatured);
                          featuredProducts.sort((a, b) {
                            final oa = a.featuredOrder ?? 999999;
                            final ob = b.featuredOrder ?? 999999;
                            if (oa != ob) return oa.compareTo(ob);
                            return a.name.toLowerCase().compareTo(b.name.toLowerCase());
                          });

                          if (featuredProducts.isEmpty) {
                            return const SizedBox.shrink();
                          }

                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 20),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text("À la une", style: AppTheme.titleStyle.copyWith(fontSize: 18)),
                                    JuicyWrapper(
                                      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ExplorerScreen(category: "Tout"))),
                                      child: const Text(
                                        "Voir plus →",
                                        style: TextStyle(
                                          color: AppTheme.greenXl,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 12),
                              SizedBox(
                                height: 195,
                                child: ListView(
                                  scrollDirection: Axis.horizontal,
                                  padding: const EdgeInsets.symmetric(horizontal: 20),
                                  physics: const BouncingScrollPhysics(),
                                  children: featuredProducts.map((product) {
                                    final rId = product.restaurantId;
                                    final displayRestoName = RestaurantHelper.cleanRestaurantName(product.restaurantName ?? rId);
                                    final menuTypes = RestaurantHelper.getMenuTypes(rId);
                                    final displayPriceTTC = ProductMenuHelper.resolveDisplayPriceTTC(product, menuTypes);

                                    return JuicyWrapper(
                                      onTap: product.isAvailable
                                          ? () => PersoModal.show(
                                                context,
                                                product: product,
                                                emoji: "",
                                                restaurantMenuTypes: menuTypes.isNotEmpty ? menuTypes : null,
                                              )
                                          : () {},
                                      child: DishCard(
                                        title: product.name,
                                        restaurant: displayRestoName,
                                        price: displayPriceTTC,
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
                                    ).animate().fade(duration: 400.ms, delay: (product.id.hashCode.abs() % 5 * 100).ms).slideX(begin: 0.1, curve: Curves.easeOutQuad);
                                  }).toList(),
                                ),
                              ),
                              const SizedBox(height: 26),
                            ],
                          );
                        },
                      );
                    },
                  ),

                  // --- Restaurants ---
                  Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 20, vertical: 0),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text("Restaurants",
                            style: AppTheme.titleStyle.copyWith(fontSize: 18)),
                        StreamBuilder<List<Map<String, dynamic>>>(
                          stream: _restaurantsStream,
                          builder: (context, snapshot) {
                            return ValueListenableBuilder<DateTime>(
                              valueListenable: AppClockNotifier.instance,
                              builder: (context, now, _) {
                                int openCount = 0;
                                if (snapshot.hasData) {
                                  var list = snapshot.data!;
                                  if (_restaurantFilter != "Tout") {
                                    list = list.where((r) => r['type'] == _restaurantFilter).toList();
                                  }
                                  openCount = list.where((r) {
                                    Map<String, dynamic>? oh;
                                    if (r['openingHours'] is Map) {
                                      oh = Map<String, dynamic>.from(r['openingHours'] as Map);
                                    }
                                    return OpeningHoursHelper.getStatus(
                                      oh,
                                      manualStatus: r['status']?.toString(),
                                      now: now,
                                    ).isOpen;
                                  }).length;
                                }
                                return Text(
                                  snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData
                                      ? "..."
                                      : "$openCount ouvert${openCount > 1 ? 's' : ''} près de toi",
                                  style: const TextStyle(
                                      color: AppTheme.muted,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500),
                                );
                              },
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: StreamBuilder<List<Map<String, dynamic>>>(
                      stream: _restaurantsStream,
                      builder: (context, snapshot) {
                        if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) {
                          return const Padding(
                            padding: EdgeInsets.all(40.0),
                            child: Center(child: CircularProgressIndicator(color: AppTheme.greenXl)),
                          );
                        }

                        if (snapshot.hasError) {
                          return const Padding(
                            padding: EdgeInsets.all(40.0),
                            child: Center(
                              child: Text(
                                "Erreur de chargement",
                                textAlign: TextAlign.center,
                                style: TextStyle(color: AppTheme.redL, fontSize: 14),
                              ),
                            ),
                          );
                        }

                        if (!snapshot.hasData || snapshot.data!.isEmpty) {
                          return const Padding(
                            padding: EdgeInsets.all(40.0),
                            child: Center(
                              child: Text(
                                "Recherche de restaurants dans le Nord Caraïbe...",
                                textAlign: TextAlign.center,
                                style: TextStyle(color: AppTheme.muted, fontSize: 14, height: 1.5),
                              ),
                            ),
                          );
                        }

                        var restaurants = List<Map<String, dynamic>>.from(snapshot.data!);

                        // Filtrage par type
                        if (_restaurantFilter != "Tout") {
                          restaurants = restaurants.where((r) => r['type'] == _restaurantFilter).toList();
                        }

                        final loc = Provider.of<LocationProvider>(context, listen: false);
                        final pricing = Provider.of<CartProvider>(context).pricing;

                        return ValueListenableBuilder<DateTime>(
                          valueListenable: AppClockNotifier.instance,
                          builder: (context, now, _) {
                            final sortedRestaurants = List<Map<String, dynamic>>.from(restaurants);
                            sortedRestaurants.sort((a, b) {
                              final openA = OpeningHoursHelper.getStatus(
                                a['openingHours'] is Map ? Map<String, dynamic>.from(a['openingHours'] as Map) : null,
                                manualStatus: a['status']?.toString(),
                                now: now,
                              ).isOpen;
                              final openB = OpeningHoursHelper.getStatus(
                                b['openingHours'] is Map ? Map<String, dynamic>.from(b['openingHours'] as Map) : null,
                                manualStatus: b['status']?.toString(),
                                now: now,
                              ).isOpen;
                              if (openA != openB) return openA ? -1 : 1;

                              final modelA = RestaurantModel.fromJson(a);
                              final modelB = RestaurantModel.fromJson(b);
                              final prioA = modelA.effectiveHighlightPriorityAt(now);
                              final prioB = modelB.effectiveHighlightPriorityAt(now);
                              if (prioA != prioB) return prioB.compareTo(prioA);

                              final featA = modelA.effectiveFeaturedInAppAt(now);
                              final featB = modelB.effectiveFeaturedInAppAt(now);
                              if (featA != featB) return featA ? -1 : 1;

                              return (a['name'] ?? '').toString().toLowerCase().compareTo(
                                    (b['name'] ?? '').toString().toLowerCase(),
                                  );
                            });

                            return Column(
                              children: sortedRestaurants.map((restoData) {
                                double distanceKm = 0.0;
                                double deliveryFeeNum = pricing.baseFee;
                                
                                if (loc.selectedAddress != null && restoData['lat'] != null && restoData['lng'] != null) {
                                  const distance = Distance();
                                  distanceKm = distance.as(
                                    LengthUnit.Kilometer,
                                    LatLng(loc.selectedAddress!.latitude, loc.selectedAddress!.longitude),
                                    LatLng((restoData['lat'] as num).toDouble(), (restoData['lng'] as num).toDouble())
                                  ).toDouble();
                                  
                                  deliveryFeeNum = pricing.calculateDeliveryFee(distanceKm);
                                } else if (pricing.surgeEnabled) {
                                  deliveryFeeNum = pricing.calculateDeliveryFee(0.0);
                                }
                                
                                bool isAvailable = deliveryFeeNum >= 0.0;
                                String deliveryStr = isAvailable ? "${deliveryFeeNum.toStringAsFixed(2).replaceAll('.', ',')}€" : "Indisponible";
                                String distStr = distanceKm > 0 ? "${distanceKm.toStringAsFixed(1)} km" : (restoData['zone'] ?? "À proximité");

                                final String restoImg = (restoData['imageUrl'] ?? restoData['image'] ?? restoData['coverImage'] ?? restoData['photoUrl'] ?? '').toString().trim();
                                final bool hasImage = restoImg.isNotEmpty;

                                Map<String, dynamic>? openingHours;
                                if (restoData['openingHours'] is Map) {
                                  openingHours = Map<String, dynamic>.from(restoData['openingHours'] as Map);
                                }
                                final openStatus = OpeningHoursHelper.getStatus(
                                  openingHours,
                                  manualStatus: restoData['status']?.toString(),
                                  now: now,
                                );

                                String cardStatus;
                                String cardStatusColor;
                                if (!isAvailable) {
                                  cardStatus = "Trop loin";
                                  cardStatusColor = 'orange';
                                } else if (openStatus.isOpen) {
                                  cardStatus = openStatus.detailStatus;
                                  cardStatusColor = 'green';
                                } else {
                                  cardStatus = openStatus.detailStatus;
                                  cardStatusColor = 'red';
                                }

                                final rawStartingPrice = restoData['startingPrice'] ?? restoData['minProductPrice'] ?? restoData['minPrice'];
                                double? startingPriceNum;
                                if (rawStartingPrice is num) {
                                  startingPriceNum = rawStartingPrice.toDouble();
                                } else if (rawStartingPrice is String) {
                                  final cleaned = rawStartingPrice.replaceAll('€', '').replaceAll(' ', '').replaceAll(',', '.').trim();
                                  startingPriceNum = double.tryParse(cleaned);
                                }

                                String priceInfoStr;
                                if (startingPriceNum != null && startingPriceNum > 0) {
                                  if (startingPriceNum % 1 == 0) {
                                    priceInfoStr = "${startingPriceNum.toInt()} €";
                                  } else {
                                    priceInfoStr = "${startingPriceNum.toStringAsFixed(2).replaceAll('.', ',')} €";
                                  }
                                } else {
                                  priceInfoStr = "10 €";
                                }

                                Widget card = RestaurantCard(
                                  name: restoData['name'] ?? 'Restaurant inconnu',
                                  emoji: hasImage ? "" : "🍽️",
                                  status: cardStatus,
                                  statusColor: cardStatusColor,
                                  tags: restoData['zone'] != null ? [restoData['zone']] : ["Gourmet"],
                                  deliveryFee: deliveryStr,
                                  deliveryTime: isAvailable ? "30 min" : "-",
                                  distance: distStr,
                                  priceInfo: priceInfoStr,
                                  imageUrl: hasImage ? restoImg : null,
                                  imageGradient: const [Color(0xFF071408), Color(0xFF0F2A16), Color(0xFF1A5030)],
                                );
                                
                                if (!isAvailable) {
                                  card = Opacity(opacity: 0.5, child: card);
                                } else if (!openStatus.isOpen) {
                                  card = Opacity(opacity: 0.78, child: card);
                                }

                                return KeyedSubtree(
                                  key: ValueKey('resto_card_${restoData['id']}'),
                                  child: JuicyWrapper(
                                    onTap: isAvailable ? () {
                                      Navigator.push(context, MaterialPageRoute(builder: (context) => RestoScreen(
                                        restaurantName: restoData['name'] ?? 'Restaurant inconnu',
                                        restaurantId: restoData['id'] ?? '',
                                      )));
                                    } : () {},
                                    child: card,
                                  ).animate().fade().slideY(begin: 0.1),
                                );
                              }).toList(),
                            );
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChip(String label, bool isSelected, VoidCallback onTap) {
    return JuicyWrapper(
      onTap: () {
        AnalyticsService.logFilter(label);
        onTap();
      },
      child: Container(
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected
              ? const Color(0xFF1E8B3A).withValues(alpha: 0.15)
              : AppTheme.surface,
          border:
              Border.all(color: isSelected ? AppTheme.green : AppTheme.border),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              color: isSelected ? AppTheme.greenXl : AppTheme.muted2,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

class JuicyWrapper extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;
  const JuicyWrapper({super.key, required this.child, required this.onTap});
  @override
  State<JuicyWrapper> createState() => _JuicyWrapperState();
}

class _JuicyWrapperState extends State<JuicyWrapper> {
  bool _isPressed = false;
  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _isPressed = true),
      onTapUp: (_) {
        setState(() => _isPressed = false);
        widget.onTap();
      },
      onTapCancel: () => setState(() => _isPressed = false),
      child: widget.child.animate(target: _isPressed ? 1 : 0).scaleXY(end: 0.95, duration: 100.ms, curve: Curves.easeOutQuad),
    );
  }
}
