import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:openfood_models/openfood_models.dart';
import '../firebase_options.dart';
import '../screens/order_detail_screen.dart';

/// Gestionnaire background/app fermée requis en top-level par firebase_messaging.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
    }
    debugPrint('📩 Notification FCM reçue en arrière-plan : ${message.messageId} (${message.data})');
  } catch (e) {
    debugPrint('Erreur firebaseMessagingBackgroundHandler: $e');
  }
}

class NotificationService {
  static final NotificationService _instance = NotificationService._internal();
  static NotificationService get instance => _instance;

  static final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

  static const String androidChannelId = 'openfood_channel';
  static const String androidChannelName = 'OpenFood Notifications';
  static const String androidChannelDescription = 'Notifications de nouvelles commandes et suivi en temps réel';

  final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin = FlutterLocalNotificationsPlugin();
  final FirebaseMessaging _firebaseMessaging = FirebaseMessaging.instance;

  NotificationService._internal();

  bool _isInitialized = false;
  bool _initialMessageHandled = false;
  StreamSubscription<User?>? _authSubscription;
  StreamSubscription<String>? _tokenRefreshSubscription;
  StreamSubscription<RemoteMessage>? _foregroundSubscription;
  StreamSubscription<RemoteMessage>? _openedAppSubscription;

  Future<void> initialize() async {
    if (kIsWeb) return;

    if (_isInitialized) {
      await syncCurrentToken();
      return;
    }
    _isInitialized = true;

    try {
      final settings = await _firebaseMessaging.requestPermission(
        alert: true,
        announcement: false,
        badge: true,
        carPlay: false,
        criticalAlert: false,
        provisional: false,
        sound: true,
      );
      debugPrint('FCM Authorization status: ${settings.authorizationStatus}');

      await _firebaseMessaging.setForegroundNotificationPresentationOptions(
        alert: true,
        badge: true,
        sound: true,
      );

      const AndroidInitializationSettings initializationSettingsAndroid =
          AndroidInitializationSettings('@mipmap/ic_launcher');
      const DarwinInitializationSettings initializationSettingsDarwin = DarwinInitializationSettings(
        requestSoundPermission: true,
        requestBadgePermission: true,
        requestAlertPermission: true,
      );
      const InitializationSettings initializationSettings = InitializationSettings(
        android: initializationSettingsAndroid,
        iOS: initializationSettingsDarwin,
      );

      await flutterLocalNotificationsPlugin.initialize(
        settings: initializationSettings,
        onDidReceiveNotificationResponse: (NotificationResponse response) {
          final orderId = response.payload?.trim() ?? '';
          if (orderId.isNotEmpty) {
            unawaited(openOrderFromNotification(orderId));
          }
        },
      );

      final androidPlugin = flutterLocalNotificationsPlugin
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      if (androidPlugin != null) {
        await androidPlugin.createNotificationChannel(
          const AndroidNotificationChannel(
            androidChannelId,
            androidChannelName,
            description: androidChannelDescription,
            importance: Importance.max,
            playSound: true,
            enableVibration: true,
          ),
        );
        await androidPlugin.requestNotificationsPermission();
      }

      _foregroundSubscription ??= FirebaseMessaging.onMessage.listen(_handleForegroundMessage);
      _openedAppSubscription ??= FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
        _handleNotificationNavigation(message.data);
      });

      _authSubscription ??= FirebaseAuth.instance.authStateChanges().listen((User? user) {
        if (user != null) {
          unawaited(syncCurrentToken());
        }
      });

      _tokenRefreshSubscription ??= _firebaseMessaging.onTokenRefresh.listen((newToken) {
        unawaited(_saveTokenToFirestore(newToken));
      });

