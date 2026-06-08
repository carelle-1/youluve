import 'dart:async';
import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/endpoints.dart';
import '../firebase_options.dart';
import '../services/local_notification_service.dart';

class FirebaseService {
  static bool _initialized = false;
  static bool _tokenSyncBound = false;
  static bool _messageHandlersBound = false;
  static final List<String> _recentSenders = [];
  static int _recentMessageCount = 0;
  static Timer? _summaryTimer;

  static Future<void> initialize() async {
    if (_initialized) return;

    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
      debugPrint('[FirebaseService] Firebase initialized with default options');
    } else {
      // Reuse existing app when hot-reload/restart or another path already initialized it.
      debugPrint(
        '[FirebaseService] Reusing existing Firebase app: ${Firebase.app().name}',
      );
    }
    final app = Firebase.app();
    debugPrint(
      '[FirebaseService] projectId=${app.options.projectId}, appId=${app.options.appId}, storageBucket=${app.options.storageBucket}',
    );
    final messaging = FirebaseMessaging.instance;

    if (!kIsWeb) {
      await messaging.requestPermission(alert: true, badge: true, sound: true);
    }

    _initialized = true;
  }

  static Future<void> configureForLoggedInUser({
    void Function(Map<String, dynamic> payload)? onNotificationTap,
  }) async {
    if (!_initialized) return;

    final prefs = await SharedPreferences.getInstance();
    final accessToken = prefs.getString('access_token');
    if (accessToken == null || accessToken.isEmpty) return;

    final token = await FirebaseMessaging.instance.getToken();
    if (token != null && token.isNotEmpty) {
      try {
        await syncDeviceToken(token, accessToken: accessToken);
      } catch (_) {}
    }

    if (!_tokenSyncBound) {
      FirebaseMessaging.instance.onTokenRefresh.listen((newToken) async {
        final refreshedPrefs = await SharedPreferences.getInstance();
        final refreshedAccessToken = refreshedPrefs.getString('access_token');
        if (refreshedAccessToken == null || refreshedAccessToken.isEmpty)
          return;
        try {
          await syncDeviceToken(newToken, accessToken: refreshedAccessToken);
        } catch (_) {}
      });
      _tokenSyncBound = true;
    }

    await LocalNotificationService.init(
      onSelect: (payload) {
        if (onNotificationTap == null) return;
        if (payload == null || payload.isEmpty) {
          onNotificationTap(<String, dynamic>{});
          return;
        }
        try {
          final data = jsonDecode(payload);
          if (data is Map<String, dynamic>) {
            onNotificationTap(data);
          } else {
            onNotificationTap(<String, dynamic>{});
          }
        } catch (_) {
          onNotificationTap(<String, dynamic>{});
        }
      },
    );

    _bindMessageHandlers(onNotificationTap);
  }

  static Future<void> syncDeviceToken(
    String token, {
    required String accessToken,
  }) async {
    final platform = defaultTargetPlatform.name;
    await http.post(
      Uri.parse(Endpoints.fcmDeviceToken),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $accessToken',
      },
      body: json.encode({'token': token, 'platform': platform}),
    );
  }

  static Future<void> unregisterCurrentToken() async {
    if (!_initialized) return;
    final prefs = await SharedPreferences.getInstance();
    final accessToken = prefs.getString('access_token');
    if (accessToken == null || accessToken.isEmpty) return;

    final token = await FirebaseMessaging.instance.getToken();
    if (token == null || token.isEmpty) return;

    try {
      await http.delete(
        Uri.parse(Endpoints.fcmDeviceToken),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $accessToken',
        },
        body: json.encode({'token': token}),
      );
    } catch (_) {}
  }

  static void _bindMessageHandlers(
    void Function(Map<String, dynamic> payload)? onNotificationTap,
  ) {
    if (_messageHandlersBound) return;
    FirebaseMessaging.onMessage.listen((message) async {
      await handleIncomingMessage(message);
    });
    FirebaseMessaging.onMessageOpenedApp.listen((message) {
      final payload = _payloadFromMessage(message);
      if (onNotificationTap != null) onNotificationTap(payload);
    });
    FirebaseMessaging.instance.getInitialMessage().then((message) {
      if (message == null) return;
      final payload = _payloadFromMessage(message);
      if (onNotificationTap != null) onNotificationTap(payload);
    });
    _messageHandlersBound = true;
  }

  static Map<String, dynamic> _payloadFromMessage(RemoteMessage message) {
    final data = Map<String, dynamic>.from(message.data);
    final senderName = _extractSenderName(message);
    if (senderName.isNotEmpty) data['sender_name'] = senderName;
    return data;
  }

  static String _extractSenderName(RemoteMessage message) {
    final data = message.data;
    final candidates = [
      data['sender_name'],
      data['senderName'],
      data['from_name'],
      message.notification?.title,
    ];
    for (final c in candidates) {
      final value = c?.toString().trim();
      if (value != null && value.isNotEmpty) return value;
    }
    return '';
  }

  static Future<void> handleIncomingMessage(RemoteMessage message) async {
    if (!_initialized) return;
    if (message.notification != null) {
      // If the system already shows a notification (background), avoid duplicates.
      // Still update in-app summary for foreground.
    }
    final sender = _extractSenderName(message);
    if (sender.isEmpty) return;
    _recentSenders.add(sender);
    _recentMessageCount += 1;
    _summaryTimer?.cancel();
    _summaryTimer = Timer(Duration(seconds: 45), () {
      _recentSenders.clear();
      _recentMessageCount = 0;
    });

    final payload = jsonEncode(_payloadFromMessage(message));
    await LocalNotificationService.showChatSummary(
      senders: _recentSenders,
      totalMessages: _recentMessageCount,
      payload: payload,
    );
  }
}
