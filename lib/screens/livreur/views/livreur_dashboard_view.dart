import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../core/theme.dart';
import '../../../main.dart';
import '../../../utils/string_extensions.dart';
import 'package:openfood_models/openfood_models.dart';
import '../../../services/app_version_service.dart';
import '../../../services/order_service.dart';
import '../../../services/auth_service.dart';
import '../../../utils/maps_launcher.dart';
import '../../../utils/ui_feedback.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:geolocator/geolocator.dart';
import 'package:audioplayers/audioplayers.dart';

class LivreurDashboardView extends StatefulWidget {
  const LivreurDashboardView({super.key});

  @override
  State<LivreurDashboardView> createState() => _LivreurDashboardViewState();
}

class _LivreurDashboardViewState extends State<LivreurDashboardView> {
  bool _isOnline = false;
  Position? _currentPosition;
  final Map<String, Map<String, dynamic>> _restaurantsCache = {};
  
  int _lastAvailableCount = 0;
  String? _lastActiveOrderId;
  String? _completingOrderId;
  final AudioPlayer _audioPlayer = AudioPlayer();
  StreamSubscription<DocumentSnapshot>? _driverDocSub;
  Timer? _heartbeatTimer;
  DateTime? _onlineSinceLocal;

  @override
  void initState() {
    super.initState();
    _loadRestaurants();
    _listenToDriverOnlineState();
  }

  @override
  void dispose() {
    _driverDocSub?.cancel();
    _heartbeatTimer?.cancel();
    _audioPlayer.dispose();
    super.dispose();
  }

