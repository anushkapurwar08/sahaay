import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sahaay/models/models.dart';
import 'package:sahaay/services/nearby.dart';

void main() {
  const lat = 28.3639, lng = 75.587;
  final now = DateTime(2026, 1, 1, 12);

  Alert alert(String id, {double metresNorth = 0, int minutesAgo = 1}) => Alert(
        alertId: id,
        userId: 'someone',
        location: GeoPoint(lat + metresNorth / 111320, lng),
        status: AlertStatus.active,
        createdAt: now.subtract(Duration(minutes: minutesAgo)),
      );

  List<String> near(List<Alert> alerts) =>
      nearbyAlerts(alerts, lat: lat, lng: lng, now: now)
          .map((a) => a.alertId)
          .toList();

  test('keeps alerts within 500 m', () {
    expect(
        near([
          alert('close', metresNorth: 100),
          alert('edge', metresNorth: 480),
          alert('far', metresNorth: 600),
          alert('another city', metresNorth: 200000),
        ]),
        ['close', 'edge']);
  });

  test('drops alerts older than 20 minutes', () {
    expect(near([alert('new', minutesAgo: 19), alert('old', minutesAgo: 21)]),
        ['new']);
  });
}
