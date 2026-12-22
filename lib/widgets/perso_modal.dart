import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../core/theme.dart';
import 'package:openfood_models/openfood_models.dart';
import 'upsell_modal.dart';
import '../utils/app_clock_notifier.dart';
import '../utils/cart_handler.dart';
import '../utils/restaurant_helper.dart';
import '../utils/ui_feedback.dart';

class PersoModal extends StatefulWidget {
  final ProductModel product;
  final String emoji;
  final List<Color>? gradient;
  final bool? isRestaurantOpen;
  final String? closedStatusMessage;
  final Map<String, dynamic>? openingHours;
  final String? manualStatus;
  final List<MenuTypeModel>? restaurantMenuTypes;

  const PersoModal({
    super.key,
    required this.product,
    required this.emoji,
    this.gradient,
    this.isRestaurantOpen,
    this.closedStatusMessage,
    this.openingHours,
    this.manualStatus,
    this.restaurantMenuTypes,
  });

  static void show(
    BuildContext context, {
    required ProductModel product,
    required String emoji,
    List<Color>? gradient,
    bool? isRestaurantOpen,
    String? closedStatusMessage,
    Map<String, dynamic>? openingHours,
    String? manualStatus,
    List<MenuTypeModel>? restaurantMenuTypes,
  }) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => PersoModal(
        product: product,
        emoji: emoji,
        gradient: gradient,
        isRestaurantOpen: isRestaurantOpen,
        closedStatusMessage: closedStatusMessage,
        openingHours: openingHours,
        manualStatus: manualStatus,
        restaurantMenuTypes: restaurantMenuTypes,
      ),
    );
  }

  @override
  State<PersoModal> createState() => _PersoModalState();
}

class _MenuOptionChoice {
  final MenuTypeModel menuType;
  final ProductMenuOptionConfig config;

  const _MenuOptionChoice({
    required this.menuType,
    required this.config,
  });
}

class _PersoModalState extends State<PersoModal> {
  int _qty = 1;
  final Map<int, List<int>> _selections = {};
  final Map<int, List<int>> _menuContentSelections = {};
  String? _selectedMenuTypeId;
  List<MenuTypeModel> _menuTypes = const [];
  bool _hasAttemptedSubmit = false;
  final ScrollController _scrollController = ScrollController();
  late bool _isRestaurantOpen;
  late bool _checkingOpenStatus;
  late String _closedStatusMessage;
  RestaurantScheduleSnapshot? _scheduleSnapshot;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _restaurantSub;

  @override
  void dispose() {
    _restaurantSub?.cancel();
    AppClockNotifier.instance.removeListener(_onClockTick);
    _scrollController.dispose();
    super.dispose();
  }