      await syncCurrentToken();
      await _checkInitialMessage();
    } catch (e) {
      _isInitialized = false;
      debugPrint('Erreur NotificationService.initialize: $e');
    }
  }

  void _handleForegroundMessage(RemoteMessage message) {
    debugPrint('Notification reçue en premier plan: ${message.messageId}');
    final title = message.notification?.title ?? message.data['title']?.toString();
    final body = message.notification?.body ?? message.data['body']?.toString();
    final orderId = message.data['orderId']?.toString();

    // Sur iOS, setForegroundNotificationPresentationOptions affiche déjà les notifications contenant `notification`.
    // On affiche la notification locale sur Android, ou si c'est un message purement `data`.
    final bool shouldShowLocal =
        defaultTargetPlatform == TargetPlatform.android || message.notification == null;

    if (shouldShowLocal && title != null && title.isNotEmpty) {
      unawaited(
        _showNotification(
          id: message.hashCode,
          title: title,
          body: body ?? '',
          payload: orderId,
        ),
      );
    }
  }

  Future<void> _checkInitialMessage() async {
    if (_initialMessageHandled) return;
    _initialMessageHandled = true;
    try {
      final initialMessage = await _firebaseMessaging.getInitialMessage();
      if (initialMessage != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _handleNotificationNavigation(initialMessage.data);
        });
      }
    } catch (e) {
      debugPrint('Erreur getInitialMessage: $e');
    }
  }

  void _handleNotificationNavigation(Map<String, dynamic> data) {
    final orderId = data['orderId']?.toString().trim() ?? '';
    if (orderId.isEmpty) return;
    unawaited(openOrderFromNotification(orderId));
  }

  Future<void> openOrderFromNotification(String orderId) async {
    final cleanId = orderId.trim();
    if (cleanId.isEmpty) return;
    try {
      final doc = await FirebaseFirestore.instance.collection('orders').doc(cleanId).get();
      if (!doc.exists) return;
      final order = OrderModel.fromFirestore(doc);

      for (int attempt = 0; attempt < 5; attempt++) {
        final nav = navigatorKey.currentState;
        if (nav != null) {
          nav.push(
            MaterialPageRoute(
              builder: (_) => OrderDetailScreen(initialOrder: order),
            ),
          );
          return;
        }
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
    } catch (e) {
      debugPrint('Impossible d\'ouvrir la commande depuis la notification ($cleanId): $e');
    }
  }

  Future<void> syncCurrentToken() async {
    if (kIsWeb) return;
    try {
      final token = await _firebaseMessaging.getToken();
      if (token != null && token.trim().isNotEmpty) {
        await _saveTokenToFirestore(token.trim());
      }
    } catch (e) {
      debugPrint('Erreur lors de la récupération du token FCM: $e');
    }
  }

  Future<void> _saveTokenToFirestore(String token) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || token.trim().isEmpty) return;
    try {
      await FirebaseFirestore.instance.collection('users').doc(user.uid).set(
        {
          'fcmToken': token,
          'fcmTokens': FieldValue.arrayUnion([token]),
          'fcmTokenUpdatedAt': FieldValue.serverTimestamp(),
          'fcmPlatform': defaultTargetPlatform.name,
        },
        SetOptions(merge: true),
      );
      debugPrint('Token FCM synchronisé pour ${user.uid}');
    } catch (e) {
      debugPrint('Erreur lors de la sauvegarde du token: $e');
    }
  }

  Future<void> _showNotification({
    required int id,
    required String title,
    required String body,
    String? payload,
  }) async {
    const AndroidNotificationDetails androidPlatformChannelSpecifics = AndroidNotificationDetails(
      androidChannelId,
      androidChannelName,
      channelDescription: androidChannelDescription,
      importance: Importance.max,
      priority: Priority.high,
      playSound: true,
      enableVibration: true,
      icon: '@mipmap/ic_launcher',
      color: Color(0xFF2E8B57),
    );

    const DarwinNotificationDetails darwinPlatformChannelSpecifics = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    );

    const NotificationDetails platformChannelSpecifics = NotificationDetails(
      android: androidPlatformChannelSpecifics,
      iOS: darwinPlatformChannelSpecifics,
    );

    await flutterLocalNotificationsPlugin.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: platformChannelSpecifics,
      payload: payload,
    );
  }

  void startListeningToOrders() {}

  void stopListening() {
    _authSubscription?.cancel();
    _authSubscription = null;
    _tokenRefreshSubscription?.cancel();
    _tokenRefreshSubscription = null;
    _foregroundSubscription?.cancel();
    _foregroundSubscription = null;
    _openedAppSubscription?.cancel();
    _openedAppSubscription = null;
    _isInitialized = false;
  }
}
