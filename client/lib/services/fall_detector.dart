import 'dart:math' as math;

/// Finds a fall in raw accelerometer readings.
///
/// A fall is three things in a row:
///  1. Free fall: total acceleration drops well below 1 g.
///  2. Impact: a hard spike soon after.
///  3. Lying still: the phone stops moving, at a different angle than before.
///
/// Jumping, running or sitting down hard can look like steps 1 and 2, so step 3
/// is what keeps false alarms down.
///
/// Plain Dart with no sensor or Flutter code, so it can be unit tested.
/// The thresholds are starting values and have not been tuned on real falls.
class FallDetector {
  static const double gravity = 9.80665;

  /// Below this (in g) counts as free fall.
  static const double freeFallG = 0.6;
  static const Duration minFreeFall = Duration(milliseconds: 100);

  /// Above this (in g) counts as an impact.
  static const double impactG = 2.5;
  static const Duration maxFreeFallToImpact = Duration(milliseconds: 1000);

  /// Still = total acceleration stays this close to 1 g.
  static const double stillToleranceG = 0.15;
  static const Duration stillFor = Duration(seconds: 2);

  /// Stop waiting for stillness this long after the impact.
  static const Duration maxImpactToStill = Duration(seconds: 10);

  /// How far the phone must have turned between before and after.
  static const double minTiltDegrees = 40;

  /// A longer gap between readings means we missed data, so start again.
  static const Duration maxGap = Duration(milliseconds: 500);

  _Phase _phase = _Phase.watching;
  DateTime? _lastTime;
  DateTime? _freeFallStart;
  DateTime? _freeFallEnd;
  DateTime? _impactTime;
  DateTime? _stillStart;

  /// Smoothed gravity direction from before the fall.
  _Vector? _upright;

  /// Sum of readings while lying still, used for the final direction.
  _Vector _stillSum = const _Vector(0, 0, 0);

  /// Feed one reading in m/s², gravity included.
  /// Returns true once, at the moment a fall is confirmed.
  bool addSample(double x, double y, double z, DateTime time) {
    final last = _lastTime;
    if (last != null &&
        (time.isBefore(last) || time.difference(last) > maxGap)) {
      reset();
    }
    _lastTime = time;

    final reading = _Vector(x / gravity, y / gravity, z / gravity);
    final g = reading.length;

    switch (_phase) {
      case _Phase.watching:
        _watch(reading, g, time);
        return false;
      case _Phase.fell:
        _waitForImpact(g, time);
        return false;
      case _Phase.hit:
        return _waitForStillness(reading, g, time);
    }
  }

  void reset() {
    _lastTime = null;
    _upright = null;
    _startWatching();
  }

  void _startWatching() {
    _phase = _Phase.watching;
    _freeFallStart = null;
    _freeFallEnd = null;
    _impactTime = null;
    _stillStart = null;
    _stillSum = const _Vector(0, 0, 0);
  }

  void _watch(_Vector reading, double g, DateTime time) {
    if (g < freeFallG) {
      final start = _freeFallStart ??= time;
      if (time.difference(start) >= minFreeFall) {
        _phase = _Phase.fell;
        _freeFallEnd = time;
      }
      return;
    }

    _freeFallStart = null;
    if ((g - 1).abs() <= stillToleranceG) {
      final previous = _upright;
      _upright = previous == null
          ? reading
          : previous.scale(0.9).plus(reading.scale(0.1));
    }
  }

  void _waitForImpact(double g, DateTime time) {
    if (g < freeFallG) {
      _freeFallEnd = time;
    } else if (g > impactG) {
      _phase = _Phase.hit;
      _impactTime = time;
    } else if (time.difference(_freeFallEnd!) > maxFreeFallToImpact) {
      _startWatching();
    }
  }

  bool _waitForStillness(_Vector reading, double g, DateTime time) {
    if (time.difference(_impactTime!) > maxImpactToStill) {
      _startWatching();
      return false;
    }

    if ((g - 1).abs() > stillToleranceG) {
      _stillStart = null;
      _stillSum = const _Vector(0, 0, 0);
      return false;
    }

    final start = _stillStart ??= time;
    _stillSum = _stillSum.plus(reading);
    if (time.difference(start) < stillFor) return false;

    // With no direction from before the fall, rely on the other two signs.
    final before = _upright;
    final turned =
        before == null || before.angleTo(_stillSum) >= minTiltDegrees;
    _upright = null;
    _startWatching();
    return turned;
  }
}

enum _Phase { watching, fell, hit }

class _Vector {
  final double x, y, z;
  const _Vector(this.x, this.y, this.z);

  double get length => math.sqrt(x * x + y * y + z * z);

  _Vector scale(double by) => _Vector(x * by, y * by, z * by);

  _Vector plus(_Vector other) =>
      _Vector(x + other.x, y + other.y, z + other.z);

  double angleTo(_Vector other) {
    final cosine =
        (x * other.x + y * other.y + z * other.z) / (length * other.length);
    return math.acos(cosine.clamp(-1.0, 1.0)) * 180 / math.pi;
  }
}
