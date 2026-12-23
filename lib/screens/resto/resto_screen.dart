import 'dart:math';
import 'package:flutter/material.dart';
import 'package:openfood_models/openfood_models.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:provider/provider.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/theme.dart';
import '../../providers/cart_provider.dart';
import '../../widgets/bestseller_card.dart';
import '../../widgets/product_tile.dart';
import '../../widgets/perso_modal.dart';
import '../../widgets/banner_card.dart';
import '../../services/carousel_service.dart';
import '../cart_screen.dart';
import 'widgets/hero_slider.dart';
import '../../utils/app_clock_notifier.dart';
import '../../utils/restaurant_helper.dart';
import '../../utils/ui_feedback.dart';
import '../../utils/carousel_action_handler.dart';

class RestoScreen extends StatefulWidget {
  final String restaurantName;
  final String? restaurantId;
  final String? initialProductId;
  final ProductModel? initialProduct;
  const RestoScreen({
    super.key,
    this.restaurantName = 'Open Food',
    this.restaurantId,
    this.initialProductId,
    this.initialProduct,
  });

  @override
  State<RestoScreen> createState() => _RestoScreenState();
}

class _RestoScreenState extends State<RestoScreen> {
  final ItemScrollController _itemScrollController = ItemScrollController();
  final ItemPositionsListener _itemPositionsListener = ItemPositionsListener.create();
  final ValueNotifier<int> _activeCategoryNotifier = ValueNotifier<int>(0);
  final List<int> _categoryListIndices = [];
  List<String> _navCategories = [];
  late Future<QuerySnapshot> _restaurantFuture;
  late final Stream<QuerySnapshot> _categoriesStream;
  String? _watchedRestaurantId;
  Stream<DocumentSnapshot>? _restaurantDocStream;
  Stream<QuerySnapshot>? _productsStream;
  bool _initialProductOpened = false;

  void _ensureRestaurantStreams(String restaurantId) {
    if (_watchedRestaurantId != restaurantId) {
      _watchedRestaurantId = restaurantId;
      _restaurantDocStream = FirebaseFirestore.instance
          .collection('restaurants')
          .doc(restaurantId)
          .snapshots();
      _productsStream = FirebaseFirestore.instance
          .collection('products')
          .where('restaurantId', isEqualTo: restaurantId)
          .snapshots();
    }
  }

  @override
  void initState() {
    super.initState();
    _categoriesStream = FirebaseFirestore.instance.collection('categories').snapshots();
    if (widget.restaurantId != null && widget.restaurantId!.isNotEmpty) {
      _restaurantFuture = FirebaseFirestore.instance
          .collection('restaurants')
          .where(FieldPath.documentId, isEqualTo: widget.restaurantId)
          .limit(1)
          .get()
          .then((snap) {
            if (snap.docs.isEmpty) {
              return FirebaseFirestore.instance
                  .collection('restaurants')
                  .where('name', isEqualTo: widget.restaurantName)
                  .limit(1)
                  .get();
            }
            return snap;
          });
    } else {
      _restaurantFuture = FirebaseFirestore.instance
          .collection('restaurants')
          .where('name', isEqualTo: widget.restaurantName)
          .limit(1)
          .get();
    }
    _itemPositionsListener.itemPositions.addListener(_onPositionsChanged);
  }

  @override
  void dispose() {
    _itemPositionsListener.itemPositions.removeListener(_onPositionsChanged);
    _activeCategoryNotifier.dispose();
    super.dispose();
  }

  void _onPositionsChanged() {
    final positions = _itemPositionsListener.itemPositions.value;
    if (positions.isEmpty || _categoryListIndices.isEmpty) return;
    
    var visiblePositions = positions.where((p) => p.itemTrailingEdge > 0.05);
    
    if (visiblePositions.isEmpty) {
      visiblePositions = positions;
    }
    
    int minIndex = visiblePositions.map((p) => p.index).reduce(min);
    
    int activeCat = 0;
    for (int i = 0; i < _categoryListIndices.length; i++) {
      if (_categoryListIndices[i] <= minIndex) {
        activeCat = i;
      } else {
        break;
      }
    }

    if (_activeCategoryNotifier.value != activeCat) {
      _activeCategoryNotifier.value = activeCat;
    }
  }

