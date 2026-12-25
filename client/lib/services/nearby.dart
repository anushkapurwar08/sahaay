import 'package:geolocator/geolocator.dart';
import '../models/models.dart';

const nearbyMeters = 500.0;

/// Alerts stop being shown after this long, even if they were never closed.
const alertLifetime = Duration(minutes: 20);

/// Recent alerts within 500 m of [lat], [lng].
List<Alert> nearbyAlerts(
  List<Alert> alerts, {
  required double lat,
  required double lng,
  required DateTime now,
}) {
  return alerts
      .where((a) =>
          now.difference(a.createdAt) < alertLifetime &&
          Geolocator.distanceBetween(
                  lat, lng, a.location.latitude, a.location.longitude) <=
              nearbyMeters)
      .toList();
}
