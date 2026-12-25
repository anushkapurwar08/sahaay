import 'package:flutter_test/flutter_test.dart';
import 'package:sahaay/services/fall_detector.dart';

/// Plays made-up accelerometer readings into a detector, 50 a second.
class _Phone {
  final detector = FallDetector();
  DateTime now = DateTime(2026);
  int falls = 0;

  /// Hold a reading (in g) for [ms] milliseconds.
  void hold(int ms, {double x = 0, double y = 0, double z = 0}) {
    for (var t = 0; t < ms; t += 20) {
      now = now.add(const Duration(milliseconds: 20));
      const g = FallDetector.gravity;
      if (detector.addSample(x * g, y * g, z * g, now)) falls++;
    }
  }

  void upright(int ms) => hold(ms, y: 1);
  void flat(int ms) => hold(ms, z: 1);
  void freeFall(int ms) => hold(ms, y: 0.2);
  void impact() => hold(60, y: 2, z: 2.5);
}

void main() {
  late _Phone phone;
  setUp(() => phone = _Phone());

  test('free fall, impact, then lying still is a fall', () {
    phone
      ..upright(1000)
      ..freeFall(400)
      ..impact()
      ..flat(3000);
    expect(phone.falls, 1);
  });

  test('is reported once, however long the person lies there', () {
    phone
      ..upright(1000)
      ..freeFall(400)
      ..impact()
      ..flat(60000);
    expect(phone.falls, 1);
  });

  test('a second fall is also reported', () {
    for (var i = 0; i < 2; i++) {
      phone
        ..upright(1000)
        ..freeFall(400)
        ..impact()
        ..flat(3000);
    }
    expect(phone.falls, 2);
  });

  test('rolling around before lying still is a fall', () {
    phone
      ..upright(1000)
      ..freeFall(400)
      ..impact()
      ..hold(1500, x: 1.4)
      ..flat(3000);
    expect(phone.falls, 1);
  });

  test('a jump that lands upright is not a fall', () {
    phone
      ..upright(1000)
      ..freeFall(400)
      ..impact()
      ..upright(5000);
    expect(phone.falls, 0);
  });

  test('running is not a fall', () {
    phone.upright(1000);
    for (var i = 0; i < 40; i++) {
      phone
        ..freeFall(120)
        ..impact()
        ..hold(200, y: 1.5);
    }
    expect(phone.falls, 0);
  });

  test('a knock without free fall is not a fall', () {
    phone
      ..upright(1000)
      ..impact()
      ..flat(5000);
    expect(phone.falls, 0);
  });

  test('lowering the phone without an impact is not a fall', () {
    phone
      ..upright(1000)
      ..freeFall(400)
      ..flat(5000);
    expect(phone.falls, 0);
  });

  test('moving on after the impact is not a fall', () {
    phone
      ..upright(1000)
      ..freeFall(400)
      ..impact()
      ..hold(11000, x: 1.4)
      ..flat(3000);
    expect(phone.falls, 0);
  });

  test('missing readings start the check again', () {
    phone
      ..upright(1000)
      ..freeFall(400)
      ..impact();
    phone.now = phone.now.add(const Duration(seconds: 2));
    phone.flat(3000);
    expect(phone.falls, 0);
  });
}
