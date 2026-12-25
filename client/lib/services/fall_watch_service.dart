import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:geolocator/geolocator.dart';
import 'fall_messages.dart';
import 'fall_watch_task.dart';
import 'location_service.dart';

/// When fall detection runs.
enum FallMode { off, whileOpen, always }

/// Remembers the chosen mode and starts or stops the always-on service.
class FallWatchService {
  static final FallWatchService _instance = FallWatchService._internal();
  factory FallWatchService() => _instance;
  FallWatchService._internal();

  static const _modeKey = 'fall_mode';
  static const _askedKey = 'fall_asked';

  /// iPhones do not let an app read the accelerometer after it is closed.
  bool get canRunWhenClosed =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  void init() {
    if (!canRunWhenClosed) return;
    FlutterForegroundTask.initCommunicationPort();
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'fall_watch',
        channelName: 'Fall detection',
        channelDescription: 'Shown while Sahaay is watching for falls',
        onlyAlertOnce: true,
      ),
      iosNotificationOptions: const IOSNotificationOptions(
        showNotification: false,
        playSound: false,
      ),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.nothing(),
        // Keep the sensor working while the screen is off.
        allowWakeLock: true,
        // Android does not allow a location service to start itself from the
        // background. It starts again the next time the app is opened.
        allowAutoRestart: false,
      ),
    );
  }

  Future<FallMode> loadMode() async {
    final name = await FlutterForegroundTask.getData<String>(key: _modeKey);
    return FallMode.values.asNameMap()[name] ?? FallMode.whileOpen;
  }

  Future<void> saveMode(FallMode mode) =>
      FlutterForegroundTask.saveData(key: _modeKey, value: mode.name);

  /// True once, so people are asked about always-on detection a single time.
  Future<bool> shouldAsk() async {
    if (!canRunWhenClosed) return false;
    final asked = await FlutterForegroundTask.getData<bool>(key: _askedKey);
    if (asked == true) return false;
    await FlutterForegroundTask.saveData(key: _askedKey, value: true);
    return true;
  }

  /// Shows Android's own permission prompts. Location and notifications are
  /// needed; the battery one only makes it more reliable.
  Future<bool> requestPermissions() async {
    if (!await LocationService().requestPermission()) return false;

    var notifications =
        await FlutterForegroundTask.checkNotificationPermission();
    if (notifications != NotificationPermission.granted) {
      notifications =
          await FlutterForegroundTask.requestNotificationPermission();
    }
    if (notifications != NotificationPermission.granted) return false;

    if (!await FlutterForegroundTask.isIgnoringBatteryOptimizations) {
      await FlutterForegroundTask.requestIgnoreBatteryOptimization();
    }
    return true;
  }

  /// Starts the service if it is allowed to run. Never prompts.
  Future<bool> start() async {
    if (!canRunWhenClosed) return false;
    if (await FlutterForegroundTask.isRunningService) return true;

    final location = await Geolocator.checkPermission();
    if (location != LocationPermission.whileInUse &&
        location != LocationPermission.always) {
      return false;
    }

    final result = await FlutterForegroundTask.startService(
      serviceId: 112,
      serviceTypes: const [ForegroundServiceTypes.location],
      notificationTitle: fallWatchTitle,
      notificationText: fallWatchText,
      callback: startFallWatch,
    );
    return result is ServiceRequestSuccess;
  }

  Future<void> stop() async {
    if (!canRunWhenClosed) return;
    if (await FlutterForegroundTask.isRunningService) {
      await FlutterForegroundTask.stopService();
    }
  }

  void tellService({required bool appOpen}) {
    if (!canRunWhenClosed) return;
    FlutterForegroundTask.sendDataToTask(
        appOpen ? FallMessage.appOpen : FallMessage.appClosed);
  }

  /// The id of an SOS sent while the app was closed, if there is one.
  Future<String?> takeSentSosId() async {
    if (!canRunWhenClosed) return null;
    final id = await FlutterForegroundTask.getData<String>(key: fallSosKey);
    if (id != null) await FlutterForegroundTask.removeData(key: fallSosKey);
    return id;
  }
}
