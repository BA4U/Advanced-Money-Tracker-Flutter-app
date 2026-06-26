import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

final localNotificationServiceProvider = Provider((ref) => LocalNotificationService());

class LocalNotificationService {
  final FlutterLocalNotificationsPlugin _flutterLocalNotificationsPlugin = FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  // pending_push listener — Firebase Functions write here to push notifications
  // to a specific user without an app update.
  StreamSubscription<QuerySnapshot>? _pendingPushSub;

  /// Start listening to users/{userId}/pending_push.
  /// When Firebase Functions (or any Admin SDK call) writes a doc there,
  /// the app shows it as a local notification and deletes the doc immediately.
  void startPendingPushListener(String userId) {
    _pendingPushSub?.cancel();
    _pendingPushSub = FirebaseFirestore.instance
        .collection('users')
        .doc(userId)
        .collection('pending_push')
        .snapshots()
        .listen((snapshot) async {
      for (final change in snapshot.docChanges) {
        if (change.type != DocumentChangeType.added) continue;
        final data = change.doc.data() ?? {};

        // Ignore expired notifications
        final expiresAt = data['expiresAt'] as Timestamp?;
        if (expiresAt != null && expiresAt.toDate().isBefore(DateTime.now())) {
          await change.doc.reference.delete();
          continue;
        }

        final title = data['title'] as String? ?? '';
        final body = data['body'] as String? ?? '';

        if (title.isNotEmpty && body.isNotEmpty) {
          await showNotification(
            id: change.doc.id.hashCode,
            title: title,
            body: body,
            payload: data['payload'] as String?,
          );
        }
        // Delete so it doesn't re-appear on next app open
        await change.doc.reference.delete();
      }
    }, onError: (e) {
      debugPrint('[PendingPush] Listener error: $e');
    });
    debugPrint('[PendingPush] Listener started for user $userId');
  }

  void stopPendingPushListener() {
    _pendingPushSub?.cancel();
    _pendingPushSub = null;
  }

  Future<void> initialize() async {
    if (_initialized) return;
    
    tz.initializeTimeZones();

    const AndroidInitializationSettings initializationSettingsAndroid = AndroidInitializationSettings('@mipmap/ic_launcher');
    
    const DarwinInitializationSettings initializationSettingsIOS = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );
    
    const InitializationSettings initializationSettings = InitializationSettings(
      android: initializationSettingsAndroid,
      iOS: initializationSettingsIOS,
    );

    await _flutterLocalNotificationsPlugin.initialize(
      initializationSettings,
      onDidReceiveNotificationResponse: (details) {
        // Handle notification tap here
      },
    );

    // Request permissions for Android 13+
    await _flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();
    
