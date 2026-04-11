import 'dart:math' as math;

/// A single risk zone on the safety heatmap.
class HotspotZone {
  const HotspotZone({
    required this.lat,
    required this.lng,
    required this.radiusM,
    required this.intensity,
    required this.label,
    this.reports24h = 0,
    this.incidentTypes = const [],
    this.timePattern,
  });

  final double lat;
  final double lng;

  /// Radius of the danger zone in metres.
  final double radiusM;

  /// 0–1: maps to low (yellow) / medium (orange) / high (red).
  final double intensity;

  final String label;
  final int reports24h;
  final List<String> incidentTypes;

  /// Human-readable peak time, e.g. "Evenings (6–10 PM)".
  final String? timePattern;

  double distanceMeters(double userLat, double userLng) {
    const earthR = 6371000.0;
    final dLat = _rad(lat - userLat);
    final dLng = _rad(lng - userLng);
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_rad(userLat)) *
            math.cos(_rad(lat)) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return earthR * c;
  }

  static double _rad(double d) => d * math.pi / 180;
}

/// Hardcoded Delhi safety heatmap zones.
/// Replace with live Firestore geo-query when backend is ready.
const List<HotspotZone> kDemoHotspots = [
  // ── Central Delhi ──────────────────────────────────────────────────────────
  HotspotZone(
    lat: 28.6329, lng: 77.2195,
    radiusM: 350, intensity: 0.90,
    label: 'Connaught Place',
    reports24h: 18,
    incidentTypes: ['Theft', 'Harassment', 'Pickpocketing'],
    timePattern: 'Evenings & weekends (5–11 PM)',
  ),
  HotspotZone(
    lat: 28.6200, lng: 77.2150,
    radiusM: 220, intensity: 0.55,
    label: 'Barakhamba Road',
    reports24h: 7,
    incidentTypes: ['Snatching', 'Unsafe area'],
    timePattern: 'Late night (10 PM–2 AM)',
  ),
  HotspotZone(
    lat: 28.6392, lng: 77.2384,
    radiusM: 280, intensity: 0.75,
    label: 'Chandni Chowk Market',
    reports24h: 14,
    incidentTypes: ['Theft', 'Crowd-related incidents'],
    timePattern: 'Afternoons (12–6 PM)',
  ),
  HotspotZone(
    lat: 28.6562, lng: 77.2410,
    radiusM: 200, intensity: 0.40,
    label: 'Old Delhi Station',
    reports24h: 5,
    incidentTypes: ['Pickpocketing', 'Suspicious activity'],
    timePattern: 'Rush hours (7–10 AM, 5–9 PM)',
  ),

  // ── South Delhi ────────────────────────────────────────────────────────────
  HotspotZone(
    lat: 28.5494, lng: 77.2001,
    radiusM: 300, intensity: 0.65,
    label: 'Saket Mall area',
    reports24h: 9,
    incidentTypes: ['Theft', 'Harassment'],
    timePattern: 'Evenings (6–11 PM)',
  ),
  HotspotZone(
    lat: 28.5355, lng: 77.2090,
    radiusM: 250, intensity: 0.45,
    label: 'Malviya Nagar market',
    reports24h: 4,
    incidentTypes: ['Chain snatching', 'Unsafe lighting'],
    timePattern: 'After 9 PM',
  ),
  HotspotZone(
    lat: 28.5677, lng: 77.2441,
    radiusM: 200, intensity: 0.50,
    label: 'Lajpat Nagar',
    reports24h: 6,
    incidentTypes: ['Harassment', 'Theft'],
    timePattern: 'Market hours (11 AM–9 PM)',
  ),
  HotspotZone(
    lat: 28.5245, lng: 77.1855,
    radiusM: 180, intensity: 0.30,
    label: 'Vasant Kunj',
    reports24h: 2,
    incidentTypes: ['Suspicious activity'],
  ),
  HotspotZone(
    lat: 28.5672, lng: 77.2100,
    radiusM: 150, intensity: 0.25,
    label: 'AIIMS vicinity',
    reports24h: 2,
    incidentTypes: ['Unauthorised soliciting'],
    timePattern: 'Nights',
  ),

  // ── North Delhi ────────────────────────────────────────────────────────────
  HotspotZone(
    lat: 28.6521, lng: 77.1923,
    radiusM: 260, intensity: 0.70,
    label: 'Karol Bagh Market',
    reports24h: 11,
    incidentTypes: ['Theft', 'Harassment'],
    timePattern: 'Afternoons & evenings',
  ),
  HotspotZone(
    lat: 28.6697, lng: 77.1977,
    radiusM: 180, intensity: 0.35,
    label: 'Kamla Nagar',
    reports24h: 3,
    incidentTypes: ['Suspicious activity', 'Unsafe area'],
    timePattern: 'Late night',
  ),
  HotspotZone(
    lat: 28.7041, lng: 77.1025,
    radiusM: 220, intensity: 0.55,
    label: 'Rohini Sector 9',
    reports24h: 6,
    incidentTypes: ['Chain snatching', 'Theft'],
    timePattern: 'Evenings',
  ),

  // ── East Delhi ─────────────────────────────────────────────────────────────
  HotspotZone(
    lat: 28.6430, lng: 77.3010,
    radiusM: 240, intensity: 0.60,
    label: 'Preet Vihar',
    reports24h: 8,
    incidentTypes: ['Theft', 'Eve-teasing'],
    timePattern: 'After 8 PM',
  ),
  HotspotZone(
    lat: 28.6748, lng: 77.3099,
    radiusM: 200, intensity: 0.50,
    label: 'Dilshad Garden',
    reports24h: 5,
    incidentTypes: ['Harassment', 'Suspicious activity'],
  ),
  HotspotZone(
    lat: 28.6270, lng: 77.2847,
    radiusM: 180, intensity: 0.35,
    label: 'Mayur Vihar Phase 1',
    reports24h: 3,
    incidentTypes: ['Unsafe lighting', 'Theft'],
    timePattern: 'Late night',
  ),

  // ── West Delhi ─────────────────────────────────────────────────────────────
  HotspotZone(
    lat: 28.6350, lng: 77.1086,
    radiusM: 220, intensity: 0.55,
    label: 'Janakpuri Market',
    reports24h: 6,
    incidentTypes: ['Theft', 'Harassment'],
    timePattern: 'Market hours',
  ),
  HotspotZone(
    lat: 28.6129, lng: 77.0674,
    radiusM: 160, intensity: 0.30,
    label: 'Uttam Nagar',
    reports24h: 2,
    incidentTypes: ['Unsafe area'],
    timePattern: 'Nights',
  ),

  // ── Transport hubs ─────────────────────────────────────────────────────────
  HotspotZone(
    lat: 28.5562, lng: 77.1000,
    radiusM: 300, intensity: 0.80,
    label: 'IGI Airport approach',
    reports24h: 10,
    incidentTypes: ['Cab fraud', 'Overcharging', 'Suspicious persons'],
    timePattern: 'Late night arrivals (12–5 AM)',
  ),
  HotspotZone(
    lat: 28.6435, lng: 77.2097,
    radiusM: 200, intensity: 0.65,
    label: 'New Delhi Railway Station',
    reports24h: 9,
    incidentTypes: ['Pickpocketing', 'Fraud touts'],
    timePattern: 'All hours',
  ),
  HotspotZone(
    lat: 28.5823, lng: 77.0500,
    radiusM: 180, intensity: 0.40,
    label: 'Dwarka Sector 12',
    reports24h: 3,
    incidentTypes: ['Late-night incidents'],
    timePattern: 'After 10 PM',
  ),
];