  void _scrollToCategory(int index) {
    HapticFeedback.lightImpact();
    _activeCategoryNotifier.value = index;
    if (_categoryListIndices.isNotEmpty && index < _categoryListIndices.length) {
      if (_itemScrollController.isAttached) {
        _itemScrollController.scrollTo(
          index: _categoryListIndices[index],
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeInOut,
        );
      }
    }
  }

  Widget _buildInfoPill(String text, {Color color = AppTheme.muted2, bool showDot = false, VoidCallback? onTap}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        decoration: BoxDecoration(
          color: AppTheme.surface2,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showDot) ...[
              Container(width: 6, height: 6, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
              const SizedBox(width: 5),
            ],
            Text(text, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }

  void _showOpeningHoursModal(
    BuildContext context,
    Map<String, dynamic>? openingHours,
    String restoName, {
    String? manualStatus,
  }) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) {
        return ValueListenableBuilder<DateTime>(
          valueListenable: AppClockNotifier.instance,
          builder: (ctx, now, _) {
            final currentWeekday = now.weekday;
            final currentDayKey = OpeningHoursHelper.dayKeyFromWeekday(currentWeekday);
            final status = OpeningHoursHelper.getStatus(
              openingHours,
              manualStatus: manualStatus,
              now: now,
            );

            return Container(
          decoration: const BoxDecoration(
            color: Color(0xFF141915),
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Horaires d\'ouverture',
                          style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          restoName,
                          style: const TextStyle(color: Colors.white70, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: status.isOpen ? const Color(0xFF0A2412) : const Color(0xFF2C0B0E),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: status.isOpen ? const Color(0xFF1E8B3A) : const Color(0xFFFF6B6B),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: status.isOpen ? AppTheme.greenXl : const Color(0xFFFF6B6B),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          status.isOpen ? 'Ouvert' : 'Fermé',
                          style: TextStyle(
                            color: status.isOpen ? AppTheme.greenXl : const Color(0xFFFF6B6B),
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const Divider(color: Colors.white12),
              const SizedBox(height: 8),
              ...OpeningHoursHelper.dayKeys.map((dayKey) {
                final isToday = dayKey == currentDayKey;
                final rawDay = openingHours?[dayKey];
                final DaySchedule schedule = rawDay is Map
                    ? DaySchedule.fromJson(Map<String, dynamic>.from(rawDay))
                    : const DaySchedule(isOpen: false);
                final dayLabel = OpeningHoursHelper.dayNamesFr[dayKey] ?? dayKey;
                final summary = OpeningHoursHelper.formatScheduleSummary(schedule);

                return Container(
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: isToday ? AppTheme.greenXl.withValues(alpha: 0.12) : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                    border: isToday ? Border.all(color: AppTheme.greenXl.withValues(alpha: 0.35)) : null,
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 100,
                        child: Row(
                          children: [
                            Text(
                              dayLabel,
                              style: TextStyle(
                                color: isToday ? AppTheme.greenXl : Colors.white,
                                fontWeight: isToday ? FontWeight.bold : FontWeight.w500,
                                fontSize: 14,
                              ),
                            ),
                            if (isToday) ...[
                              const SizedBox(width: 4),
                              Container(
                                width: 5,
                                height: 5,
                                decoration: const BoxDecoration(
                                  color: AppTheme.greenXl,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      Expanded(
                        child: Text(
                          summary,
                          textAlign: TextAlign.end,
                          style: TextStyle(
                            color: !schedule.isOpen
                                ? Colors.white38
                                : (isToday ? Colors.white : Colors.white70),
                            fontSize: 13,
                            fontWeight: isToday ? FontWeight.w600 : FontWeight.normal,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(ctx),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.surface2,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: const Text('Fermer'),
                ),
              ),
            ],
          ),
        );
          },
        );
      },
    );
  }

  Widget _buildCartBar(CartProvider cart) {
    if (cart.totalQuantity == 0) return const SizedBox.shrink();
    return Positioned(
      bottom: 34,
      left: 20,
      right: 20,
      child: GestureDetector(
        onTap: () {
          HapticFeedback.lightImpact();
          Navigator.push(context, MaterialPageRoute(builder: (_) => const CartScreen()));
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [AppTheme.green, Color(0xFF145C26)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF1E8B3A).withValues(alpha: 0.40),
                blurRadius: 28,
                offset: const Offset(0, 8),
              )
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text("${cart.totalQuantity} article${cart.totalQuantity > 1 ? 's' : ''}", style: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w500)),
                  const SizedBox(height: 2),
                  Text("${cart.subtotalAmount.toStringAsFixed(2).replaceAll('.', ',')}€", style: AppTheme.titleStyle.copyWith(fontSize: 17)),
                ],
              ),
              GestureDetector(
                onTap: () {
                  HapticFeedback.lightImpact();
                  Navigator.push(context, MaterialPageRoute(builder: (_) => const CartScreen()));
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: const Text("Voir le panier →", style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCategoryTabs() {
    if (_navCategories.isEmpty) return const SizedBox.shrink();
    return Container(
      color: AppTheme.bg,
      child: Container(
        height: 50,
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: AppTheme.border)),
        ),
        child: ValueListenableBuilder<int>(
          valueListenable: _activeCategoryNotifier,
          builder: (context, activeCat, _) {
            return ListView.builder(
              scrollDirection: Axis.horizontal,
              itemCount: _navCategories.length,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              itemBuilder: (context, index) {
                bool isSel = activeCat == index;
                return GestureDetector(
                  onTap: () => _scrollToCategory(index),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      border: isSel ? const Border(bottom: BorderSide(color: AppTheme.greenXl, width: 2)) : null,
                    ),
                    child: Text(
                      _navCategories[index],
                      style: TextStyle(
                        color: isSel ? AppTheme.greenXl : AppTheme.muted,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cart = Provider.of<CartProvider>(context);

    return Scaffold(
      backgroundColor: AppTheme.bg,
      body: Stack(
        children: [
          FutureBuilder<QuerySnapshot>(
            future: _restaurantFuture,
            builder: (context, restoSnap) {
              if (restoSnap.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator(color: AppTheme.greenXl));
              }
              if (restoSnap.hasError) {
                return Center(child: Text("Erreur : ${restoSnap.error}", style: const TextStyle(color: AppTheme.redL)));
              }

              String restaurantId = widget.restaurantId ?? widget.restaurantName;
              Map<String, dynamic>? initialRd;
              if (restoSnap.hasData && restoSnap.data!.docs.isNotEmpty) {
                final doc = restoSnap.data!.docs.first;
                restaurantId = doc.id;
                initialRd = doc.data() as Map<String, dynamic>;
              }
              _ensureRestaurantStreams(restaurantId);

              return StreamBuilder<DocumentSnapshot>(
                stream: _restaurantDocStream,
                builder: (context, liveRestoSnap) {
                  Map<String, dynamic>? rd = initialRd;
                  if (liveRestoSnap.hasData) {
                    if (liveRestoSnap.data!.exists && liveRestoSnap.data!.data() != null) {
                      rd = liveRestoSnap.data!.data() as Map<String, dynamic>;
                    } else {
                      rd = null;
                    }
                  }

                  final bool isDeleted = restoSnap.hasData &&
                      restoSnap.data!.docs.isEmpty &&
                      (!liveRestoSnap.hasData || !liveRestoSnap.data!.exists);
                  final bool isHidden = rd != null && RestaurantModel.isHiddenMap(rd);

                  if (isDeleted || isHidden) {
                    return SafeArea(
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.all(28.0),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.storefront_outlined, color: AppTheme.muted, size: 54),
                              const SizedBox(height: 16),
                              Text(
                                'Ce restaurant n\'est actuellement plus disponible.',
                                textAlign: TextAlign.center,
                                style: AppTheme.titleStyle.copyWith(fontSize: 18),
                              ),
                              const SizedBox(height: 8),
                              const Text(
                                'Découvrez nos autres restaurants partenaires ouverts près de chez vous.',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: AppTheme.muted, fontSize: 13.5),
                              ),
                              const SizedBox(height: 22),
                              ElevatedButton.icon(
                                onPressed: () => Navigator.of(context).pop(),
                                icon: const Icon(Icons.arrow_back),
                                label: const Text('Retour'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppTheme.green,
                                  foregroundColor: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }

                  String actualRestoName = widget.restaurantName;
                  String restoZone = "";
                  String restoImage = "";
                  String restoType = "";
                  double? restoRating;
                  String insta = "";
                  String fb = "";
                  String tiktok = "";
                  Map<String, dynamic>? openingHours;
                  String manualStatus = 'actif';
                  List<String> restaurantCategoryOrder = const [];
                  List<MenuTypeModel> restaurantMenuTypes = const [];
                  if (rd != null) {
                    if (rd['name'] != null &&
                        rd['name'].toString().trim().isNotEmpty &&
                        !RestaurantHelper.isRawId(rd['name'].toString())) {
                      actualRestoName = rd['name'].toString().trim();
                    }
                    restoZone = (rd['zone'] ?? rd['address'] ?? "").toString();
                    restoImage = (rd['imageUrl'] ?? rd['image'] ?? rd['coverImage'] ?? rd['photo'] ?? "").toString();
                    restoType = (rd['type'] ?? "").toString();
                    restoRating = (rd['rating'] as num?)?.toDouble();
                    insta = (rd['instagram'] ?? "").toString();
                    fb = (rd['facebook'] ?? "").toString();
                    tiktok = (rd['tiktok'] ?? "").toString();
                    if (rd['openingHours'] is Map) {
                      openingHours = Map<String, dynamic>.from(rd['openingHours'] as Map);
                    }
                    manualStatus = (rd['status'] ?? 'actif').toString();
                    if (rd['categoryOrder'] is List) {
                      restaurantCategoryOrder = (rd['categoryOrder'] as List)
                          .map((e) => e?.toString().trim() ?? '')
                          .where((e) => e.isNotEmpty)
                          .toList();
                    }
                    if (rd['menuTypes'] is List) {
                      restaurantMenuTypes = (rd['menuTypes'] as List)
                          .whereType<Map>()
                          .map((e) => MenuTypeModel.fromJson(Map<String, dynamic>.from(e)))
                          .toList();
                    }
                  }
                  RestaurantHelper.registerRestaurant(restaurantId, actualRestoName);
                  RestaurantHelper.registerMenuTypes(restaurantId, restaurantMenuTypes);

                  return ValueListenableBuilder<DateTime>(
                    valueListenable: AppClockNotifier.instance,
                    builder: (context, now, _) {
                      final openStatus = OpeningHoursHelper.getStatus(
                        openingHours,
                        manualStatus: manualStatus,
                        now: now,
                      );

                      return StreamBuilder<QuerySnapshot>(
                    stream: _categoriesStream,
                    builder: (context, catSnap) {
                      final Map<String, int> globalCategoryOrder = {};
                      if (catSnap.hasData) {
                        for (final catDoc in catSnap.data!.docs) {
                          final cData = catDoc.data() as Map<String, dynamic>;
                          final cName = (cData['name'] ?? '').toString().trim();
                          final cOrder = (cData['order'] as num?)?.toInt();
                          if (cName.isNotEmpty && cOrder != null) {
                            globalCategoryOrder[cName] = cOrder;
                          }
                        }
                      }

                      return StreamBuilder<QuerySnapshot>(
                        stream: _productsStream,
                        builder: (context, snapshot) {
                          if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) {
                            return const Center(child: CircularProgressIndicator(color: AppTheme.greenXl));
                          }

                          if (snapshot.hasError) {
                            return Center(child: Text("Erreur : ${snapshot.error}", style: const TextStyle(color: AppTheme.redL)));
                          }

                          final docs = snapshot.data?.docs ?? [];

                          if (!_initialProductOpened &&
                              (snapshot.hasData || widget.initialProduct != null) &&
                              (widget.initialProductId != null || widget.initialProduct != null)) {
                            ProductModel? targetProduct;
                            if (widget.initialProductId != null && docs.isNotEmpty) {
                              for (final d in docs) {
                                if (d.id == widget.initialProductId) {
                                  final pData = Map<String, dynamic>.from(d.data() as Map);
                                  pData['id'] = d.id;
                                  pData['restaurantId'] = restaurantId;
                                  if (pData['restaurantName'] == null ||
                                      pData['restaurantName'].toString().trim().isEmpty ||
                                      RestaurantHelper.isRawId(pData['restaurantName'].toString())) {
                                    pData['restaurantName'] = actualRestoName;
                                  }
                                  targetProduct = ProductModel.fromJson(pData);
                                  break;
                                }
                              }
                            }
                            targetProduct ??= widget.initialProduct;
                            if (targetProduct != null) {
                              _initialProductOpened = true;
                              final resolvedProduct = targetProduct;
                              WidgetsBinding.instance.addPostFrameCallback((_) {
                                if (!mounted) return;
                                  PersoModal.show(
                                    context,
                                    product: resolvedProduct,
                                    emoji: "",
                                    isRestaurantOpen: openStatus.isOpen,
                                    closedStatusMessage: openStatus.nextChangeText,
                                    openingHours: openingHours,
                                    manualStatus: manualStatus,
                                    restaurantMenuTypes: restaurantMenuTypes,
                                  );
                              });
                            }
                          }

                          if (restoImage.isEmpty && docs.isNotEmpty) {
                            for (var d in docs) {
                              final pData = d.data() as Map<String, dynamic>;
                              final pImg = (pData['image'] ?? pData['imageUrl'] ?? '').toString();
                              if (pImg.isNotEmpty) {
                                restoImage = pImg;
                                break;
                              }
                            }
                          }

                          Map<String, List<QueryDocumentSnapshot>> byCategory = {};
                          for (var doc in docs) {
                            final data = doc.data() as Map<String, dynamic>;
                            String cat = (data['category'] ?? 'Autre').toString();
                            byCategory.putIfAbsent(cat, () => []).add(doc);
                          }

                          final List<String> rawCategories = MenuOrderHelper.sortCategories(
                            byCategory.keys,
                            restaurantCategoryOrder: restaurantCategoryOrder,
                            globalCategoryOrder: globalCategoryOrder,
                          );
                          for (final cat in rawCategories) {
                            byCategory[cat] = MenuOrderHelper.sortProducts<QueryDocumentSnapshot>(
                              byCategory[cat]!,
                              getSortOrder: (doc) {
                                final data = doc.data() as Map<String, dynamic>;
                                return (data['sortOrder'] as num?)?.toInt() ??
                                    (data['order'] as num?)?.toInt();
                              },
                              getName: (doc) {
                                final data = doc.data() as Map<String, dynamic>;
                                return (data['name'] ?? '').toString();
                              },
                              getId: (doc) => doc.id,
                            );
                          }

                          ProductModel docToProduct(QueryDocumentSnapshot doc) {
                            final data = Map<String, dynamic>.from(doc.data() as Map);
                            data['id'] = doc.id;
                            data['restaurantId'] = restaurantId;
                            if (data['restaurantName'] == null ||
                                data['restaurantName'].toString().trim().isEmpty ||
                                RestaurantHelper.isRawId(data['restaurantName'].toString())) {
                              data['restaurantName'] = actualRestoName;
                            }
                            return ProductModel.fromJson(data);
                          }

                          final Map<String, List<ProductModel>> productsByCategory = {
                            for (final cat in rawCategories)
                              cat: ProductBadgeHelper.deduplicateProducts(
                                byCategory[cat]!.map(docToProduct),
                              ),
                          };

                          final List<ProductModel> allDeduplicatedProducts =
                              ProductBadgeHelper.deduplicateProducts([
                            for (final cat in rawCategories) ...productsByCategory[cat]!,
                          ]);

                          final List<ProductModel> featuredProducts = allDeduplicatedProducts
                              .where((p) => p.isFeatured && p.isAvailable)
                              .toList()
                            ..sort((a, b) {
                              final oa = a.featuredOrder ?? 999999;
                              final ob = b.featuredOrder ?? 999999;
                              if (oa != ob) return oa.compareTo(ob);
                              return a.name.toLowerCase().compareTo(b.name.toLowerCase());
                            });

                          _navCategories = [];
                          if (featuredProducts.isNotEmpty) _navCategories.add("À la une");
                          for (var c in rawCategories) {
                            _navCategories.add(c);
                          }

              List<Widget> listItems = [];
              _categoryListIndices.clear();

              if (docs.isEmpty) {
                listItems.add(
                  const Padding(
                    padding: EdgeInsets.all(40),
                    child: Center(child: Text("Aucun plat disponible.", style: TextStyle(color: AppTheme.muted))),
                  ),
                );
              }


              if (featuredProducts.isNotEmpty) {
                _categoryListIndices.add(listItems.length);
                listItems.add(
                  Padding(
                    padding: const EdgeInsets.only(left: 20, right: 20, top: 20),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text("À la une", style: AppTheme.titleStyle.copyWith(fontSize: 17)),
                        const Text("Sélection du chef", style: TextStyle(color: AppTheme.muted, fontSize: 12)),
                      ],
                    ),
                  ),
                );
                listItems.add(const SizedBox(height: 13));
                listItems.add(
                  SizedBox(
                    height: 274,
                    child: ListView(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      scrollDirection: Axis.horizontal,
                      physics: const BouncingScrollPhysics(),
                      children: featuredProducts.map((product) {
                        final isMenuOnly = ProductMenuHelper.isEffectivelyMenuOnly(
                          product,
                          restaurantMenuTypes,
                        );
                        final displayPrice = ProductMenuHelper.resolveDisplayPriceTTC(
                          product,
                          restaurantMenuTypes,
                        );
                        final rawDesc = product.description;
                        final displayDesc = (isMenuOnly &&
                                !rawDesc.toLowerCase().contains('menu'))
                            ? (rawDesc.trim().isNotEmpty
                                ? 'Menu • $rawDesc'
                                : 'Vendu en menu complet')
                            : rawDesc;

                        return BestsellerCard(
                          title: product.name,
                          description: displayDesc,
                          price: displayPrice,
                          imageUrl: product.image,
                          badgeText: product.badgeText,
                          badgeColorHex: product.badgeColorHex,
                          badgeTextColorHex: product.badgeTextColorHex,
                          isRestaurantOpen: openStatus.isOpen,
                          imageGradient: const [Color(0xFF071408), Color(0xFF1A4020)],
                          onTap: () {
                            HapticFeedback.lightImpact();
                            PersoModal.show(
                              context,
                              product: product,
                              emoji: "",
                              isRestaurantOpen: openStatus.isOpen,
                              closedStatusMessage: openStatus.nextChangeText,
                              openingHours: openingHours,
                              manualStatus: manualStatus,
                              restaurantMenuTypes: restaurantMenuTypes,
                            );
                          },
                          onAdd: () {
                            HapticFeedback.lightImpact();
                            if (!openStatus.isOpen) {
                              UiFeedback.showWarning(
                                context,
                                RestaurantHelper.closedOrderMessage(actualRestoName, openStatus),
                              );
                              return;
                            }
                            PersoModal.show(
                              context,
                              product: product,
                              emoji: "",
                              isRestaurantOpen: true,
                              openingHours: openingHours,
                              manualStatus: manualStatus,
                              restaurantMenuTypes: restaurantMenuTypes,
                            );
                          },
                        );
                      }).toList(),
                    ),
                  ),
                );
              }

              for (var category in rawCategories) {
                _categoryListIndices.add(listItems.length);
                final items = productsByCategory[category]!;
                
                listItems.add(const SizedBox(height: 24));
                listItems.add(
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                    child: Text(category, style: AppTheme.titleStyle.copyWith(fontSize: 17)),
                  ),
                );
                
                listItems.add(
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Column(
                      children: items.map((product) {
                        final isMenuOnly = ProductMenuHelper.isEffectivelyMenuOnly(
                          product,
                          restaurantMenuTypes,
                        );
                        final displayPrice = ProductMenuHelper.resolveDisplayPriceTTC(
                          product,
                          restaurantMenuTypes,
                        );
                        final rawDesc = product.description;
                        final displayDesc = (isMenuOnly &&
                                !rawDesc.toLowerCase().contains('menu'))
                            ? (rawDesc.trim().isNotEmpty
                                ? 'Menu • $rawDesc'
                                : 'Vendu en menu complet')
                            : rawDesc;

                        return ProductTile(
                          title: product.name,
                          description: displayDesc,
                          price: displayPrice,
                          emoji: "",
                          badgeText: product.badgeText,
                          badgeColorHex: product.badgeColorHex,
                          badgeTextColorHex: product.badgeTextColorHex,
                          isAvailable: product.isAvailable,
                          isRestaurantOpen: openStatus.isOpen,
                          imageGradient: const [Color(0xFF0A1A0D), Color(0xFF1A3A20)],
                          imageUrl: product.image,
                          onTap: product.isAvailable ? () {
                            HapticFeedback.lightImpact();
                            PersoModal.show(
                              context,
                              product: product,
                              emoji: "",
                              isRestaurantOpen: openStatus.isOpen,
                              closedStatusMessage: openStatus.nextChangeText,
                              openingHours: openingHours,
                              manualStatus: manualStatus,
                              restaurantMenuTypes: restaurantMenuTypes,
                            );
                          } : () {},
                          onAdd: product.isAvailable ? () {
                            HapticFeedback.lightImpact();
                            if (!openStatus.isOpen) {
                              UiFeedback.showWarning(
                                context,
                                RestaurantHelper.closedOrderMessage(actualRestoName, openStatus),
                              );
                              return;
                            }
                            PersoModal.show(
                              context,
                              product: product,
                              emoji: "",
                              isRestaurantOpen: true,
                              openingHours: openingHours,
                              manualStatus: manualStatus,
                              restaurantMenuTypes: restaurantMenuTypes,
                            );
                          } : () {},
                        );
                      }).toList(),
                    ),
                  ),
                );
              }

              listItems.add(const SizedBox(height: 180));

              return SafeArea(
                bottom: false,
                child: Column(
                  children: [
                    Stack(
                      children: [
                        SizedBox(
                          height: 230,
                          child: FutureBuilder<List<CarouselModel>>(
                            future: CarouselService().getValidCarousels(
                              placement: CarouselPlacement.restaurant,
                              restaurantId: restaurantId,
                            ),
                            builder: (context, carouselSnap) {
                              if (!carouselSnap.hasData || carouselSnap.data!.isEmpty) {
                                return HeroSlider(
                                  restaurantName: widget.restaurantName,
                                  zone: restoZone,
                                  type: restoType,
                                  rating: restoRating,
                                  imageUrl: restoImage,
                                );
                              }
                              return PageView(
                                controller: PageController(viewportFraction: 0.95),
                                children: carouselSnap.data!.map((c) {
                                  return Padding(
                                    padding: const EdgeInsets.only(top: 6, left: 4, right: 4),
                                    child: GestureDetector(
                                      onTap: () => CarouselActionHandler.handleTap(
                                        context,
                                        c,
                                        currentRestaurantId: restaurantId,
                                        currentRestaurantName: actualRestoName,
                                        currentRestaurantIsOpen: openStatus.isOpen,
                                        currentRestaurantClosedMessage: openStatus.nextChangeText,
                                      ),
                                      child: BannerCard(
                                        emoji: c.emoji,
                                        title: c.title,
                                        subtitle: c.subtitle,
                                        tagText: c.tagText,
                                        chipText: c.chipText,
                                        gradientColors: CarouselActionHandler.parseGradientColors(c.gradientColorsHex),
                                        ctaText: c.ctaText,
                                        showCta: c.showCta,
                                        isSponsored: c.isSponsored,
                                        imageUrl: c.imageUrl,
                                        logoUrl: c.logoUrl,
                                        reserveTopLeftBackButton: true,
                                      ),
                                    ),
                                  );
                                }).toList(),
                              );
                            }
                          )
                        ),
                        Positioned(
                          top: 14,
                          left: 16,
                          child: GestureDetector(
                            onTap: () => Navigator.pop(context),
                            child: Container(
                              decoration: BoxDecoration(
                                color: const Color(0xFF080D09).withValues(alpha: 0.65),
                                shape: BoxShape.circle,
                                border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
                              ),
                              padding: const EdgeInsets.all(8),
                              child: const Center(child: Icon(Icons.arrow_back, color: Colors.white, size: 20)),
                            ),
                          ),
                        ),
                      ],
                    ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
                    decoration: BoxDecoration(
                      color: AppTheme.surface,
                      border: Border(bottom: BorderSide(color: AppTheme.border)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            _buildInfoPill(
                              openStatus.detailStatus,
                              color: openStatus.isOpen ? AppTheme.greenXl : const Color(0xFFFF6B6B),
                              showDot: true,
                              onTap: () => _showOpeningHoursModal(
                                context,
                                openingHours,
                                actualRestoName,
                                manualStatus: manualStatus,
                              ),
                            ),
                            _buildInfoPill(
                              "🕒 Horaires",
                              onTap: () => _showOpeningHoursModal(
                                context,
                                openingHours,
                                actualRestoName,
                                manualStatus: manualStatus,
                              ),
                            ),
                            _buildInfoPill("⏱ 25–35 min"),
                            _buildInfoPill("🛵 dès ${cart.pricing.baseFee.toStringAsFixed(2).replaceAll('.', ',')}€"),
                            if (insta.isNotEmpty) _buildInfoPill("📷 Insta", onTap: () => launchUrl(Uri.parse(insta))),
                            if (fb.isNotEmpty) _buildInfoPill("📘 FB", onTap: () => launchUrl(Uri.parse(fb))),
                            if (tiktok.isNotEmpty) _buildInfoPill("🎵 TikTok", onTap: () => launchUrl(Uri.parse(tiktok))),
                          ],
                        ),
                        if (!openStatus.isOpen) ...[
                          const SizedBox(height: 10),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(
                              color: const Color(0xFF2C0B0E),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: const Color(0xFFFF6B6B).withValues(alpha: 0.3)),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.info_outline, color: Color(0xFFFF6B6B), size: 16),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    openStatus.nextChangeText.isNotEmpty
                                        ? 'Ce restaurant est actuellement fermé (${openStatus.nextChangeText}). Vous pouvez consulter la carte, mais la commande est indisponible.'
                                        : 'Ce restaurant est actuellement fermé. Vous pouvez consulter la carte, mais la commande est indisponible.',
                                    style: const TextStyle(color: Color(0xFFFFB4AB), fontSize: 11, fontWeight: FontWeight.w500),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  _buildCategoryTabs(),
                  Expanded(
                    child: ScrollablePositionedList.builder(
                      itemCount: listItems.length,
                      itemBuilder: (context, i) => listItems[i],
                      itemScrollController: _itemScrollController,
                      itemPositionsListener: _itemPositionsListener,
                    ),
                  ),
                ],
                ),
              );
                        },
                      );
                    },
                  );
                    },
                  );
                },
              );
            },
          ),
          
          _buildCartBar(cart),
        ],
      ),
    );
  }
}