  void _onClockTick() {
    final snapshot = _scheduleSnapshot;
    if (!mounted || snapshot == null) return;
    final status = snapshot.statusAt(AppClockNotifier.instance.value);
    final nextMsg = status.nextChangeText.trim();
    if (_isRestaurantOpen != status.isOpen || _closedStatusMessage != nextMsg) {
      setState(() {
        _isRestaurantOpen = status.isOpen;
        _closedStatusMessage = nextMsg;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    AppClockNotifier.instance.addListener(_onClockTick);
    _closedStatusMessage = (widget.closedStatusMessage ?? '').trim();
    if (widget.openingHours != null || widget.manualStatus != null) {
      _scheduleSnapshot = RestaurantScheduleSnapshot(
        openingHours: widget.openingHours,
        manualStatus: widget.manualStatus,
      );
      final live = _scheduleSnapshot!.statusAt(AppClockNotifier.instance.value);
      _isRestaurantOpen = live.isOpen;
      _closedStatusMessage = live.nextChangeText.trim();
      _checkingOpenStatus = false;
    } else if (widget.isRestaurantOpen != null) {
      _isRestaurantOpen = widget.isRestaurantOpen!;
      _checkingOpenStatus = false;
      _loadRestaurantOpenStatus(showSpinner: false);
    } else {
      _isRestaurantOpen = true;
      _checkingOpenStatus = true;
      _loadRestaurantOpenStatus(showSpinner: true);
    }
    if (widget.restaurantMenuTypes != null && widget.restaurantMenuTypes!.isNotEmpty) {
      _menuTypes = widget.restaurantMenuTypes!;
      RestaurantHelper.registerMenuTypes(widget.product.restaurantId, _menuTypes);
    } else {
      final cached = RestaurantHelper.getMenuTypes(widget.product.restaurantId);
      if (cached.isNotEmpty) {
        _menuTypes = cached;
      }
    }
    if (widget.product.menuConfigs.any((c) => c.enabled) &&
        widget.product.restaurantId.trim().isNotEmpty) {
      _subscribeRestaurantMenuTypes();
    }
    if (_isMenuOnlyActive) {
      final firstSelectable = _availableMenuChoices.where(
        (c) => InventorySyncHelper.menuTypeHasAvailableRequiredChoices(c.menuType),
      );
      if (firstSelectable.isNotEmpty) {
        _applyMenuSelectionState(firstSelectable.first.menuType.id);
      }
    }
    // Initialize selections for each modifier group
    for (int i = 0; i < widget.product.modifierGroups.length; i++) {
      _selections[i] = [];
      final group = widget.product.modifierGroups[i];
      if (group.minSelections > 0 && group.options.isNotEmpty) {
        // Auto-select first available option if required
        int firstAvailableIndex = group.options.indexWhere((opt) => opt.isAvailable);
        if (firstAvailableIndex != -1) {
          _selections[i]!.add(firstAvailableIndex);
        }
      }
    }
  }

  void _subscribeRestaurantMenuTypes() {
    final cleanId = widget.product.restaurantId.split(' · ').first.trim();
    if (cleanId.isEmpty) return;
    _restaurantSub?.cancel();
    _restaurantSub = FirebaseFirestore.instance
        .collection('restaurants')
        .doc(cleanId)
        .snapshots()
        .listen((doc) {
      if (!mounted || !doc.exists || doc.data() == null) return;
      try {
        final resto = RestaurantModel.fromJson({...doc.data()!, 'id': doc.id});
        RestaurantHelper.registerMenuTypes(doc.id, resto.menuTypes);
        setState(() {
          _menuTypes = resto.menuTypes;
          // Nettoyer les sélections obsolètes ou passées en rupture
          final selected = _selectedMenuChoice;
          if (selected != null) {
            if (!InventorySyncHelper.menuTypeHasAvailableRequiredChoices(selected.menuType)) {
              _selectedMenuTypeId = null;
              _menuContentSelections.clear();
            } else {
              for (int i = 0; i < selected.menuType.contentGroups.length; i++) {
                final group = selected.menuType.contentGroups[i];
                final current = _menuContentSelections[i] ?? [];
                current.removeWhere(
                  (idx) => idx < 0 || idx >= group.options.length || !group.options[idx].isAvailable,
                );
                if (current.isEmpty && group.minSelections > 0) {
                  final firstAvail = group.options.indexWhere((o) => o.isAvailable);
                  if (firstAvail != -1) current.add(firstAvail);
                }
                _menuContentSelections[i] = current;
              }
            }
          }
          if (_isMenuOnlyActive && _selectedMenuTypeId == null) {
            final firstSelectable = _availableMenuChoices.where(
              (c) => InventorySyncHelper.menuTypeHasAvailableRequiredChoices(c.menuType),
            );
            if (firstSelectable.isNotEmpty) {
              _applyMenuSelectionState(firstSelectable.first.menuType.id);
            }
          }
        });
      } catch (_) {}
    }, onError: (_) {});
  }

  List<_MenuOptionChoice> get _availableMenuChoices {
    final List<_MenuOptionChoice> choices = [];
    for (final cfg in widget.product.menuConfigs) {
      if (!cfg.enabled) continue;
      for (final mt in _menuTypes) {
        if (mt.isActive && mt.id == cfg.menuTypeId) {
          choices.add(_MenuOptionChoice(menuType: mt, config: cfg));
          break;
        }
      }
    }
    return choices;
  }

  bool get _isMenuOnlyActive =>
      widget.product.menuOnly && _availableMenuChoices.isNotEmpty;

  _MenuOptionChoice? get _selectedMenuChoice {
    if (_selectedMenuTypeId == null) return null;
    for (final c in _availableMenuChoices) {
      if (c.menuType.id == _selectedMenuTypeId) return c;
    }
    return null;
  }

  void _applyMenuSelectionState(String? menuTypeId) {
    _selectedMenuTypeId = menuTypeId;
    _menuContentSelections.clear();
    final selected = _selectedMenuChoice;
    if (selected != null) {
      for (int i = 0; i < selected.menuType.contentGroups.length; i++) {
        _menuContentSelections[i] = [];
        final group = selected.menuType.contentGroups[i];
        if (group.minSelections > 0 && group.options.isNotEmpty) {
          final idx = group.options.indexWhere((opt) => opt.isAvailable);
          if (idx != -1) {
            _menuContentSelections[i]!.add(idx);
          }
        }
      }
    }
  }

  void _selectMenuFormula(String? menuTypeId) {
    setState(() {
      _applyMenuSelectionState(menuTypeId);
    });
  }

  Future<void> _loadRestaurantOpenStatus({bool showSpinner = true}) async {
    final target = widget.product.restaurantId.trim().isNotEmpty
        ? widget.product.restaurantId
        : widget.product.restaurantName;
    final schedule = await RestaurantHelper.fetchRestaurantSchedule(target);
    if (!mounted) return;
    if (schedule == null) {
      if (showSpinner) {
        setState(() => _checkingOpenStatus = false);
      }
      return;
    }
    final status = schedule.statusAt(AppClockNotifier.instance.value);
    setState(() {
      _scheduleSnapshot = schedule;
      _isRestaurantOpen = status.isOpen;
      _closedStatusMessage = status.nextChangeText.trim();
      _checkingOpenStatus = false;
    });
  }

  double get _selectedMenuDeltaHT {
    final choice = _selectedMenuChoice;
    if (choice == null) return 0.0;
    return choice.menuType.computeMenuDeltaHT(
      basePriceHT: widget.product.priceHT,
      vatRate: widget.product.vatRate,
      customMenuPriceTTC: choice.config.customMenuPriceTTC,
    );
  }

  double get _menuContentExtrasHT {
    final choice = _selectedMenuChoice;
    if (choice == null) return 0.0;
    double total = 0.0;
    for (int i = 0; i < choice.menuType.contentGroups.length; i++) {
      final group = choice.menuType.contentGroups[i];
      final sel = _menuContentSelections[i] ?? const <int>[];
      for (final idx in sel) {
        if (idx >= 0 && idx < group.options.length) {
          total += group.options[idx].extraPrice;
        }
      }
    }
    return total;
  }

  double get _totalExtrasHT {
    double t = 0;
    for (int i = 0; i < widget.product.modifierGroups.length; i++) {
      final group = widget.product.modifierGroups[i];
      final sel = _selections[i]!;
      for (var idx in sel) {
        t += group.options[idx].extraPrice;
      }
    }
    return t;
  }

  double get _finalTotalHT =>
      (widget.product.priceHT + _selectedMenuDeltaHT + _menuContentExtrasHT + _totalExtrasHT) * _qty;
  double get _finalTotalTTC => _finalTotalHT * (1 + widget.product.vatRate / 100);

  bool _isSelectionValid() {
    if (_isMenuOnlyActive && _selectedMenuChoice == null) {
      return false;
    }
    final selectedMenu = _selectedMenuChoice;
    if (selectedMenu != null) {
      if (!InventorySyncHelper.menuTypeHasAvailableRequiredChoices(selectedMenu.menuType)) {
        return false;
      }
      for (int i = 0; i < selectedMenu.menuType.contentGroups.length; i++) {
        final group = selectedMenu.menuType.contentGroups[i];
        final selLen = (_menuContentSelections[i] ?? const <int>[]).length;
        if (selLen < group.minSelections) return false;
      }
    }
    for (int i = 0; i < widget.product.modifierGroups.length; i++) {
      final group = widget.product.modifierGroups[i];
      if (_selections[i]!.length < group.minSelections) {
        return false;
      }
    }
    return true;
  }

  void _addAndUpsell() {
    if (_checkingOpenStatus) return;
    if (!_isRestaurantOpen) {
      final restoLabel = (widget.product.restaurantName != null && !RestaurantHelper.isRawId(widget.product.restaurantName!))
          ? widget.product.restaurantName!
          : RestaurantHelper.cleanRestaurantName(widget.product.restaurantId);
      final suffix = _closedStatusMessage.isNotEmpty ? ' ($_closedStatusMessage)' : '';
      UiFeedback.showWarning(
        context,
        "$restoLabel est actuellement fermé$suffix. Impossible de commander pour le moment.",
      );
      return;
    }

    if (!_isSelectionValid()) {
      setState(() {
        _hasAttemptedSubmit = true;
      });
      // Find first missing group to scroll to
      for (int i = 0; i < widget.product.modifierGroups.length; i++) {
        final group = widget.product.modifierGroups[i];
        if (_selections[i]!.length < group.minSelections) {
          _scrollController.animateTo(
            150.0 + (i * 150.0),
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOut,
          );
          break;
        }
      }
      return;
    }

    List<Map<String, dynamic>> resOptions = [];
    final selectedMenu = _selectedMenuChoice;
    if (selectedMenu != null) {
      resOptions.add({
        "name": "Formule ${selectedMenu.menuType.name}",
        "priceHT": _selectedMenuDeltaHT,
        "groupId": "menu_${selectedMenu.menuType.id}",
        "groupName": "Formule Menu",
      });
      for (int i = 0; i < selectedMenu.menuType.contentGroups.length; i++) {
        final group = selectedMenu.menuType.contentGroups[i];
        for (final idx in (_menuContentSelections[i] ?? const <int>[])) {
          if (idx >= 0 && idx < group.options.length) {
            final opt = group.options[idx];
            resOptions.add({
              "name": opt.name,
              "priceHT": opt.extraPrice,
              "groupId": group.id,
              "groupName": "${selectedMenu.menuType.name} • ${group.name}",
            });
          }
        }
      }
    }

    for (int i = 0; i < widget.product.modifierGroups.length; i++) {
      final group = widget.product.modifierGroups[i];
      for (var idx in _selections[i]!) {
        final opt = group.options[idx];
        resOptions.add({
          "name": opt.name,
          "priceHT": opt.extraPrice,
          "groupId": group.id,
          "groupName": group.name,
        });
      }
    }

    // Build unique ID based on menu + options to avoid merging different variants
    String optSignature = selectedMenu != null ? "_menu_${selectedMenu.menuType.id}" : "";
    if (resOptions.isNotEmpty) {
      final sortedOpts = resOptions.map((e) => e['name'].toString()).toList()..sort();
      optSignature = "${optSignature}_${sortedOpts.join('_').replaceAll(' ', '_')}";
    }

    CartHandler.addItem(
      context,
      CartItem(
        id: "${widget.product.id}$optSignature",
        name: selectedMenu != null
            ? "${widget.product.name} (${selectedMenu.menuType.name})"
            : widget.product.name,
        priceHT: widget.product.priceHT + _selectedMenuDeltaHT + _menuContentExtrasHT + _totalExtrasHT,
        vatRate: widget.product.vatRate,
        quantity: _qty,
        category: widget.product.category,
        restaurantId: widget.product.restaurantId,
        restaurantName: (widget.product.restaurantName != null && !RestaurantHelper.isRawId(widget.product.restaurantName!))
            ? widget.product.restaurantName
            : RestaurantHelper.cleanRestaurantName(widget.product.restaurantId),
        image: widget.product.image,
        selectedOptions: resOptions.isEmpty ? null : resOptions,
      ),
      onSuccess: () {
        Navigator.pop(context); // Fermer PersoModal
        Future.delayed(const Duration(milliseconds: 300), () {
          if (mounted) {
            final cleanName = (widget.product.restaurantName != null && !RestaurantHelper.isRawId(widget.product.restaurantName!))
                ? widget.product.restaurantName
                : RestaurantHelper.cleanRestaurantName(widget.product.restaurantId);
            UpsellModal.show(context, productName: widget.product.name, restaurantId: widget.product.restaurantId, restaurantName: cleanName);
          }
        });
      }
    );
  }

  @override
  Widget build(BuildContext context) {
    bool isValid = _isSelectionValid();
    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.88),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border.all(color: AppTheme.border2),
      ),
      child: Column(
        children: [
          // Drag handle
          Container(
            width: 40,
            height: 4,
            margin: const EdgeInsets.only(top: 16),
            decoration: BoxDecoration(
              color: AppTheme.surface3,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          
          Expanded(
            child: ListView(
              controller: _scrollController,
              padding: const EdgeInsets.only(bottom: 40),
              children: [
                // Hero Header Photo du Plat
                Container(
                  width: double.infinity,
                  height: 180,
                  margin: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
                  decoration: BoxDecoration(
                    color: AppTheme.surface2,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: AppTheme.border),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: widget.product.image.isNotEmpty
                      ? (widget.product.image.startsWith('http')
                          ? CachedNetworkImage(
                              imageUrl: widget.product.image,
                              width: double.infinity,
                              height: 180,
                              fit: BoxFit.cover,
                              placeholder: (context, url) => Container(
                                color: AppTheme.surface3,
                                child: const Center(
                                  child: CircularProgressIndicator(color: AppTheme.green, strokeWidth: 2),
                                ),
                              ),
                              errorWidget: (context, url, error) => Container(
                                color: AppTheme.surface3,
                                child: const Center(
                                  child: Icon(Icons.restaurant, color: AppTheme.muted2, size: 54),
                                ),
                              ),
                            )
                          : Image.asset(
                              widget.product.image,
                              width: double.infinity,
                              height: 180,
                              fit: BoxFit.cover,
                              errorBuilder: (context, error, stackTrace) => Container(
                                color: AppTheme.surface3,
                                child: const Center(
                                  child: Icon(Icons.restaurant, color: AppTheme.muted2, size: 54),
                                ),
                              ),
                            ))
                      : Container(
                          decoration: BoxDecoration(
                            gradient: widget.gradient != null
                                ? LinearGradient(
                                    colors: widget.gradient!,
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                  )
                                : null,
                            color: widget.gradient == null ? AppTheme.surface2 : null,
                          ),
                          child: const Center(
                            child: Icon(Icons.restaurant, color: AppTheme.muted2, size: 54),
                          ),
                        ),
                ),
                
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(widget.product.name, style: AppTheme.titleStyle.copyWith(fontSize: 20)),
                      const SizedBox(height: 4),
                      Text(widget.product.description, style: const TextStyle(color: AppTheme.muted, fontSize: 13, height: 1.5)),
                      const SizedBox(height: 14),
                      Text(
                        "${ProductMenuHelper.resolveDisplayPriceTTC(widget.product, _menuTypes).toStringAsFixed(2).replaceAll('.', ',')} €",
                        style: const TextStyle(color: AppTheme.greenXl, fontSize: 24, fontWeight: FontWeight.w800),
                      ),const SizedBox(height: 18),
                      
                      // Formules Menu si configurées sur le produit
                      if (_availableMenuChoices.isNotEmpty) ...[
                        _buildMenuFormulaSelector(),
                        const SizedBox(height: 18),
                      ],
                      if (_selectedMenuChoice != null &&
                          _selectedMenuChoice!.menuType.contentGroups.isNotEmpty)
                        ..._buildModifierGroupSections(
                          _selectedMenuChoice!.menuType.contentGroups,
                          _menuContentSelections,
                        ),

                      // Options dynamiques
                      if (widget.product.modifierGroups.isNotEmpty)
                        ..._buildModifierGroupSections(
                          widget.product.modifierGroups,
                          _selections,
                        ),
                      
                      const SizedBox(height: 6),
                      // Quantity
                      Row(
                        children: [
                          const Expanded(child: Text("Quantité", style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
                          Row(
                            children: [
                              GestureDetector(
                                onTap: () => setState(() { if (_qty > 1) _qty--; }),
                                child: Container(
                                  width: 32,
                                  height: 32,
                                  decoration: BoxDecoration(
                                    color: AppTheme.surface2,
                                    border: Border.all(color: AppTheme.border2, width: 1.5),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Center(child: Text("−", style: TextStyle(color: AppTheme.cream, fontSize: 18))),
                                ),
                              ),
                              SizedBox(
                                width: 44,
                                child: Text(_qty.toString(), textAlign: TextAlign.center, style: AppTheme.titleStyle.copyWith(fontSize: 18)),
                              ),
                              GestureDetector(
                                onTap: () => setState(() => _qty++),
                                child: Container(
                                  width: 32,
                                  height: 32,
                                  decoration: BoxDecoration(
                                    color: AppTheme.surface2,
                                    border: Border.all(color: AppTheme.border2, width: 1.5),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Center(child: Text("+", style: TextStyle(color: AppTheme.cream, fontSize: 18))),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 24),
                      
                      // Submit Btn
                      if (_checkingOpenStatus)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: AppTheme.surface3,
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: const Center(
                            child: Text(
                              "Vérification des horaires...",
                              style: TextStyle(color: AppTheme.muted, fontWeight: FontWeight.w600, fontSize: 14),
                            ),
                          ),
                        )
                      else if (!_isRestaurantOpen)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                          decoration: BoxDecoration(
                            color: const Color(0xFF2C0B0E),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: const Color(0xFFFF6B6B).withValues(alpha: 0.45)),
                          ),
                          child: Column(
                            children: [
                              const Text(
                                "🔒 Restaurant fermé — Commande indisponible",
                                textAlign: TextAlign.center,
                                style: TextStyle(color: Color(0xFFFFB4AB), fontWeight: FontWeight.bold, fontSize: 14),
                              ),
                              if (_closedStatusMessage.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(
                                  _closedStatusMessage,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(color: Color(0xFFFF8A80), fontSize: 12),
                                ),
                              ],
                            ],
                          ),
                        )
                      else
                        GestureDetector(
                          onTap: isValid ? _addAndUpsell : () {
                            _addAndUpsell(); // Appelons la méthode pour gérer le visuel d'erreur
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            width: double.infinity,
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              gradient: isValid ? const LinearGradient(
                                colors: [AppTheme.green, Color(0xFF145C26)],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ) : null,
                              color: isValid ? null : AppTheme.surface3,
                              borderRadius: BorderRadius.circular(18),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text("Ajouter au panier", style: AppTheme.titleStyle.copyWith(fontSize: 16, color: isValid ? AppTheme.cream : AppTheme.muted)),
                                Text(
                                  "Total : ${_finalTotalTTC.toStringAsFixed(2).replaceAll('.', ',')} €",
                                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: isValid ? AppTheme.cream : AppTheme.muted),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildModifierGroupSections(
    List<ProductModifierGroup> groups,
    Map<int, List<int>> selectionMap,
  ) {
    return List.generate(groups.length, (sectionIndex) {
      final group = groups[sectionIndex];
      final selList = selectionMap[sectionIndex] ?? const <int>[];
      final isRequired = group.minSelections > 0;
      final isRadio = isRequired && group.maxSelections == 1;
      final isMissing = _hasAttemptedSubmit && selList.length < group.minSelections;

      Widget sectionContent = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(group.name, style: AppTheme.titleStyle.copyWith(fontSize: 15)),
          const SizedBox(height: 2),
          Text(
            isRequired
                ? (group.maxSelections == 1
                    ? "Obligatoire • 1 seul choix"
                    : "Obligatoire • 1 minimum, jusqu'à ${group.maxSelections}")
                : "Optionnel • Jusqu'à ${group.maxSelections}",
            style: const TextStyle(color: AppTheme.muted, fontSize: 11),
          ),
          const SizedBox(height: 10),
          ...List.generate(group.options.length, (choiceIndex) {
            final opt = group.options[choiceIndex];
            if (!opt.isAvailable) {
              return _buildUnavailableOption(opt.name, opt.extraPrice);
            }
            if (isRadio) {
              return _buildRadioOption(
                opt.name,
                sectionIndex,
                choiceIndex,
                opt.extraPrice,
                selectionMap: selectionMap,
              );
            }
            return _buildCheckOption(
              opt.name,
              sectionIndex,
              choiceIndex,
              opt.extraPrice,
              group.maxSelections,
              selectionMap: selectionMap,
            );
          }),
          const SizedBox(height: 18),
        ],
      );

      if (isMissing) {
        return Container(
          padding: const EdgeInsets.all(12),
          margin: const EdgeInsets.only(bottom: 16),
          decoration: BoxDecoration(
            color: AppTheme.redL.withValues(alpha: 0.1),
            border: Border.all(color: AppTheme.redL, width: 1.5),
            borderRadius: BorderRadius.circular(16),
          ),
          child: sectionContent,
        ).animate().shakeX(hz: 4, amount: 4);
      }
      return sectionContent;
    });
  }

  Widget _buildMenuFormulaSelector() {
    final double baseTTC = MenuTypeModel.round2(
      widget.product.priceHT * (1 + widget.product.vatRate / 100),
    );
    final bool isMenuOnly = _isMenuOnlyActive;
    final choices = _availableMenuChoices;

    if (isMenuOnly && choices.length == 1) {
      final only = choices.first;
      final isFormulaAvailable =
          InventorySyncHelper.menuTypeHasAvailableRequiredChoices(only.menuType);
      final menuTTC = only.menuType.computeMenuPriceTTC(
        baseTTC,
        customMenuPriceTTC: only.config.customMenuPriceTTC,
      );
      final desc = only.menuType.description.isNotEmpty
          ? only.menuType.description
          : only.menuType.contentGroups.map((g) => g.name).join(' + ');
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: isFormulaAvailable
              ? const Color(0xFF1E8B3A).withValues(alpha: 0.14)
              : AppTheme.redL.withValues(alpha: 0.08),
          border: Border.all(
            color: isFormulaAvailable ? AppTheme.greenXl : AppTheme.redL,
            width: 1.5,
          ),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            Icon(
              isFormulaAvailable ? Icons.restaurant_menu : Icons.block,
              color: isFormulaAvailable ? AppTheme.greenXl : AppTheme.redL,
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Format ${only.menuType.name}',
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AppTheme.cream),
                  ),
                  Text(
                    isFormulaAvailable
                        ? (desc.isNotEmpty ? desc : 'Vendu directement en menu complet')
                        : 'Temporairement en rupture (options indisponibles)',
                    style: TextStyle(
                      color: isFormulaAvailable ? AppTheme.muted : AppTheme.redL,
                      fontSize: 11,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              isFormulaAvailable
                  ? '${menuTTC.toStringAsFixed(2).replaceAll('.', ',')} €'
                  : 'Rupture',
              style: TextStyle(
                color: isFormulaAvailable ? AppTheme.greenXl : AppTheme.redL,
                fontSize: 13,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          isMenuOnly ? 'Choisissez votre format menu' : 'Choisissez votre formule',
          style: AppTheme.titleStyle.copyWith(fontSize: 15),
        ),
        const SizedBox(height: 2),
        Text(
          isMenuOnly ? 'Vendu uniquement en menu' : 'Seul ou en menu complet',
          style: const TextStyle(color: AppTheme.muted, fontSize: 11),
        ),
        const SizedBox(height: 10),
        if (!isMenuOnly)
          _buildFormulaCard(
            selected: _selectedMenuTypeId == null,
            title: 'Seul (à la carte)',
            subtitle: 'Produit uniquement',
            trailingText: '${baseTTC.toStringAsFixed(2).replaceAll('.', ',')} €',
            onTap: () => _selectMenuFormula(null),
          ),
        ...choices.map((choice) {
          final isFormulaAvailable =
              InventorySyncHelper.menuTypeHasAvailableRequiredChoices(choice.menuType);
          final menuTTC = choice.menuType.computeMenuPriceTTC(
            baseTTC,
            customMenuPriceTTC: choice.config.customMenuPriceTTC,
          );
          final String trailing;
          if (!isFormulaAvailable) {
            trailing = 'Rupture';
          } else if (isMenuOnly) {
            trailing = '${menuTTC.toStringAsFixed(2).replaceAll('.', ',')} €';
          } else {
            final diffTTC = MenuTypeModel.round2(menuTTC - baseTTC);
            trailing = diffTTC > 0
                ? '${menuTTC.toStringAsFixed(2).replaceAll('.', ',')} € (+${diffTTC.toStringAsFixed(2).replaceAll('.', ',')} €)'
                : '${menuTTC.toStringAsFixed(2).replaceAll('.', ',')} €';
          }
          final desc = choice.menuType.description.isNotEmpty
              ? choice.menuType.description
              : choice.menuType.contentGroups.map((g) => g.name).join(' + ');
          return _buildFormulaCard(
            selected: isFormulaAvailable && _selectedMenuTypeId == choice.menuType.id,
            title: choice.menuType.name,
            subtitle: isFormulaAvailable
                ? (desc.isNotEmpty ? desc : 'Formule menu')
                : 'Options obligatoires épuisées',
            trailingText: trailing,
            enabled: isFormulaAvailable,
            onTap: isFormulaAvailable
                ? () => _selectMenuFormula(choice.menuType.id)
                : null,
          );
        }),
      ],
    );
  }

  Widget _buildFormulaCard({
    required bool selected,
    required String title,
    required String subtitle,
    required String trailingText,
    bool enabled = true,
    VoidCallback? onTap,
  }) {
    return Opacity(
      opacity: enabled ? 1.0 : 0.6,
      child: GestureDetector(
        onTap: enabled ? onTap : null,
        child: Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: !enabled
                ? AppTheme.surface.withValues(alpha: 0.5)
                : (selected ? const Color(0xFF1E8B3A).withValues(alpha: 0.14) : AppTheme.surface2),
            border: Border.all(
              color: !enabled
                  ? AppTheme.border
                  : (selected ? AppTheme.greenXl : AppTheme.border),
              width: 1.5,
            ),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: !enabled
                        ? AppTheme.border2
                        : (selected ? AppTheme.greenXl : AppTheme.muted),
                    width: 2,
                  ),
                ),
                padding: const EdgeInsets.all(2),
                child: selected
                    ? Container(decoration: const BoxDecoration(color: AppTheme.greenXl, shape: BoxShape.circle))
                    : null,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        decoration: enabled ? null : TextDecoration.lineThrough,
                        color: enabled ? null : AppTheme.muted,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: TextStyle(color: enabled ? AppTheme.muted : AppTheme.redL, fontSize: 11),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                trailingText,
                style: TextStyle(
                  color: enabled ? AppTheme.greenXl : AppTheme.redL,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRadioOption(
    String label,
    int sectionIndex,
    int choiceIndex,
    double price, {
    Map<int, List<int>>? selectionMap,
  }) {
    final targetMap = selectionMap ?? _selections;
    bool isSel = (targetMap[sectionIndex] ?? const <int>[]).contains(choiceIndex);
    return GestureDetector(
      onTap: () {
        setState(() {
          targetMap[sectionIndex] = [choiceIndex];
        });
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: isSel ? const Color(0xFF1E8B3A).withValues(alpha: 0.10) : AppTheme.surface2,
          border: Border.all(color: isSel ? AppTheme.green : AppTheme.border, width: 1.5),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Container(
                  width: 18,
                  height: 18,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: isSel ? AppTheme.greenXl : AppTheme.muted, width: 2),
                  ),
                  padding: const EdgeInsets.all(2),
                  child: isSel ? Container(decoration: const BoxDecoration(color: AppTheme.greenXl, shape: BoxShape.circle)) : null,
                ),
                const SizedBox(width: 10),
                Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              ],
            ),
            if (price > 0)
              Text("+${price.toStringAsFixed(2).replaceAll('.', ',')} €", style: const TextStyle(color: AppTheme.greenXl, fontSize: 12, fontWeight: FontWeight.w700))
            else
              const Text("Inclus", style: TextStyle(color: AppTheme.greenXl, fontSize: 12, fontWeight: FontWeight.w700)),
          ],
        ),
      ),
    );
  }

  Widget _buildCheckOption(
    String label,
    int sectionIndex,
    int choiceIndex,
    double price,
    int maxChoice, {
    Map<int, List<int>>? selectionMap,
  }) {
    final targetMap = selectionMap ?? _selections;
    final currentList = targetMap.putIfAbsent(sectionIndex, () => []);
    bool isSel = currentList.contains(choiceIndex);
    return GestureDetector(
      onTap: () {
        setState(() {
          if (isSel) {
            currentList.remove(choiceIndex);
          } else {
            if (currentList.length < maxChoice) {
              currentList.add(choiceIndex);
            }
          }
        });
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: isSel ? const Color(0xFF1E8B3A).withValues(alpha: 0.10) : AppTheme.surface2,
          border: Border.all(color: isSel ? AppTheme.green : AppTheme.border, width: 1.5),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Container(
                  width: 18,
                  height: 18,
                  decoration: BoxDecoration(
                    color: isSel ? AppTheme.green : Colors.transparent,
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(color: isSel ? AppTheme.green : AppTheme.muted, width: 2),
                  ),
                  child: isSel ? const Center(child: Icon(Icons.check, size: 12, color: Colors.white)) : null,
                ),
                const SizedBox(width: 10),
                Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              ],
            ),
            if (price > 0)
              Text("+${price.toStringAsFixed(2).replaceAll('.', ',')} €", style: const TextStyle(color: AppTheme.greenXl, fontSize: 12, fontWeight: FontWeight.w700))
          ],
        ),
      ),
    );
  }

  Widget _buildUnavailableOption(String label, double price) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppTheme.surface.withValues(alpha: 0.5),
        border: Border.all(color: AppTheme.border, width: 1.5),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: AppTheme.border2, width: 2),
                  color: AppTheme.border2,
                ),
              ),
              const SizedBox(width: 10),
              Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppTheme.muted, decoration: TextDecoration.lineThrough)),
            ],
          ),
          const Text("Épuisé", style: TextStyle(color: Colors.redAccent, fontSize: 12, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}
