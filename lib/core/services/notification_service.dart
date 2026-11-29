import 'dart:async';

import 'package:padel/core/constants/app_constants.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

class NotificationService {
  static final NotificationService _instance = NotificationService._internal();
  factory NotificationService() => _instance;
  NotificationService._internal();

  final FirebaseMessaging _messaging = FirebaseMessaging.instance;
  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  /// Screens to open because the user tapped a notification. The Cloud
  /// Functions put the target screen in the push's `route` data field.
  final _tapRoutes = StreamController<String>.broadcast();
  Stream<String> get onNotificationTap => _tapRoutes.stream;

  /// Route from the notification that launched the app from a closed state.
  /// Read once with [takeLaunchRoute].
  String? _launchRoute;
  String? takeLaunchRoute() {
    final route = _launchRoute;
    _launchRoute = null;
    return route;
  }

  /// New FCM tokens (Firebase rotates them occasionally).
  Stream<String> get onTokenRefresh => _messaging.onTokenRefresh;

  static String? _routeFrom(Map<String, dynamic> data) {
    final route = data['route'];
    return route is String && route.startsWith('/') ? route : null;
  }

  static const AndroidNotificationChannel _channel = AndroidNotificationChannel(
    'padel_bookings',
    'Padel Bookings',
    description: 'Booking confirmations and reminders',
    importance: Importance.high,
  );

  /// Call once after Firebase.initializeApp()
  Future<void> init({void Function(String token)? onTokenRefresh}) async {
    // Request permission (iOS / Android 13+)
    await _messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );

    // Initialize local notifications
    const initSettingsAndroid = AndroidInitializationSettings('@mipmap/ic_launcher');
    const initSettingsIOS = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    const initSettings = InitializationSettings(
      android: initSettingsAndroid,
      iOS: initSettingsIOS,
    );
    await _localNotifications.initialize(
      initSettings,
      // Tapped a notification we showed while the app was open.
      onDidReceiveNotificationResponse: (response) {
        final route = response.payload;
        if (route != null && route.startsWith('/')) _tapRoutes.add(route);
      },
    );

    // Create Android notification channel
    await _localNotifications
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(_channel);

    // Handle foreground FCM messages — the OS doesn't show them while the
    // app is open, so show them ourselves.
    FirebaseMessaging.onMessage.listen((message) {
      final notification = message.notification;
      if (notification != null) {
        _showLocalNotification(
          title: notification.title ?? AppConstants.appName,
          body: notification.body ?? '',
          id: message.messageId.hashCode,
          payload: _routeFrom(message.data),
        );
      }
    });

    // Tapped a push while the app was in the background.
    FirebaseMessaging.onMessageOpenedApp.listen((message) {
      final route = _routeFrom(message.data);
      if (route != null) _tapRoutes.add(route);
    });

    // Tapped a push while the app was closed — it launched the app.
    final initial = await _messaging.getInitialMessage();
    if (initial != null) _launchRoute = _routeFrom(initial.data);

    // Get and expose FCM token
    final token = await _messaging.getToken();
    if (token != null && onTokenRefresh != null) {
      onTokenRefresh(token);
    }

    _messaging.onTokenRefresh.listen((newToken) {
      if (onTokenRefresh != null) onTokenRefresh(newToken);
    });
  }

  /// Show an immediate local notification (e.g. on booking confirmation).
  Future<void> showBookingConfirmation({
    required String venueName,
    required String date,
    required String time,
  }) async {
    await _showLocalNotification(
      title: 'Booking Confirmed!',
      body: '$venueName on $date at $time',
    );
  }

  Future<void> _showLocalNotification({
    required String title,
    required String body,
    int id = 0,
    String? payload,
  }) async {
    final androidDetails = AndroidNotificationDetails(
      _channel.id,
      _channel.name,
      channelDescription: _channel.description,
      importance: Importance.high,
      priority: Priority.high,
      color: const Color(0xFFE63946),
    );
    const iosDetails = DarwinNotificationDetails();
    final details = NotificationDetails(android: androidDetails, iOS: iosDetails);

    await _localNotifications.show(id, title, body, details, payload: payload);
  }

  /// Get current FCM token.
  Future<String?> getToken() => _messaging.getToken();
}
