import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:geolocator/geolocator.dart';
import '../services/location_service.dart';

class MapScreen extends StatefulWidget {
  const MapScreen({super.key});
  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> with TickerProviderStateMixin {
  final Completer<GoogleMapController> _mapController = Completer();
  Position? _currentPosition;

  // Hotspot animation controllers (max 8 animated)
  final List<AnimationController> _hotspotControllers = [];
  final List<Animation<double>> _hotspotScales = [];
  final List<Animation<double>> _hotspotOpacities = [];

  Set<Circle> _circles = {};
  Set<Marker> _markers = {};

  // Hardcoded hotspots for MVP — replace with Firestore query later
  final List<Map<String, dynamic>> _hotspots = [
    {'lat': 28.6139, 'lng': 77.2090, 'intensity': 0.9,
     'label': 'Connaught Place', 'reports': 14, 'type': 'Theft, Harassment'},
    {'lat': 28.6200, 'lng': 77.2150, 'intensity': 0.5,
     'label': 'Rajiv Chowk', 'reports': 6, 'type': 'Suspicious activity'},
    {'lat': 28.6080, 'lng': 77.2020, 'intensity': 0.2,
     'label': 'Patel Chowk', 'reports': 2, 'type': 'Unsafe area'},
    {'lat': 28.6300, 'lng': 77.2200, 'intensity': 0.7,
     'label': 'Karol Bagh', 'reports': 9, 'type': 'Theft, Poor lighting'},
    {'lat': 28.6050, 'lng': 77.1950, 'intensity': 0.3,
     'label': 'Dilli Haat', 'reports': 3, 'type': 'Suspicious activity'},
  ];

  @override
  void initState() {
    super.initState();

    // Hotspot controllers — speed based on intensity
    final sorted = List<Map<String, dynamic>>.from(_hotspots)
      ..sort((a, b) => (b['intensity'] as double).compareTo(a['intensity'] as double));
    final animated = sorted.take(8).toList();

    for (final h in animated) {
      final intensity = h['intensity'] as double;
      // High intensity = faster pulse (800ms), low = slower (2000ms)
      final duration = Duration(milliseconds: (2000 - (intensity * 1200)).round());
      final ctrl = AnimationController(vsync: this, duration: duration)..repeat(reverse: true);
      _hotspotControllers.add(ctrl);
      _hotspotScales.add(Tween<double>(begin: 1.0, end: 1.15)
          .animate(CurvedAnimation(parent: ctrl, curve: Curves.easeInOut)));
      _hotspotOpacities.add(Tween<double>(begin: 0.6, end: 1.0)
          .animate(CurvedAnimation(parent: ctrl, curve: Curves.easeInOut)));
    }

    _initLocation();
  }

  Future<void> _initLocation() async {
    final pos = await LocationService().getCurrentPosition();
    if (pos != null && mounted) {
      setState(() => _currentPosition = pos);
      final ctrl = await _mapController.future;
      ctrl.animateCamera(CameraUpdate.newLatLngZoom(
        LatLng(pos.latitude, pos.longitude), 14));
    }
    _buildMapOverlays();
  }

  void _buildMapOverlays() {
    final circles = <Circle>{};
    final markers = <Marker>{};

    for (int i = 0; i < _hotspots.length; i++) {
      final h = _hotspots[i];
      final intensity = h['intensity'] as double;
      final color = _intensityColor(intensity);
      circles.add(Circle(
        circleId: CircleId('hotspot_$i'),
        center: LatLng(h['lat'], h['lng']),
        radius: 200 + (intensity * 200),
        fillColor: color.withOpacity(0.15),
        strokeColor: color.withOpacity(0.5),
        strokeWidth: 2,
        onTap: () => _showHotspotSheet(h),
      ));

      markers.add(Marker(
        markerId: MarkerId('marker_$i'),
        position: LatLng(h['lat'], h['lng']),
        icon: BitmapDescriptor.defaultMarkerWithHue(
          intensity > 0.7 ? BitmapDescriptor.hueRed
          : intensity > 0.4 ? 30.0  // orange
          : BitmapDescriptor.hueYellow,
        ),
        onTap: () => _showHotspotSheet(h),
        infoWindow: InfoWindow(title: h['label']),
      ));
    }

    if (mounted) setState(() { _circles = circles; _markers = markers; });
  }

  Color _intensityColor(double intensity) {
    if (intensity > 0.7) return const Color(0xFFDC2626);
    if (intensity > 0.4) return const Color(0xFFF97316);
    return const Color(0xFFEAB308);
  }

  void _showHotspotSheet(Map<String, dynamic> hotspot) {
    final intensity = hotspot['intensity'] as double;
    final color = _intensityColor(intensity);
    final riskLabel = intensity > 0.7 ? 'High risk'
        : intensity > 0.4 ? 'Moderate risk' : 'Low risk';

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(
                child: Text(hotspot['label'],
                  style: const TextStyle(
                    color: Color(0xFF0F172A),
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  )),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: color.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: color.withOpacity(0.3)),
                ),
                child: Text(riskLabel,
                  style: TextStyle(
                    color: color, fontSize: 12, fontWeight: FontWeight.w600)),
              ),
            ]),
            const SizedBox(height: 16),
            _sheetRow(Icons.report_outlined, '${hotspot['reports']} reports in last 24h'),
            const SizedBox(height: 8),
            _sheetRow(Icons.category_outlined, hotspot['type']),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Widget _sheetRow(IconData icon, String text) {
    return Row(children: [
      Icon(icon, size: 16, color: const Color(0xFF0F172A).withOpacity(0.4)),
      const SizedBox(width: 8),
      Text(text,
        style: TextStyle(
          color: const Color(0xFF0F172A).withOpacity(0.7),
          fontSize: 14,
        )),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          GoogleMap(
            onMapCreated: (ctrl) => _mapController.complete(ctrl),
            initialCameraPosition: CameraPosition(
              target: _currentPosition != null
                  ? LatLng(_currentPosition!.latitude, _currentPosition!.longitude)
                  : const LatLng(28.6139, 77.2090),
              zoom: 14,
            ),
            myLocationEnabled: true,
            myLocationButtonEnabled: false,
            zoomControlsEnabled: false,
            circles: _circles,
            markers: _markers,
            style: _mapStyle,
          ),

          // Top label
          Positioned(
            top: MediaQuery.of(context).padding.top + 12,
            left: 16, right: 16,
            child: Row(children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [BoxShadow(
                    color: Colors.black.withOpacity(0.08),
                    blurRadius: 12,
                  )],
                ),
                child: const Row(children: [
                  Icon(Icons.layers_outlined, size: 16, color: Color(0xFF0F172A)),
                  SizedBox(width: 6),
                  Text('Safety heatmap',
                    style: TextStyle(
                      color: Color(0xFF0F172A),
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    )),
                ]),
              ),
              const Spacer(),
              // Legend
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [BoxShadow(
                    color: Colors.black.withOpacity(0.08), blurRadius: 12)],
                ),
                child: Row(children: [
                  _dot(const Color(0xFFEAB308)),
                  const SizedBox(width: 4),
                  _dot(const Color(0xFFF97316)),
                  const SizedBox(width: 4),
                  _dot(const Color(0xFFDC2626)),
                ]),
              ),
            ]),
          ),

          // My location button
          Positioned(
            bottom: 100, right: 16,
            child: GestureDetector(
              onTap: () async {
                final pos = await LocationService().getCurrentPosition();
                if (pos != null) {
                  final ctrl = await _mapController.future;
                  ctrl.animateCamera(CameraUpdate.newLatLngZoom(
                    LatLng(pos.latitude, pos.longitude), 15));
                }
              },
              child: Container(
                width: 44, height: 44,
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  boxShadow: [BoxShadow(
                    color: Colors.black.withOpacity(0.1), blurRadius: 8)],
                ),
                child: const Icon(Icons.my_location_rounded,
                  color: Color(0xFF0F172A), size: 20),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _dot(Color color) => Container(
    width: 10, height: 10,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle));

  static const String _mapStyle = '''[
    {"elementType":"geometry","stylers":[{"color":"#f5f5f0"}]},
    {"elementType":"labels.text.fill","stylers":[{"color":"#616161"}]},
    {"elementType":"labels.text.stroke","stylers":[{"color":"#f5f5f5"}]},
    {"featureType":"road","elementType":"geometry","stylers":[{"color":"#ffffff"}]},
    {"featureType":"road","elementType":"geometry.stroke","stylers":[{"color":"#e0e0e0"}]},
    {"featureType":"road.arterial","elementType":"labels.text.fill","stylers":[{"color":"#757575"}]},
    {"featureType":"water","elementType":"geometry","stylers":[{"color":"#c9e8f0"}]},
    {"featureType":"poi","elementType":"geometry","stylers":[{"color":"#eeeeee"}]},
    {"featureType":"poi.park","elementType":"geometry","stylers":[{"color":"#e5f5e0"}]}
  ]''';

  @override
  void dispose() {
    for (final c in _hotspotControllers) c.dispose();
    super.dispose();
  }
}