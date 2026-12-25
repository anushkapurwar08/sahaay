import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'fall_detector.dart';

/// Listens to the phone's accelerometer and reports falls.
/// Used by the home screen while the app is open, and by [FallWatchTask] in its
/// own isolate when it is not.
class FallDetectionService {
  static final FallDetectionService _instance =
      FallDetectionService._internal();
  factory FallDetectionService() => _instance;
  FallDetectionService._internal();

  final _detector = FallDetector();
  StreamSubscription<AccelerometerEvent>? _sub;

  /// Does nothing if it is already listening.
  void start({required VoidCallback onFall}) {
    if (_sub != null) return;
    _sub = accelerometerEventStream(
      samplingPeriod: SensorInterval.gameInterval, // about 50 readings a second
    ).listen(
      (e) {
        if (_detector.addSample(e.x, e.y, e.z, e.timestamp)) onFall();
      },
      onError: (Object e) {
        // No accelerometer on this device: the SOS button still works.
        debugPrint('[Sahaay] Fall detection unavailable: $e');
        stop();
      },
      cancelOnError: true,
    );
  }

  void stop() {
    _sub?.cancel();
    _sub = null;
    _detector.reset();
  }
}
