import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../core/theme.dart';
import '../../services/app_version_service.dart';
import '../../services/notification_service.dart';
import 'views/livreur_dashboard_view.dart';
import 'views/livreur_history_view.dart';
import 'views/livreur_profile_view.dart';
import 'views/livreur_map_view.dart';

class LivreurHomeScreen extends StatefulWidget {
  const LivreurHomeScreen({super.key});

  @override
  State<LivreurHomeScreen> createState() => _LivreurHomeScreenState();
}

class _LivreurHomeScreenState extends State<LivreurHomeScreen> {
  int _currentIndex = 0;
  StreamSubscription<DocumentSnapshot>? _forceSignOutSub;
  final DateTime _mountedAt = DateTime.now();

  @override
  void initState() {
    super.initState();
    NotificationService.instance.initialize();
    _syncAppVersionAndListenSignOut();
  }

  @override
  void dispose() {
    _forceSignOutSub?.cancel();
    super.dispose();
  }

  void _syncAppVersionAndListenSignOut() {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    final ref = FirebaseFirestore.instance.collection('users').doc(user.uid);
    ref.set(
      {
        'appVersion': AppVersionService.currentVersion,
        'appBuildNumber': AppVersionService.currentBuildNumber,
        'appPlatform': defaultTargetPlatform.name,
        'lastSeenAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );
    _forceSignOutSub = ref.snapshots().listen((snap) async {
      if (!mounted || !snap.exists || snap.data() == null) return;
      final forceSignOutRaw = snap.data()!['forceSignOutAt'];
      if (forceSignOutRaw is Timestamp) {
        final ts = forceSignOutRaw.toDate();
        if (ts.isAfter(_mountedAt.subtract(const Duration(seconds: 5)))) {
          _forceSignOutSub?.cancel();
          try {
            await ref.set({'isOnline': false, 'offlineAt': FieldValue.serverTimestamp()}, SetOptions(merge: true));
          } catch (_) {}
          await FirebaseAuth.instance.signOut();
        }
      }
    });
  }

  final List<Widget> _pages = [
    const LivreurDashboardView(),
    const LivreurMapView(),
    const LivreurHistoryView(),
    const LivreurProfileView(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBody: true,
      body: IndexedStack(
        index: _currentIndex,
        children: _pages,
      ),
      bottomNavigationBar: Container(
        height: 80,
        decoration: BoxDecoration(
          color: const Color(0xFF080D09).withValues(alpha: 0.97),
          border: Border(top: BorderSide(color: AppTheme.border2)),
        ),
        padding: const EdgeInsets.only(top: 10, left: 10, right: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            _buildNavItem(0, "📋", "Courses"),
            _buildNavItem(1, "🗺️", "Carte"),
            _buildNavItem(2, "💰", "Gains"),
            _buildNavItem(3, "👤", "Profil"),
          ],
        ),
      ),
    );
  }

  Widget _buildNavItem(int index, String icon, String label) {
    bool isSelected = _currentIndex == index;
    return GestureDetector(
      onTap: () => setState(() => _currentIndex = index),
      behavior: HitTestBehavior.opaque,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(icon, style: TextStyle(fontSize: 22, color: isSelected ? AppTheme.greenXl : AppTheme.muted)),
          const SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(
              fontFamily: 'Plus Jakarta Sans',
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: isSelected ? AppTheme.greenXl : AppTheme.muted,
            ),
          ),
        ],
      ),
    );
  }
}