  void _listenToDriverOnlineState() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || uid.isEmpty) return;
    _driverDocSub = FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .snapshots()
        .listen((snap) {
      if (!mounted || !snap.exists || snap.data() == null) return;
      final data = snap.data()!;
      final remoteOnline = data['isOnline'] == true;
      final rawSince = data['onlineSince'];
      final DateTime? remoteSince = rawSince is Timestamp ? rawSince.toDate() : null;

      if (remoteOnline && !_isOnline) {
        setState(() {
          _isOnline = true;
          _onlineSinceLocal = remoteSince ?? DateTime.now();
        });
        _startHeartbeat();
      } else if (!remoteOnline && _isOnline) {
        _stopHeartbeat();
        setState(() {
          _isOnline = false;
          _onlineSinceLocal = null;
        });
        final reason = (data['disconnectReason'] ?? '').toString().trim();
        UiFeedback.showWarning(
          context,
          reason.isNotEmpty
              ? 'Passé hors ligne par l’admin : $reason'
              : 'Vous avez été passé hors ligne par l’administration.',
        );
      } else if (remoteSince != null) {
        _onlineSinceLocal = remoteSince;
      }
    });
  }

  void _startHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      _sendDriverHeartbeat();
    });
  }

  void _stopHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
  }

  Future<void> _sendDriverHeartbeat() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || uid.isEmpty || !_isOnline) return;
    try {
      Position? pos;
      try {
        pos = await Geolocator.getCurrentPosition(
          desiredAccuracy: LocationAccuracy.medium,
          timeLimit: const Duration(seconds: 4),
        );
      } catch (_) {}
      if (pos != null) {
        _currentPosition = pos;
      }
      await FirebaseFirestore.instance.collection('users').doc(uid).set(
        {
          'lastSeenAt': FieldValue.serverTimestamp(),
          if (pos != null) 'lastLat': pos.latitude,
          if (pos != null) 'lastLng': pos.longitude,
          'appVersion': AppVersionService.currentVersion,
          'appBuildNumber': AppVersionService.currentBuildNumber,
          'appPlatform': defaultTargetPlatform.name,
        },
        SetOptions(merge: true),
      );
    } catch (_) {}
  }

  Future<void> _persistOnlineState(bool online, {Position? pos, String endedBy = 'driver'}) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || uid.isEmpty) return;
    try {
      final userRef = FirebaseFirestore.instance.collection('users').doc(uid);
      if (online) {
        await userRef.set(
          {
            'isOnline': true,
            'onlineSince': FieldValue.serverTimestamp(),
            'lastSeenAt': FieldValue.serverTimestamp(),
            if (pos != null) 'lastLat': pos.latitude,
            if (pos != null) 'lastLng': pos.longitude,
            'appVersion': AppVersionService.currentVersion,
            'appBuildNumber': AppVersionService.currentBuildNumber,
            'appPlatform': defaultTargetPlatform.name,
          },
          SetOptions(merge: true),
        );
      } else {
        final now = DateTime.now();
        final started = _onlineSinceLocal;
        final List<Map<String, dynamic>> sessions = [];
        try {
          final existingDoc = await userRef.get();
          final rawList = existingDoc.data()?['recentSessions'];
          if (rawList is List) {
            for (final item in rawList) {
              if (item is Map) sessions.add(Map<String, dynamic>.from(item));
            }
          }
        } catch (_) {}
        if (started != null) {
          final durationMin = now.difference(started).inMinutes.clamp(0, 1440);
          sessions.add({
            'startedAt': Timestamp.fromDate(started),
            'endedAt': Timestamp.fromDate(now),
            'durationMinutes': durationMin,
            'endedBy': endedBy,
          });
          if (sessions.length > 20) {
            sessions.removeRange(0, sessions.length - 20);
          }
        }
        await userRef.set(
          {
            'isOnline': false,
            'offlineAt': FieldValue.serverTimestamp(),
            'lastSeenAt': FieldValue.serverTimestamp(),
            if (sessions.isNotEmpty) 'recentSessions': sessions,
          },
          SetOptions(merge: true),
        );
      }
    } catch (e) {
      debugPrint('Erreur mise à jour statut en ligne livreur: $e');
    }
  }

  Future<void> _loadRestaurants() async {
    try {
      final snap = await FirebaseFirestore.instance.collection('restaurants').get();
      if (mounted) {
        setState(() {
          for (var doc in snap.docs) {
            _restaurantsCache[doc.data()['name'] ?? ''] = doc.data();
          }
        });
      }
    } catch (_) {}
  }

  Future<void> _toggleOnline() async {
    if (_isOnline) {
      _stopHeartbeat();
      await _persistOnlineState(false);
      if (mounted) {
        setState(() {
          _isOnline = false;
          _onlineSinceLocal = null;
        });
      }
      return;
    }
    
    bool serviceEnabled;
    LocationPermission permission;

    serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      if (mounted) UiFeedback.showError(context, 'Les services de localisation sont désactivés.');
      return;
    }

    permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        if (mounted) UiFeedback.showError(context, 'Permission de localisation refusée.');
        return;
      }
    }

    if (permission == LocationPermission.deniedForever) {
      if (mounted) UiFeedback.showError(context, 'Permission de localisation refusée de façon permanente.');
      return;
    }

    try {
      Position? position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
        timeLimit: const Duration(seconds: 5),
      );
      setState(() {
        _currentPosition = position;
        _isOnline = true;
        _onlineSinceLocal = DateTime.now();
      });
      _startHeartbeat();
      await _persistOnlineState(true, pos: position);
    } catch (e) {
      // Fallback
      Position? position = await Geolocator.getLastKnownPosition();
      if (position != null) {
        setState(() {
          _currentPosition = position;
          _isOnline = true;
          _onlineSinceLocal = DateTime.now();
        });
        _startHeartbeat();
        await _persistOnlineState(true, pos: position);
      } else {
        if (mounted) UiFeedback.showError(context, 'Impossible d\'obtenir la position GPS.');
      }
    }
  }

  double _calculateDistance(OrderModel order) {
    if (_currentPosition == null) return double.infinity;
    final rData = _restaurantsCache[order.restaurantName];
    if (rData == null || rData['lat'] == null || rData['lng'] == null) return double.infinity;
    
    final double rLat = (rData['lat'] as num).toDouble();
    final double rLng = (rData['lng'] as num).toDouble();
    
    const double p = 0.017453292519943295;
    final a = 0.5 - math.cos((rLat - _currentPosition!.latitude) * p)/2 + 
              math.cos(_currentPosition!.latitude * p) * math.cos(rLat * p) * 
              (1 - math.cos((rLng - _currentPosition!.longitude) * p))/2;
    return 12742 * math.asin(math.sqrt(a));
  }

  void _checkAlerts(List<OrderModel> availableOrders) {
    if (availableOrders.length > _lastAvailableCount) {
      //_audioPlayer.play(AssetSource('sounds/notification.mp3'));
      if (mounted) {
        UiFeedback.showSuccess(
          context,
          "Nouvelle commande disponible à proximité !",
          duration: const Duration(seconds: 3),
        );
      }
    }
    _lastAvailableCount = availableOrders.length;
  }

  void _checkActiveOrderAlert(OrderModel? activeOrder) {
    if (activeOrder != null && _lastActiveOrderId != activeOrder.id) {
      _lastActiveOrderId = activeOrder.id;
      //_audioPlayer.play(AssetSource('sounds/notification.mp3'));
      if (mounted) {
        UiFeedback.showInfo(
          context,
          "Une commande vous a été assignée !",
          duration: const Duration(seconds: 5),
        );
      }
    } else if (activeOrder == null) {
      if (_lastActiveOrderId != null && _lastActiveOrderId != _completingOrderId && mounted) {
        UiFeedback.showWarning(
          context,
          "Votre livraison en cours a été réaffectée ou annulée par l'administration.",
          duration: const Duration(seconds: 6),
        );
      }
      _lastActiveOrderId = null;
      _completingOrderId = null;
    }
  }

  void _acceptOrder(String orderId) {
    final driverId = FirebaseAuth.instance.currentUser?.uid ?? 'unknown_driver';
    OrderService.assignDriver(orderId, driverId);
  }

  void _finishOrder(OrderModel order) {
    _completingOrderId = order.id;
    OrderService.completeDelivery(order);
  }

  Future<void> _navigateToRestaurant(String restaurantName) async {
    try {
      final snap = await FirebaseFirestore.instance
          .collection('restaurants')
          .where('name', isEqualTo: restaurantName)
          .limit(1)
          .get();
      if (snap.docs.isNotEmpty) {
        final data = snap.docs.first.data();
        if (data.containsKey('lat') && data.containsKey('lng')) {
          await MapsLauncher.openMaps(lat: (data['lat'] as num).toDouble(), lng: (data['lng'] as num).toDouble());
          return;
        }
      }
      if (mounted) {
        UiFeedback.showError(context, "Coordonnées du restaurant introuvables.");
      }
    } catch (e) {
      debugPrint("Err Nav: $e");
    }
  }

  void _navigateToClient(OrderModel order) {
    if (order.customerLat != null && order.customerLng != null) {
      MapsLauncher.openMaps(lat: order.customerLat!, lng: order.customerLng!);
    } else {
      UiFeedback.showWarning(context, "Le client n'a pas fourni de position GPS exacte.");
    }
  }

  @override
  Widget build(BuildContext context) {
    final driverId = FirebaseAuth.instance.currentUser?.uid ?? 'unknown_driver';

    return Scaffold(
      backgroundColor: AppTheme.bg,
      appBar: AppBar(
        backgroundColor: AppTheme.bg,
        elevation: 0,
        title: const Text(
          "OpenFood Hub",
          style: TextStyle(fontFamily: 'Bricolage Grotesque', fontSize: 20, fontWeight: FontWeight.w800, color: AppTheme.cream),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout, color: AppTheme.muted),
            onPressed: () async {
              _stopHeartbeat();
              await _persistOnlineState(false);
              await AuthService().signOut();
              if (context.mounted) {
                Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
                  MaterialPageRoute(
                    builder: (_) => const AuthGate(initialClientIndex: 4),
                  ),
                  (route) => false,
                );
              }
            },
          )
        ],
      ),
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildHeader(),
            const SizedBox(height: 24),
            
            if (!_isOnline)
              const Padding(
                padding: EdgeInsets.only(top: 40),
                child: Center(
                  child: Text(
                    "Passez en ligne pour recevoir\ndes propositions de livraison.",
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppTheme.muted, fontSize: 14, height: 1.5),
                  ),
                ),
              )
            else
              StreamBuilder<List<OrderModel>>(
                stream: OrderService.getMyDeliveriesStream(driverId),
                builder: (context, activeSnap) {
                  if (activeSnap.connectionState == ConnectionState.waiting) {
                    return const Center(child: CircularProgressIndicator(color: AppTheme.greenXl));
                  }

                  if (activeSnap.hasData) {
                    final activeOrders = activeSnap.data!.where((o) => o.status == 2).toList();
                    if (activeOrders.isNotEmpty) {
                      final activeOrder = activeOrders.first;
                      WidgetsBinding.instance.addPostFrameCallback((_) => _checkActiveOrderAlert(activeOrder));
                      return _buildActiveDeliveryUI(activeOrder);
                    } else {
                      WidgetsBinding.instance.addPostFrameCallback((_) => _checkActiveOrderAlert(null));
                    }
                  } else {
                    WidgetsBinding.instance.addPostFrameCallback((_) => _checkActiveOrderAlert(null));
                  }

                  return StreamBuilder<List<OrderModel>>(
                    stream: OrderService.getAvailableDeliveriesStream(),
                    builder: (context, availSnap) {
                      if (availSnap.connectionState == ConnectionState.waiting) {
                        return const Center(child: CircularProgressIndicator(color: AppTheme.greenXl));
                      }
                      
                      final availableOrders = List<OrderModel>.from(availSnap.data ?? []);
                      WidgetsBinding.instance.addPostFrameCallback((_) => _checkAlerts(availableOrders));

                      // Tri par distance (les plus proches d'abord)
                      availableOrders.sort((a, b) => _calculateDistance(a).compareTo(_calculateDistance(b)));

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text("Nouvelles opportunités", style: TextStyle(fontFamily: 'Bricolage Grotesque', fontSize: 18, fontWeight: FontWeight.w800, color: AppTheme.cream)),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                    decoration: BoxDecoration(color: const Color(0xFF0EA5E9).withValues(alpha: 0.15), borderRadius: BorderRadius.circular(99)),
                                    child: const Row(
                                      children: [
                                        Icon(Icons.wifi_tethering, color: Color(0xFF0EA5E9), size: 14),
                                        SizedBox(width: 6),
                                        Text("Recherche...", style: TextStyle(color: Color(0xFF0EA5E9), fontSize: 11, fontWeight: FontWeight.w800)),
                                      ],
                                    ),
                                  ).animate().shimmer(duration: 2000.ms),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                          if (availableOrders.isEmpty)
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 40),
                              child: Center(
                                child: Text("Aucune livraison disponible.\nLes cuisines préparent !", textAlign: TextAlign.center, style: TextStyle(color: AppTheme.muted2)),
                              ),
                            )
                          else
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 20),
                              child: Column(
                                children: availableOrders.map((o) => _buildOfferCard(o)).toList(),
                              ),
                            ),
                        ],
                      );
                    },
                  );
                },
              ),
              
            const SizedBox(height: 100),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 10, 20, 10),
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: AppTheme.border2, width: 1.5),
        boxShadow: _isOnline
            ? [BoxShadow(color: const Color(0xFF0EA5E9).withValues(alpha: 0.2), blurRadius: 40, spreadRadius: 0, offset: const Offset(0, 10))]
            : [],
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text("Votre Service", style: TextStyle(color: AppTheme.muted2, fontSize: 14, fontWeight: FontWeight.w700, letterSpacing: 1.2)),
              if (_isOnline)
                 Container(width: 10, height: 10, decoration: const BoxDecoration(color: Color(0xFF0EA5E9), shape: BoxShape.circle)).animate(onPlay: (c) => c.repeat()).fade(duration: 800.ms, curve: Curves.easeInOut),
            ],
          ),
          const SizedBox(height: 24),
          GestureDetector(
            onTap: _toggleOnline,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 400),
              curve: Curves.fastOutSlowIn,
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 18),
              decoration: BoxDecoration(
                gradient: _isOnline
                    ? const LinearGradient(colors: [Color(0xFF0284C7), Color(0xFF0EA5E9)]) // Bleu dynamique
                    : const LinearGradient(colors: [AppTheme.surface3, AppTheme.surface2]), // Gris mat
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: _isOnline ? Colors.transparent : AppTheme.border),
                boxShadow: _isOnline
                    ? [const BoxShadow(color: Color(0xFF0EA5E9), blurRadius: 20, offset: Offset(0, 8), spreadRadius: -5)]
                    : [],
              ),
              child: Center(
                child: Text(
                  _isOnline ? "EN LIGNE - PRÊT À LIVRER" : "PASSER EN LIGNE",
                  style: TextStyle(fontFamily: 'Bricolage Grotesque', color: _isOnline ? Colors.white : AppTheme.muted, fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: 1),
                ),
              ),
            ),
          ),
        ],
      ),
    ).animate().slideY(begin: -0.1, duration: 400.ms, curve: Curves.easeOutCubic).fade();
  }

  Widget _buildOfferCard(OrderModel order) {
    final double revenLivreur = DriverPayoutHelper.resolveOrderPayout(order);
    double dist = _calculateDistance(order);
    String distStr = dist == double.infinity ? "GPS Requis" : "${dist.toStringAsFixed(1)} km";

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppTheme.green.withValues(alpha: 0.5), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: AppTheme.green.withValues(alpha: 0.05),
            blurRadius: 20,
            offset: const Offset(0, 4),
          )
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text("Course N°${order.id.substring(0, 5)}", style: const TextStyle(color: AppTheme.muted2, fontSize: 11, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text("+ ${revenLivreur.toStringAsFixed(2).replaceAll('.', ',')} €", style: const TextStyle(fontFamily: 'Bricolage Grotesque', color: AppTheme.greenXl, fontSize: 22, fontWeight: FontWeight.w800)),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(color: AppTheme.surface2, borderRadius: BorderRadius.circular(12)),
                  child: Row(
                    children: [
                      const Text("⏱", style: TextStyle(fontSize: 14)),
                      const SizedBox(width: 4),
                      Text("$distStr • Prête", style: const TextStyle(color: AppTheme.muted, fontSize: 12, fontWeight: FontWeight.w700)),
                    ],
                  ),
                )
              ],
            ),
          ),
          Divider(height: 1, thickness: 1, color: AppTheme.border),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Column(
                  children: [
                    Container(width: 12, height: 12, decoration: const BoxDecoration(color: AppTheme.greenXl, shape: BoxShape.circle)),
                    Container(width: 2, height: 30, color: AppTheme.border2),
                    Container(width: 12, height: 12, decoration: const BoxDecoration(color: Color(0xFFF5820A), shape: BoxShape.circle)),
                  ],
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text("Récupération", style: TextStyle(color: AppTheme.muted2, fontSize: 10, fontWeight: FontWeight.w700)),
                      Text(order.restaurantName.formattedRestaurantName, style: const TextStyle(color: AppTheme.cream, fontSize: 14, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 18),
                      const Text("Livraison client", style: TextStyle(color: AppTheme.muted2, fontSize: 10, fontWeight: FontWeight.w700)),
                      Text(order.deliveryAddress ?? "Pas d'adresse", maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppTheme.cream, fontSize: 14, fontWeight: FontWeight.w700)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: GestureDetector(
              onTap: () => _acceptOrder(order.id),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 16),
                decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFF0284C7), Color(0xFF0EA5E9)]), borderRadius: BorderRadius.circular(16)),
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                     Icon(Icons.bolt, color: Colors.white, size: 20),
                     SizedBox(width: 8),
                     Text("Accepter la course", style: TextStyle(fontFamily: 'Bricolage Grotesque', color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
            ),
          )
        ],
      ),
    ).animate().fade().scale(begin: const Offset(0.95, 0.95), duration: 300.ms, curve: Curves.easeOutCirc);
  }

  Widget _buildActiveDeliveryUI(OrderModel order) {
    final bool isPickedUp = order.pickedUpAt != null;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Container(
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: const Color(0xFFA855F7).withValues(alpha: 0.5), width: 2),
          boxShadow: [
            BoxShadow(color: const Color(0xFFA855F7).withValues(alpha: 0.15), blurRadius: 40, spreadRadius: -5)
          ]
        ),
        child: Column(
          children: [
             Padding(
               padding: const EdgeInsets.all(24.0),
               child: Column(
                 children: [
                   Container(
                     padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                     decoration: BoxDecoration(color: const Color(0xFFA855F7).withValues(alpha: 0.1), borderRadius: BorderRadius.circular(99)),
                     child: const Text("COURSE EN COURS", style: TextStyle(color: Color(0xFFD8B4FE), fontWeight: FontWeight.w900, letterSpacing: 1.5, fontSize: 12)),
                   ).animate().shimmer(duration: 1500.ms, color: Colors.white),
                   const SizedBox(height: 28),
                   
                   _buildStageRow("1. RÉCUPÉRATION", order.restaurantName.formattedRestaurantName, Icons.storefront, const Color(0xFF0EA5E9), () => _navigateToRestaurant(order.restaurantName)),
                   
                   Padding(
                     padding: const EdgeInsets.only(left: 28),
                     child: Container(
                       height: 30,
                       width: 2,
                       color: AppTheme.border2,
                     ),
                   ),
                   
                   _buildStageRow("2. LIVRAISON", order.deliveryAddress ?? "GPS Requis", Icons.person_pin_circle, const Color(0xFFA855F7), () => _navigateToClient(order)),

                   if (order.customerPhone != null || order.customerName != null)
                     Padding(
                       padding: const EdgeInsets.only(top: 16),
                       child: Container(
                         padding: const EdgeInsets.all(12),
                         decoration: BoxDecoration(color: AppTheme.surface3, borderRadius: BorderRadius.circular(12)),
                         child: Row(
                           mainAxisAlignment: MainAxisAlignment.center,
                           children: [
                             if (order.customerPhone != null) ...[
                               const Icon(Icons.phone, color: AppTheme.muted2, size: 16),
                               const SizedBox(width: 8),
                               Text(order.customerPhone!, style: const TextStyle(color: AppTheme.cream, fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: 1)),
                             ],
                             if (order.customerPhone != null && order.customerName != null)
                               const Text(" - ", style: TextStyle(color: AppTheme.muted2, fontSize: 16)),
                             if (order.customerName != null)
                               Expanded(
                                 child: Text(
                                   order.customerName!, 
                                   style: const TextStyle(color: AppTheme.cream, fontSize: 16, fontWeight: FontWeight.w600),
                                   overflow: TextOverflow.ellipsis,
                                 ),
                               ),
                           ],
                         )
                       ),
                     ),
                 ],
               ),
             ),
             
             GestureDetector(
                onTap: () {
                  if (!isPickedUp) {
                    OrderService.markOrderPickedUp(order.id);
                  } else {
                    _finishOrder(order);
                  }
                },
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  decoration: BoxDecoration(
                    gradient: !isPickedUp
                        ? const LinearGradient(colors: [Color(0xFF0EA5E9), Color(0xFF2E8FE8)])
                        : const LinearGradient(colors: [Color(0xFF9333EA), Color(0xFFA855F7)]),
                    borderRadius: const BorderRadius.only(bottomLeft: Radius.circular(26), bottomRight: Radius.circular(26)),
                  ),
                  child: Center(
                    child: Text(
                      !isPickedUp ? "J'AI RÉCUPÉRÉ LA COMMANDE" : "VALIDER LA LIVRAISON",
                      style: const TextStyle(fontFamily: 'Bricolage Grotesque', color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900, letterSpacing: 1),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ).animate().slideY(begin: 0.1, duration: 300.ms).fade();
  }

  Widget _buildStageRow(String overline, String title, IconData icon, Color accent, VoidCallback onNav) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: accent.withValues(alpha: 0.1), shape: BoxShape.circle),
          child: Icon(icon, color: accent),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(overline, style: const TextStyle(color: AppTheme.muted2, fontSize: 11, fontWeight: FontWeight.w700)),
              Text(title, style: const TextStyle(color: AppTheme.cream, fontSize: 16, fontWeight: FontWeight.bold)),
            ],
          ),
        ),
        IconButton(
          icon: const Icon(Icons.navigation, color: Colors.white),
          style: IconButton.styleFrom(backgroundColor: accent),
          onPressed: onNav,
        ),
      ],
    );
  }
}