    _initialized = true;
  }

  Future<void> showNotification({
    required int id,
    required String title,
    required String body,
    String? payload,
  }) async {
    debugPrint('[NotificationService] Attempting to show: $title - $body');
    
    const AndroidNotificationDetails androidNotificationDetails = AndroidNotificationDetails(
      'smart_fin_channel', // Unique Channel ID
      'Financial Smart Alerts', // Channel Name
      channelDescription: 'Smart notifications for budget and savings',
      importance: Importance.max,
      priority: Priority.high,
      showWhen: true,
      icon: '@mipmap/ic_launcher',
    );
    
    const NotificationDetails notificationDetails = NotificationDetails(
      android: androidNotificationDetails,
      iOS: DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      ),
    );
    
    try {
      await _flutterLocalNotificationsPlugin.show(
        id,
        title,
        body,
        notificationDetails,
        payload: payload,
      );
      debugPrint('[NotificationService] Notification sent successfully');
    } catch (e) {
      debugPrint('[NotificationService] Error showing notification: $e');
    }
  }

  Future<void> scheduleLoanReminder({
    required String loanId,
    required String loanName,
    required double amount,
    required int dayOfMonth,
  }) async {
    final now = DateTime.now();
    var scheduledDate = DateTime(now.year, now.month, dayOfMonth, 10, 0); // 10 AM

    if (scheduledDate.isBefore(now)) {
      scheduledDate = DateTime(now.year, now.month + 1, dayOfMonth, 10, 0);
    }

    // Schedule 3 days before
    final reminderDate = scheduledDate.subtract(const Duration(days: 3));
    
    if (reminderDate.isBefore(now)) return; // Too late to schedule for this month

    await _flutterLocalNotificationsPlugin.zonedSchedule(
      loanId.hashCode,
      'Upcoming EMI: $loanName',
      'Your payment of \$${amount.toStringAsFixed(2)} is due in 3 days. Pay on time to avoid late fees!',
      tz.TZDateTime.from(reminderDate, tz.local),
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'loan_reminders',
          'Loan Reminders',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle, // Changed from exact to inexact
      matchDateTimeComponents: DateTimeComponents.dayOfMonthAndTime,
    );
  }

  Future<void> scheduleGoalReminder({
    required String goalId,
    required String goalName,
    required double monthlyTarget,
  }) async {
    final now = DateTime.now();
    // Schedule for the 1st of next month at 11 AM
    var scheduledDate = DateTime(now.year, now.month + 1, 1, 11, 0);

    await _flutterLocalNotificationsPlugin.zonedSchedule(
      goalId.hashCode,
      'Saving Goal: $goalName',
      'It\'s a new month! To stay on track, remember to save \$${monthlyTarget.toStringAsFixed(2)} for your goal.',
      tz.TZDateTime.from(scheduledDate, tz.local),
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'goal_reminders',
          'Goal Reminders',
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
        ),
        iOS: DarwinNotificationDetails(),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle, // Changed from exact to inexact
      matchDateTimeComponents: DateTimeComponents.dayOfMonthAndTime,
    );
  }

  Future<void> cancelNotification(int id) async {
    await _flutterLocalNotificationsPlugin.cancel(id);
  }

  // --- SMART ENGAGEMENT SYSTEM ---

  Future<void> scheduleSmartEngagement(String userName, {bool dailyActive = true, String? dailyMessage}) async {
    // 1. Cancel previous engagement notifications to avoid duplicates
    await _flutterLocalNotificationsPlugin.cancel(2001); // Motivation ID
    await _flutterLocalNotificationsPlugin.cancel(2002); // Nudge ID

    final now = tz.TZDateTime.now(tz.local);

    // 2. Schedule Daily Motivation (Tomorrow at 9:00 AM)
    if (dailyActive) {
      var motivationTime = tz.TZDateTime(tz.local, now.year, now.month, now.day + 1, 9, 0);
      String msg = (dailyMessage ?? 'Good morning {{name}}! Ready to take one step closer to your financial freedom today? ☀️')
          .replaceAll('{{name}}', userName);

      await _flutterLocalNotificationsPlugin.zonedSchedule(
        2001,
        'Morning Motivation ☀️',
        msg,
        motivationTime,
        const NotificationDetails(
          android: AndroidNotificationDetails('engagement', 'Motivation', importance: Importance.low),
          iOS: DarwinNotificationDetails(),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        matchDateTimeComponents: DateTimeComponents.time,
      );
    }

    // 3. Schedule "We Miss You" Nudge (In 48 Hours)
    var nudgeTime = now.add(const Duration(hours: 48));
    
    await _flutterLocalNotificationsPlugin.zonedSchedule(
      2002,
      'We Miss You! 👋',
      'It\'s been 2 days since your last entry. Log your expenses now to keep your reports accurate!',
      nudgeTime,
      const NotificationDetails(
        android: AndroidNotificationDetails('retention', 'Nudges', importance: Importance.defaultImportance),
        iOS: DarwinNotificationDetails(),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    );
    
    debugPrint('[SmartNotification] Engagement sequence scheduled for $userName');
  }
}
