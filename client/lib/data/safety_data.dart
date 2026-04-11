import 'package:geolocator/geolocator.dart';

enum SafetyType { police, hospital }

class SafetyLocation {
  final String name;
  final SafetyType type;
  final double lat;
  final double lng;
  final String phone;
  final double distanceMeters;

  const SafetyLocation({
    required this.name,
    required this.type,
    required this.lat,
    required this.lng,
    required this.phone,
    this.distanceMeters = 0,
  });

  SafetyLocation withDistance(double distance) => SafetyLocation(
        name: name,
        type: type,
        lat: lat,
        lng: lng,
        phone: phone,
        distanceMeters: distance,
      );

  String get distanceLabel {
    if (distanceMeters < 1000) return '${distanceMeters.round()}m';
    return '${(distanceMeters / 1000).toStringAsFixed(1)}km';
  }
}

abstract class SafetyData {
  static const List<SafetyLocation> _all = [
    // Police Stations
    SafetyLocation(
      name: 'Connaught Place PS',
      type: SafetyType.police,
      lat: 28.6329,
      lng: 77.2195,
      phone: '011-23416789',
    ),
    SafetyLocation(
      name: 'Parliament Street PS',
      type: SafetyType.police,
      lat: 28.6200,
      lng: 77.2100,
      phone: '011-23741155',
    ),
    SafetyLocation(
      name: 'Karol Bagh PS',
      type: SafetyType.police,
      lat: 28.6521,
      lng: 77.1923,
      phone: '011-25742912',
    ),
    SafetyLocation(
      name: 'Lajpat Nagar PS',
      type: SafetyType.police,
      lat: 28.5677,
      lng: 77.2441,
      phone: '011-29835478',
    ),
    SafetyLocation(
      name: 'Saket PS',
      type: SafetyType.police,
      lat: 28.5245,
      lng: 77.2066,
      phone: '011-29534099',
    ),
    SafetyLocation(
      name: 'Vasant Kunj PS',
      type: SafetyType.police,
      lat: 28.5209,
      lng: 77.1580,
      phone: '011-26130023',
    ),
    // Hospitals
    SafetyLocation(
      name: 'RML Hospital',
      type: SafetyType.hospital,
      lat: 28.6259,
      lng: 77.2089,
      phone: '011-23404000',
    ),
    SafetyLocation(
      name: 'AIIMS Emergency',
      type: SafetyType.hospital,
      lat: 28.5672,
      lng: 77.2100,
      phone: '011-26588500',
    ),
    SafetyLocation(
      name: 'Safdarjung Hospital',
      type: SafetyType.hospital,
      lat: 28.5693,
      lng: 77.2027,
      phone: '011-26165060',
    ),
    SafetyLocation(
      name: 'GTB Hospital',
      type: SafetyType.hospital,
      lat: 28.6748,
      lng: 77.3099,
      phone: '011-22582600',
    ),
    SafetyLocation(
      name: 'Hindu Rao Hospital',
      type: SafetyType.hospital,
      lat: 28.6697,
      lng: 77.1977,
      phone: '011-23975488',
    ),
    SafetyLocation(
      name: 'Lok Nayak Hospital',
      type: SafetyType.hospital,
      lat: 28.6392,
      lng: 77.2384,
      phone: '011-23232400',
    ),
  ];

  /// Returns nearest [maxEach] police stations + [maxEach] hospitals,
  /// sorted by distance, interleaved: police, hospital, police, hospital...
  static List<SafetyLocation> getNearby(
    double lat,
    double lng, {
    int maxEach = 3,
  }) {
    final withDist = _all.map((loc) {
      final d = Geolocator.distanceBetween(lat, lng, loc.lat, loc.lng);
      return loc.withDistance(d);
    }).toList();

    withDist.sort((a, b) => a.distanceMeters.compareTo(b.distanceMeters));

    final police = withDist
        .where((l) => l.type == SafetyType.police)
        .take(maxEach)
        .toList();
    final hospitals = withDist
        .where((l) => l.type == SafetyType.hospital)
        .take(maxEach)
        .toList();

    final result = <SafetyLocation>[];
    final len = police.length > hospitals.length ? police.length : hospitals.length;
    for (int i = 0; i < len; i++) {
      if (i < police.length) result.add(police[i]);
      if (i < hospitals.length) result.add(hospitals[i]);
    }
    return result;
  }
}
