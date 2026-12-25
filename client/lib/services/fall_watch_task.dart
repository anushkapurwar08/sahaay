import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import '../firebase_options.dart';
import 'alert_service.dart';
import 'fall_detection_service.dart';
import 'fall_messages.dart';
import 'notification_service.dart';

/// Entry point Android starts for the always-on service.
@pragma('vm:entry-point')
void startFallWatch() {
  FlutterForegroundTask.setTaskHandler(FallWatchTask());
}

/// Watches for falls while Sahaay is closed or in the background.
///
/// Runs in its own isolate, so it keeps going after the app is swiped away.
/// While the app is on screen it stays quiet, because the home screen does the
/// watching there and can show a proper "Did you fall?" dialog.
class FallWatchTask extends TaskHandler {
  static const _countdownSeconds = 15;
  static const _okay = 'okay';
  static const _sendNow = 'send_now';

  /// Alerts expire after 20 minutes, so don't send a second one before that.
  static const _pauseAfterSos = Duration(minutes: 20);

  bool _appOpen = false;
  bool _sending = false;
  DateTime? _lastSos;
  Timer? _countdown;
  int _left = 0;

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    // Start watching first: a slow Firebase start must not delay it.
    FallDetectionService().start(onFall: _onFall);
    FlutterForegroundTask.sendDataToMain(FallMessage.serviceReady);
    await NotificationService().init();
    await _connect();
  }

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {
    _countdown?.cancel();
    _countdown = null;
    FallDetectionService().stop();
  }

  @override
  void onReceiveData(Object data) {
    if (data == FallMessage.appOpen) {
      _appOpen = true;
      // Hand an unanswered question over to the app.
      if (_countdown != null) {
        _stopCountdown();
        FlutterForegroundTask.sendDataToMain(FallMessage.fell);
      }
    } else if (data == FallMessage.appClosed) {
      _appOpen = false;
    }
  }

  @override
  void onNotificationButtonPressed(String id) {
    if (_countdown == null) return;
    _stopCountdown();
    if (id == _sendNow) _sendSos();
  }

  void _onFall() {
    final last = _lastSos;
    final justSent =
        last != null && DateTime.now().difference(last) < _pauseAfterSos;
    if (_appOpen || _sending || justSent || _countdown != null) return;

    _left = _countdownSeconds;
    NotificationService().showFallCheck(seconds: _countdownSeconds);
    _showCountdown();
    _countdown = Timer.periodic(const Duration(seconds: 1), (_) {
      _left--;
      if (_left > 0) {
        _showCountdown();
      } else {
        _stopCountdown();
        _sendSos();
      }
    });
  }

  void _showCountdown() {
    FlutterForegroundTask.updateService(
      notificationTitle: 'Did you fall?',
      notificationText: 'Sending an SOS in $_left seconds',
      notificationButtons: const [
        NotificationButton(id: _okay, text: "I'm okay"),
        NotificationButton(id: _sendNow, text: 'Send SOS now'),
      ],
    );
  }

  void _stopCountdown() {
    _countdown?.cancel();
    _countdown = null;
    NotificationService().cancelFallCheck();
    FlutterForegroundTask.updateService(
      notificationTitle: fallWatchTitle,
      notificationText: fallWatchText,
      notificationButtons: const [],
    );
  }

  Future<void> _sendSos() async {
    _sending = true;
    try {
      await _connect();
      final id = await AlertService()
          .createAlert()
          .timeout(const Duration(seconds: 40));
      _lastSos = DateTime.now();
      await FlutterForegroundTask.saveData(key: fallSosKey, value: id);
      await NotificationService().showFallSosSent();
      FlutterForegroundTask.sendDataToMain(FallMessage.sosSent);
    } catch (e) {
      debugPrint('[Sahaay] SOS after a fall failed: $e');
      await NotificationService().showFallSosFailed();
    } finally {
      _sending = false;
    }
  }

  /// This isolate needs its own Firebase connection. The sign-in is shared.
  Future<void> _connect() async {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform);
    }
    final user = await FirebaseAuth.instance
        .authStateChanges()
        .first
        .timeout(const Duration(seconds: 10));
    if (user == null) await FirebaseAuth.instance.signInAnonymously();
  }
}
