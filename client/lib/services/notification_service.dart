import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Singleton wrapper around flutter_local_notifications.
/// Call [NotificationService().init()] once at app startup.
class NotificationService {
  static final NotificationService _instance = NotificationService._internal();
  factory NotificationService() => _instance;
  NotificationService._internal();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  static const _sosChannelId = 'sos_alerts';
  static const _sosChannelName = 'SOS Alerts';
  static const _helperChannelId = 'helper_updates';
  static const _helperChannelName = 'Helper Updates';

  Future<void> init() async {
    await _plugin.initialize(
      const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(),
      ),
    );

    final android = _plugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();

    await android?.createNotificationChannel(const AndroidNotificationChannel(
      _sosChannelId, _sosChannelName,
      importance: Importance.max,
      playSound: true,
    ));

    await android?.createNotificationChannel(const AndroidNotificationChannel(
      _helperChannelId, _helperChannelName,
      importance: Importance.high,
      playSound: true,
    ));
  }

  // ── SOS alert → shown to nearby responders ────────────────────────────────
  Future<void> showSosAlert({String? userName}) async {
    await _plugin.show(
      0,
      '🚨 SOS Alert Nearby',
      userName != null
          ? '$userName needs help nearby'
          : 'Someone nearby needs help — tap to respond',
      const NotificationDetails(
        android: AndroidNotificationDetails(
          _sosChannelId, _sosChannelName,
          importance: Importance.max,
          priority: Priority.max,
          fullScreenIntent: true,
        ),
        iOS: DarwinNotificationDetails(
            presentAlert: true, presentBadge: true, presentSound: true),
      ),
    );
  }

  // ── Responder arriving → shown to victim ──────────────────────────────────
  Future<void> showResponderArriving({required String responderName}) async {
    await _plugin.show(
      1,
      '✅ Help is on the way',
      '$responderName is coming to help you',
      const NotificationDetails(
        android: AndroidNotificationDetails(
          _helperChannelId, _helperChannelName,
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(
            presentAlert: true, presentBadge: false, presentSound: true),
      ),
    );
  }

  // ── Emergency resolved → shown to responders ──────────────────────────────
  Future<void> showEmergencyResolved() async {
    await _plugin.show(
      2,
      '✅ Emergency Resolved',
      'The person you were helping has confirmed they are safe.',
      const NotificationDetails(
        android: AndroidNotificationDetails(
          _helperChannelId, _helperChannelName,
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
        ),
        iOS: DarwinNotificationDetails(
            presentAlert: true, presentBadge: false, presentSound: false),
      ),
    );
  }

  // ── Fall noticed while the app is closed ──────────────────────────────────
  Future<void> showFallCheck({required int seconds}) => _showFall(
        '⚠️ Did you fall?',
        'Tap to answer. Sending an SOS in $seconds seconds.',
      );

  Future<void> cancelFallCheck() => _plugin.cancel(_fallId);

  Future<void> showFallSosSent() => _showFall(
        '🚨 SOS sent after a fall',
        'Tap to call 112, or to cancel the SOS.',
      );

  Future<void> showFallSosFailed() => _showFall(
        '⚠️ Your SOS may not have been sent',
        'Open Sahaay to try again, or call 112.',
      );

  static const _fallId = 3;

  Future<void> _showFall(String title, String body) => _plugin.show(
        _fallId,
        title,
        body,
        const NotificationDetails(
          android: AndroidNotificationDetails(
            _sosChannelId, _sosChannelName,
            importance: Importance.max,
            priority: Priority.max,
            category: AndroidNotificationCategory.alarm,
            visibility: NotificationVisibility.public,
          ),
          iOS: DarwinNotificationDetails(
              presentAlert: true, presentBadge: false, presentSound: true),
        ),
      );
}
