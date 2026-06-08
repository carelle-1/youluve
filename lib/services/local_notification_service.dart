import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

class LocalNotificationService {
  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  static bool _initialized = false;
  static bool _permissionGranted = false;

  // Instance pour les notifications de chat en temps réel
  static final List<String> _recentSenders = [];
  static int _recentMessageCount = 0;

  static Future<void> init({void Function(String? payload)? onSelect}) async {
    if (_initialized) return;

    tz.initializeTimeZones();

    final android = AndroidInitializationSettings('@mipmap/ic_launcher');
    final ios = DarwinInitializationSettings();
    final initSettings = InitializationSettings(android: android, iOS: ios);

    await _plugin.initialize(
      initSettings,
      onDidReceiveNotificationResponse: (response) {
        if (onSelect != null) onSelect(response.payload);
      },
    );

    // Demander la permission pour Android 13+
    await _requestNotificationPermission();

    await _plugin
        .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin>()
        ?.requestPermissions(alert: true, badge: true, sound: true);

    _initialized = true;
  }

  // Demander la permission de notification pour Android 13+
  static Future<void> _requestNotificationPermission() async {
    if (Platform.isAndroid) {
      final androidPlugin = _plugin
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
      if (androidPlugin != null) {
        try {
          final granted = await androidPlugin.requestNotificationsPermission();
          _permissionGranted = granted ?? false;
          debugPrint('[NOTIF] Permission notification accordée: $_permissionGranted');
        } catch (e) {
          debugPrint('[NOTIF] Erreur demande permission: $e');
          _permissionGranted = false;
        }
      }
    }
  }

  // Méthode publique pour vérifier et demander la permission
  static Future<bool> checkAndRequestPermission() async {
    if (!_initialized) {
      await init();
    }
    return _permissionGranted;
  }

  static Future<void> scheduleMatchReminder({
    required int matchId,
    required String partnerName,
    required DateTime scheduledAt,
  }) async {
    final when = tz.TZDateTime.from(scheduledAt, tz.local);

    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        'match_reminders',
        'Rappels questionnaires',
        channelDescription: 'Rappels pour remplir les questionnaires',
        importance: Importance.high,
        priority: Priority.high,
      ),
      iOS: DarwinNotificationDetails(),
    );

    await _plugin.zonedSchedule(
      100000 + matchId,
      'Questionnaire planifie',
      'Il est temps de repondre au questionnaire pour $partnerName.',
      when,
      details,
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
      matchDateTimeComponents: null,
    );
  }

  static Future<void> showChatSummary({
    required List<String> senders,
    required int totalMessages,
    String? payload,
  }) async {
    if (!_initialized) {
      await init();
    }
    if (senders.isEmpty || totalMessages <= 0) return;

    final unique = senders.toSet().toList();
    final lines = unique.take(5).toList();
    final summaryTitle = totalMessages == 1
        ? 'Nouveau message'
        : '$totalMessages nouveaux messages';
    final summaryBody = unique.join(', ');

    final android = AndroidNotificationDetails(
      'chat_messages',
      'Messages',
      channelDescription: 'Notifications de messages',
      importance: Importance.high,
      priority: Priority.high,
      groupKey: 'chat_messages',
      setAsGroupSummary: true,
      styleInformation: InboxStyleInformation(
        lines,
        contentTitle: summaryTitle,
        summaryText: summaryBody,
      ),
    );
    final ios = DarwinNotificationDetails();
    await _plugin.show(
      200001,
      summaryTitle,
      summaryBody,
      NotificationDetails(android: android, iOS: ios),
      payload: payload,
    );
  }

  // Méthode pour afficher une notification de nouveau message
  static Future<void> showNewMessageNotification({
    required String senderName,
    required String messagePreview,
    String? payload,
  }) async {
    debugPrint('[NOTIF] ===== DEBUT showNewMessageNotification =====');
    debugPrint('[NOTIF] senderName: $senderName');
    debugPrint('[NOTIF] messagePreview: $messagePreview');
    debugPrint('[NOTIF] payload: $payload');
    debugPrint('[NOTIF] Permission accordée: $_permissionGranted');
    
    if (!_initialized) {
      debugPrint('[NOTIF] Service non initialisé, initialisation...');
      await init();
    }

    // Vérifier la permission avant d'afficher
    if (!_permissionGranted) {
      debugPrint('[NOTIF] Permission non accordée, tentative de demande...');
      await _requestNotificationPermission();
      if (!_permissionGranted) {
        debugPrint('[NOTIF] Permission toujours non accordée, notification ignorée');
        return;
      }
    }

    // Ajouter à la liste des expéditeurs récents pour le résumé
    _recentSenders.add(senderName);
    _recentMessageCount++;

    debugPrint('[NOTIF] _recentMessageCount: $_recentMessageCount');

    // Afficher le nom de l'expéditeur comme titre et le message comme corps
    final notificationTitle = senderName.isNotEmpty ? senderName : 'Nouveau message';
    final notificationBody = messagePreview.isNotEmpty ? messagePreview : 'Vous avez un nouveau message';

    debugPrint('[NOTIF] notificationTitle: $notificationTitle');
    debugPrint('[NOTIF] notificationBody: $notificationBody');

    final android = AndroidNotificationDetails(
      'chat_messages',
      'Messages',
      channelDescription: 'Notifications de messages',
      importance: Importance.high,
      priority: Priority.high,
      styleInformation: BigTextStyleInformation(
        notificationBody,
        contentTitle: notificationTitle,
        summaryText: 'Discussion',
      ),
    );
    final ios = DarwinNotificationDetails();
    
    try {
      await _plugin.show(
        200001,
        notificationTitle,
        notificationBody,
        NotificationDetails(android: android, iOS: ios),
        payload: payload,
      );
      debugPrint('[NOTIF] Notification affichée avec succès!');
    } catch (e) {
      debugPrint('[NOTIF] ERREUR lors de l\'affichage de la notification: $e');
    }
    debugPrint('[NOTIF] ===== FIN showNewMessageNotification =====');
  }

  // Réinitialiser le compteur de messages (à appeler quand l'utilisateur lit les messages)
  static void resetMessageCount() {
    _recentSenders.clear();
    _recentMessageCount = 0;
  }
}
