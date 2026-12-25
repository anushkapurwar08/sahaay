import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/sos_service.dart';
import '../services/alert_service.dart';
import '../services/fall_detection_service.dart';
import '../services/fall_messages.dart';
import '../services/fall_watch_service.dart';
import '../services/location_service.dart';
import '../services/notification_service.dart';
import '../models/models.dart';
import '../data/safety_data.dart';
import '../data/hotspot_data.dart';
import 'connection_screen.dart';
import 'fall_countdown_dialog.dart';
import 'fall_settings_sheet.dart';
import 'responder_Screen.dart';

enum SosState { idle, sending, searching, active }
enum AppMode { calm, alert }

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  // ── Map ──────────────────────────────────────────────────────────────────
  final Completer<GoogleMapController> _mapController = Completer();
  Set<Marker> _markers = {};
  Set<Circle> _circles = {};

  // ── State ─────────────────────────────────────────────────────────────────
  SosState _sosState = SosState.idle;
  AppMode _appMode = AppMode.calm;
  String? _activeSosId;
  bool _inCancelWindow = false;
  Position? _currentPosition;

  // ── Nearby alerts (responder sees these as pins in calm mode) ─────────────
  StreamSubscription<List<Alert>>? _nearbyAlertsSub;
  List<Alert> _nearbyAlerts = [];

  // ── Active connections (victim sees these in alert mode) ──────────────────
  StreamSubscription<List<Connection>>? _connectionsSub;
  List<Connection> _connections = [];

  // ── Responder live locations (shareContact=true) ───────────────────────────
  final Map<String, StreamSubscription> _responderLocSubs = {};
  final Map<String, LatLng> _responderLocations = {};

  // ── Safety locations ───────────────────────────────────────────────────────
  List<SafetyLocation> _safetyLocations = [];

  // ── Heatmap toggle ────────────────────────────────────────────────────────
  bool _showHeatmap = false;

  // ── Fall detection ────────────────────────────────────────────────────────
  FallMode _fallMode = FallMode.off; // until the saved choice is loaded
  bool _appOnScreen = true;
  bool _fallDialogOpen = false;

  // ── Notification tracking (avoid duplicate notifs) ────────────────────────
  int _lastKnownConnectionCount = 0;

  // ── Hold / SOS animations ─────────────────────────────────────────────────
  double _holdProgress = 0.0;
  Timer? _holdTimer;
  Timer? _cancelWindowTimer;
  static const _holdDurationMs = 3000;

  late List<AnimationController> _rippleControllers;
  late List<Animation<double>> _rippleScales;
  late List<Animation<double>> _rippleOpacities;
  late AnimationController _progressController;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initAnimations();
    // One permission prompt at a time: location first, then fall detection.
    _initLocation().whenComplete(_offerAlwaysOnFallDetection);
    _subscribeNearbyAlerts();
    _initFallDetection();
  }

  // ── App lifecycle: resume after 112 call, pause the accelerometer ─────────
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _appMode == AppMode.alert) {
      _initLocation(); // refresh map position after returning from dialler
    }
    if (state == AppLifecycleState.resumed) {
      _appOnScreen = true;
      _startFallDetection();
      FallWatchService().tellService(appOpen: true);
      _showSosSentWhileClosed();
    } else if (state == AppLifecycleState.paused) {
      _appOnScreen = false;
      _startFallDetection();
      FallWatchService().tellService(appOpen: false);
    }
  }

  // ── Fall detection ────────────────────────────────────────────────────────
  // This screen watches while the app is open. In "all the time" mode the
  // service takes over when the app is closed or in the background.
  Future<void> _initFallDetection() async {
    FlutterForegroundTask.addTaskDataCallback(_onFallServiceMessage);
    final mode = await FallWatchService().loadMode();
    if (!mounted) return;
    setState(() => _fallMode = mode);
    _startFallDetection();
    await _showSosSentWhileClosed();

    if (mode == FallMode.always) {
      // Android stops the service on a restart, so bring it back here.
      final running = await FallWatchService().start();
      if (!mounted) return;
      if (running) {
        FallWatchService().tellService(appOpen: _appOnScreen);
      } else {
        await _useFallMode(FallMode.whileOpen);
        _showSnack('Fall detection now only works while Sahaay is open');
      }
    }
  }

  /// Asked once, the first time Sahaay is opened.
  Future<void> _offerAlwaysOnFallDetection() async {
    if (!mounted || _sosState != SosState.idle) return;
    if (!await FallWatchService().shouldAsk() || !mounted) return;
    await _turnOnAlways();
  }

  Future<void> _openFallSettings() async {
    final mode = await showModalBottomSheet<FallMode>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => FallSettingsSheet(
        current: _fallMode,
        canRunWhenClosed: FallWatchService().canRunWhenClosed,
      ),
    );
    if (!mounted || mode == null || mode == _fallMode) return;
    if (mode == FallMode.always) {
      await _turnOnAlways();
    } else {
      await _useFallMode(mode);
    }
  }

  Future<void> _turnOnAlways() async {
    final agreed = await showDialog<bool>(
        context: context, builder: (_) => const FallPermissionDialog());
    if (!mounted || agreed != true) return;

    final allowed = await FallWatchService().requestPermissions();
    final running = allowed && await FallWatchService().start();
    if (!mounted) return;
    if (!running) {
      _showSnack('Sahaay needs location and notifications for this');
      return;
    }
    await _useFallMode(FallMode.always);
  }

  Future<void> _useFallMode(FallMode mode) async {
    setState(() => _fallMode = mode);
    await FallWatchService().saveMode(mode);
    if (mode != FallMode.always) await FallWatchService().stop();
    _startFallDetection();
  }

  void _startFallDetection() {
    if (_fallMode != FallMode.off && _appOnScreen) {
      FallDetectionService().start(onFall: _onFallDetected);
    } else {
      FallDetectionService().stop();
    }
  }

  void _onFallServiceMessage(Object message) {
    if (!mounted) return;
    if (message == FallMessage.serviceReady) {
      FallWatchService().tellService(appOpen: _appOnScreen);
    } else if (message == FallMessage.fell) {
      _onFallDetected();
    } else if (message == FallMessage.sosSent) {
      _showSosSentWhileClosed();
    }
  }

  /// Picks up an SOS the service sent, so it can be followed or cancelled here.
  Future<void> _showSosSentWhileClosed() async {
    if (!_appOnScreen || _sosState != SosState.idle) return;
    final id = await FallWatchService().takeSentSosId();
    if (id == null || await AlertService().getOpenAlert(id) == null) return;
    if (!mounted || _sosState != SosState.idle) return;
    setState(() => _appMode = AppMode.alert);
    _applyMapStyle(true);
    _followSos(id);
    // Android does not let a closed app open the dialler, so do it now.
    SosService().dial112();
  }

  Future<void> _onFallDetected() async {
    if (!mounted || _fallDialogOpen || _sosState != SosState.idle) return;
    _fallDialogOpen = true;
    final sendSos = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black87,
      builder: (_) => const FallCountdownDialog(),
    );
    _fallDialogOpen = false;
    if (!mounted || sendSos != true || _sosState != SosState.idle) return;
    await _fireSos();
  }

  void _initAnimations() {
    _rippleControllers = List.generate(
      3,
      (i) => AnimationController(
          vsync: this, duration: const Duration(milliseconds: 1800)),
    );
    _rippleScales = _rippleControllers
        .map((c) => Tween<double>(begin: 1.0, end: 2.5)
            .animate(CurvedAnimation(parent: c, curve: Curves.easeOut)))
        .toList();
    _rippleOpacities = _rippleControllers
        .map((c) => Tween<double>(begin: 0.4, end: 0.0)
            .animate(CurvedAnimation(parent: c, curve: Curves.easeOut)))
        .toList();
    _progressController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: _holdDurationMs),
    );
  }

  Future<void> _initLocation() async {
    final pos = await LocationService().getCurrentPosition();
    if (!mounted || pos == null) return;
    setState(() => _currentPosition = pos);
    _updateSafetyLocations(pos);
    if (_mapController.isCompleted) {
      final ctrl = await _mapController.future;
      ctrl.animateCamera(CameraUpdate.newLatLngZoom(
          LatLng(pos.latitude, pos.longitude), 15));
    }
    _rebuildMarkers();
  }

  void _updateSafetyLocations(Position pos) {
    setState(() {
      _safetyLocations =
          SafetyData.getNearby(pos.latitude, pos.longitude, maxEach: 3);
    });
  }

  void _subscribeNearbyAlerts() {
    bool firstDelivery = true;
    _nearbyAlertsSub =
        AlertService().watchNearbyAlerts().listen((alerts) {
      if (!mounted) return;
      // Fire local notification for NEW alerts (skip the first snapshot
      // so we don't spam on app open for already-active alerts).
      if (!firstDelivery && _appMode == AppMode.calm) {
        final prevIds = _nearbyAlerts.map((a) => a.alertId).toSet();
        for (final alert in alerts) {
          if (!prevIds.contains(alert.alertId)) {
            NotificationService().showSosAlert();
          }
        }
      }
      firstDelivery = false;
      setState(() => _nearbyAlerts = alerts);
      _rebuildMarkers();
    });
  }

  void _subscribeConnections(String alertId) {
    _connectionsSub?.cancel();
    _lastKnownConnectionCount = 0;
    _connectionsSub =
        AlertService().watchConnectionsForAlert(alertId).listen((conns) {
      if (!mounted) return;
      // Fire local notification when a NEW responder connects
      if (conns.length > _lastKnownConnectionCount &&
          _lastKnownConnectionCount >= 0) {
        final newOnes = conns.skip(_lastKnownConnectionCount);
        for (final conn in newOnes) {
          NotificationService().showResponderArriving(
              responderName: conn.responderName);
        }
      }
      _lastKnownConnectionCount = conns.length;
      setState(() => _connections = conns);
      _syncResponderLocationSubs(conns);
      _rebuildMarkers();
    });
  }

  void _syncResponderLocationSubs(List<Connection> conns) {
    final activeIds = conns.map((c) => c.responderId).toSet();
    // Cancel subs for gone responders
    _responderLocSubs.keys.toList().forEach((id) {
      if (!activeIds.contains(id)) {
        _responderLocSubs[id]?.cancel();
        _responderLocSubs.remove(id);
        _responderLocations.remove(id);
      }
    });
    // Add subs for new shareContact responders
    for (final conn in conns) {
      if (conn.shareContact &&
          !_responderLocSubs.containsKey(conn.responderId)) {
        _responderLocSubs[conn.responderId] = FirebaseFirestore.instance
            .collection('users')
            .doc(conn.responderId)
            .snapshots()
            .listen((doc) {
          if (!mounted) return;
          final geo = doc.data()?['location'] as GeoPoint?;
          if (geo != null) {
            setState(() => _responderLocations[conn.responderId] =
                LatLng(geo.latitude, geo.longitude));
            _rebuildMarkers();
          }
        });
      }
    }
  }

  void _rebuildMarkers() {
    final markers = <Marker>{};
    final circles = <Circle>{};

    if (_appMode == AppMode.calm) {
      // ── Heatmap zones (toggleable) ──────────────────────────────────────
      if (_showHeatmap) {
        for (int i = 0; i < kDemoHotspots.length; i++) {
          final h = kDemoHotspots[i];
          final color = _zoneColor(h.intensity);
          circles.add(Circle(
            circleId: CircleId('zone_$i'),
            center: LatLng(h.lat, h.lng),
            radius: h.radiusM,
            fillColor: color.withOpacity(0.18),
            strokeColor: color.withOpacity(0.55),
            strokeWidth: 2,
            onTap: () => _showHotspotSheet(h),
          ));
          markers.add(Marker(
            markerId: MarkerId('zone_marker_$i'),
            position: LatLng(h.lat, h.lng),
            icon: BitmapDescriptor.defaultMarkerWithHue(
              h.intensity > 0.7
                  ? BitmapDescriptor.hueRed
                  : h.intensity > 0.4
                      ? 30.0 // orange
                      : BitmapDescriptor.hueYellow,
            ),
            onTap: () => _showHotspotSheet(h),
            infoWindow: InfoWindow(title: h.label),
          ));
        }
      }

      // ── Active SOS pins ─────────────────────────────────────────────────
      for (final alert in _nearbyAlerts) {
        final pos = LatLng(alert.location.latitude, alert.location.longitude);
        markers.add(Marker(
          markerId: MarkerId('sos_${alert.alertId}'),
          position: pos,
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed),
          onTap: () => _showAlertBottomSheet(alert),
        ));
        circles.add(Circle(
          circleId: CircleId('sos_circle_${alert.alertId}'),
          center: pos,
          radius: 120,
          fillColor: const Color(0xFFDC2626).withOpacity(0.12),
          strokeColor: const Color(0xFFDC2626).withOpacity(0.45),
          strokeWidth: 2,
        ));
      }
    } else {
      // ── Alert mode: green pins for responders who shared location ────────
      for (final conn in _connections) {
        if (conn.shareContact &&
            _responderLocations.containsKey(conn.responderId)) {
          markers.add(Marker(
            markerId: MarkerId('responder_${conn.responderId}'),
            position: _responderLocations[conn.responderId]!,
            icon: BitmapDescriptor.defaultMarkerWithHue(
                BitmapDescriptor.hueGreen),
            infoWindow: InfoWindow(title: conn.responderName),
          ));
        }
      }
    }

    if (mounted) setState(() { _markers = markers; _circles = circles; });
  }

  Color _zoneColor(double intensity) {
    if (intensity > 0.7) return const Color(0xFFDC2626); // red
    if (intensity > 0.4) return const Color(0xFFF97316); // orange
    return const Color(0xFFEAB308);                       // yellow
  }

  void _showHotspotSheet(HotspotZone zone) {
    final color = _zoneColor(zone.intensity);
    final risk = zone.intensity > 0.7
        ? 'High risk'
        : zone.intensity > 0.4
            ? 'Moderate risk'
            : 'Low risk';

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 36, height: 4,
              decoration: BoxDecoration(
                  color: Colors.black12,
                  borderRadius: BorderRadius.circular(2))),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(
              child: Text(zone.label,
                  style: const TextStyle(
                      color: Color(0xFF0F172A),
                      fontSize: 18,
                      fontWeight: FontWeight.w700)),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: color.withOpacity(0.1),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: color.withOpacity(0.4)),
              ),
              child: Text(risk,
                  style: TextStyle(
                      color: color,
                      fontSize: 12,
                      fontWeight: FontWeight.w600)),
            ),
          ]),
          const SizedBox(height: 16),
          _sheetRow(Icons.report_outlined,
              '${zone.reports24h} reports in last 24h'),
          const SizedBox(height: 8),
          _sheetRow(Icons.category_outlined,
              zone.incidentTypes.join(', ')),
          if (zone.timePattern != null) ...[
            const SizedBox(height: 8),
            _sheetRow(Icons.access_time_outlined, zone.timePattern!),
          ],
        ]),
      ),
    );
  }

  Widget _sheetRow(IconData icon, String text) {
    return Row(children: [
      Icon(icon, size: 16, color: const Color(0xFF0F172A).withOpacity(0.4)),
      const SizedBox(width: 8),
      Expanded(
        child: Text(text,
            style: TextStyle(
                color: const Color(0xFF0F172A).withOpacity(0.65),
                fontSize: 14)),
      ),
    ]);
  }

  // ── Map style helpers ─────────────────────────────────────────────────────
  Future<void> _applyMapStyle(bool dark) async {
    if (!_mapController.isCompleted) return;
    final ctrl = await _mapController.future;
    ctrl.setMapStyle(dark ? _darkMapStyle : _lightMapStyle);
  }

  // ── SOS hold gesture ──────────────────────────────────────────────────────
  void _onHoldStart() {
    if (_sosState != SosState.idle) return;
    HapticFeedback.selectionClick();
    _progressController.forward(from: 0);
    _holdTimer =
        Timer.periodic(const Duration(milliseconds: 20), (t) {
      final progress = (t.tick * 20) / _holdDurationMs;
      setState(() => _holdProgress = progress.clamp(0.0, 1.0));
      if (progress >= 1.0) {
        t.cancel();
        _fireSos();
      }
    });
  }

  void _onHoldEnd() {
    if (_sosState != SosState.idle) return;
    _holdTimer?.cancel();
    _progressController.reverse();
    setState(() => _holdProgress = 0.0);
  }

  Future<void> _fireSos() async {
    HapticFeedback.heavyImpact();
    setState(() {
      _sosState = SosState.sending;
      _appMode = AppMode.alert;
      _holdProgress = 0.0;
    });
    _applyMapStyle(true);

    final result = await SosService().triggerSos();
    if (!mounted) return;

    if (result.ok) {
      _followSos(result.sosId!);
    } else {
      _resetSosState();
      _showSnack(result.wasDebounced
          ? 'Please wait 30s before triggering again'
          : 'SOS not sent to people nearby. Call 112, or check your '
              'location and internet and try again.');
    }
  }

  void _followSos(String sosId) {
    setState(() {
      _sosState = SosState.searching;
      _activeSosId = sosId;
      _inCancelWindow = true;
    });
    _startRipples();
    _subscribeConnections(sosId);

    // After 3s move to "active" state
    Future.delayed(const Duration(seconds: 3), () {
      if (mounted && _sosState == SosState.searching) {
        setState(() => _sosState = SosState.active);
      }
    });

    // Cancel window closes after 5s
    _cancelWindowTimer = Timer(const Duration(seconds: 5), () {
      if (mounted) setState(() => _inCancelWindow = false);
    });
  }

  Future<void> _cancelSos() async {
    _cancelWindowTimer?.cancel();
    _stopRipples();
    if (_activeSosId != null) await SosService().cancelSos(_activeSosId!);
    _resetSosState();
  }

  Future<void> _confirmSafe() async {
    final confirm = await showDialog<bool>(
      context: context,
      barrierColor: Colors.black87,
      builder: (_) => AlertDialog(
        backgroundColor: const Color(0xFF1E293B),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Are you safe now?',
            style: TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w700)),
        content: const Text(
            'This will close the alert and notify all responders.',
            style: TextStyle(color: Colors.white60, fontSize: 14, height: 1.5)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('No, keep me protected',
                style: TextStyle(color: Colors.white54))),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Yes, I\'m safe',
                style: TextStyle(
                    color: Color(0xFF4ADE80),
                    fontWeight: FontWeight.w700))),
        ],
      ),
    );
    if (confirm == true && _activeSosId != null) {
      await AlertService().resolveAlert(_activeSosId!);
      // Notify all active responders locally (FCM push handled server-side)
      if (_connections.isNotEmpty) {
        await NotificationService().showEmergencyResolved();
      }
      _resetSosState();
    }
  }

  void _resetSosState() {
    _connectionsSub?.cancel();
    _responderLocSubs.forEach((_, sub) => sub.cancel());
    _responderLocSubs.clear();
    _responderLocations.clear();
    _stopRipples();
    setState(() {
      _sosState = SosState.idle;
      _appMode = AppMode.calm;
      _activeSosId = null;
      _inCancelWindow = false;
      _holdProgress = 0.0;
      _connections = [];
    });
    _applyMapStyle(false);
    _rebuildMarkers();
  }

  void _startRipples() {
    for (int i = 0; i < _rippleControllers.length; i++) {
      Future.delayed(Duration(milliseconds: i * 500), () {
        if (mounted && _sosState != SosState.idle) {
          _rippleControllers[i].repeat();
        }
      });
    }
  }

  void _stopRipples() {
    for (final c in _rippleControllers) { c.reset(); }
  }

  // ── Responder: tap SOS pin ─────────────────────────────────────────────────
  void _showAlertBottomSheet(Alert alert) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => _AlertOfferSheet(
        alert: alert,
        onRespond: () {
          Navigator.pop(context);
          Navigator.push(context,
              MaterialPageRoute(builder: (_) => ResponderScreen(alert: alert)));
        },
      ),
    );
  }

  void _showSnack(String msg) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(msg)));

  Future<void> _callNumber(String phone) async {
    final uri = Uri(scheme: 'tel', path: phone);
    if (await canLaunchUrl(uri)) await launchUrl(uri);
  }

  // ── BUILD ─────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final isAlert = _appMode == AppMode.alert;
    final bottomPanelHeight =
        isAlert ? MediaQuery.of(context).size.height * 0.42 : 0.0;

    return Scaffold(
      backgroundColor: isAlert ? const Color(0xFF0F172A) : Colors.white,
      body: Stack(
        children: [
          // ── Google Map (base layer, always present) ────────────────────
          Positioned.fill(
            child: GoogleMap(
              onMapCreated: (ctrl) async {
                _mapController.complete(ctrl);
                await ctrl.setMapStyle(isAlert ? _darkMapStyle : _lightMapStyle);
                if (_currentPosition != null) {
                  ctrl.animateCamera(CameraUpdate.newLatLngZoom(
                    LatLng(_currentPosition!.latitude,
                        _currentPosition!.longitude),
                    15,
                  ));
                }
              },
              initialCameraPosition: CameraPosition(
                target: _currentPosition != null
                    ? LatLng(_currentPosition!.latitude,
                        _currentPosition!.longitude)
                    : const LatLng(28.6139, 77.2090),
                zoom: 15,
              ),
              myLocationEnabled: true,
              myLocationButtonEnabled: false,
              zoomControlsEnabled: false,
              markers: _markers,
              circles: _circles,
              padding: EdgeInsets.only(bottom: bottomPanelHeight),
            ),
          ),

          // ── TOP BAR ────────────────────────────────────────────────────
          Positioned(
            top: MediaQuery.of(context).padding.top + 8,
            left: 16,
            right: 16,
            child: isAlert ? _buildAlertTopBar() : _buildCalmTopBar(),
          ),

          // ── CALM MODE: SOS button ──────────────────────────────────────
          if (!isAlert)
            Positioned(
              bottom: 100,
              left: 0,
              right: 0,
              child: Center(child: _buildSosButton()),
            ),

          // ── CALM MODE: cancel window (rare — fires when debounced) ─────
          if (!isAlert && _inCancelWindow)
            Positioned(
              bottom: 320,
              left: 24,
              right: 24,
              child: _buildCancelBanner(),
            ),

          // ── ALERT MODE: bottom panel ───────────────────────────────────
          if (isAlert)
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: _buildAlertBottomPanel(bottomPanelHeight),
            ),

          // ── My location FAB ────────────────────────────────────────────
          Positioned(
            right: 16,
            bottom: isAlert ? bottomPanelHeight + 16 : 320,
            child: _buildMyLocationFab(),
          ),

          // ── Heatmap toggle (calm mode only) ───────────────────────────
          if (!isAlert)
            Positioned(
              right: 16,
              bottom: 180,
              child: _buildHeatmapToggle(),
            ),

          // ── Fall detection toggle (calm mode only) ────────────────────
          if (!isAlert)
            Positioned(
              left: 16,
              bottom: 320,
              child: _buildFallToggle(),
            ),
        ],
      ),
    );
  }

  // ── WIDGETS ───────────────────────────────────────────────────────────────

  Widget _buildCalmTopBar() {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(color: Colors.black.withOpacity(0.08), blurRadius: 12)
            ],
          ),
          child: const Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.shield_rounded, size: 16, color: Color(0xFF16A34A)),
            SizedBox(width: 6),
            Text('You are safe',
                style: TextStyle(
                    color: Color(0xFF0F172A),
                    fontSize: 13,
                    fontWeight: FontWeight.w600)),
          ]),
        ),
        const Spacer(),
        if (_nearbyAlerts.isNotEmpty)
          Container(
            padding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFFDC2626).withOpacity(0.1),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                  color: const Color(0xFFDC2626).withOpacity(0.3)),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.warning_rounded,
                  size: 14, color: Color(0xFFDC2626)),
              const SizedBox(width: 5),
              Text('${_nearbyAlerts.length} nearby',
                  style: const TextStyle(
                      color: Color(0xFFDC2626),
                      fontSize: 12,
                      fontWeight: FontWeight.w600)),
            ]),
          ),
      ],
    );
  }

  Widget _buildAlertTopBar() {
    String statusText;
    switch (_sosState) {
      case SosState.sending:
        statusText = 'Sending alert...';
        break;
      case SosState.searching:
        statusText = 'Searching for help...';
        break;
      default:
        statusText = _connections.isEmpty
            ? 'Alert active — searching'
            : 'Help is coming';
    }

    return Row(
      children: [
        Container(
          padding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: const Color(0xFFDC2626).withOpacity(0.2),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
                color: const Color(0xFFDC2626).withOpacity(0.5)),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.warning_rounded,
                size: 14, color: Color(0xFFDC2626)),
            const SizedBox(width: 6),
            Text(statusText,
                style: const TextStyle(
                    color: Color(0xFFDC2626),
                    fontSize: 12,
                    fontWeight: FontWeight.w700)),
          ]),
        ),
        const Spacer(),
        if (_inCancelWindow)
          GestureDetector(
            onTap: _cancelSos,
            child: Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.1),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.white24),
              ),
              child: const Text('Cancel',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w600)),
            ),
          )
        else
          GestureDetector(
            onTap: _confirmSafe,
            child: Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFF4ADE80).withOpacity(0.15),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                    color: const Color(0xFF4ADE80).withOpacity(0.4)),
              ),
              child: const Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.check_circle_outline_rounded,
                    size: 14, color: Color(0xFF4ADE80)),
                SizedBox(width: 5),
                Text("I'm safe",
                    style: TextStyle(
                        color: Color(0xFF4ADE80),
                        fontSize: 12,
                        fontWeight: FontWeight.w700)),
              ]),
            ),
          ),
      ],
    );
  }

  Widget _buildSosButton() {
    return GestureDetector(
      onLongPressStart: (_) => _onHoldStart(),
      onLongPressEnd: (_) => _onHoldEnd(),
      child: Stack(alignment: Alignment.center, children: [
        // Ripple rings (idle state — just a subtle pulse)
        ...List.generate(3, (i) {
          return AnimatedBuilder(
            animation: _rippleControllers[i],
            builder: (_, __) => Transform.scale(
              scale: _rippleScales[i].value,
              child: Opacity(
                opacity: _rippleOpacities[i].value,
                child: Container(
                  width: 200,
                  height: 200,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFFDC2626).withOpacity(0.15),
                  ),
                ),
              ),
            ),
          );
        }),
        // Progress ring
        SizedBox(
          width: 180,
          height: 180,
          child: CircularProgressIndicator(
            value: _holdProgress,
            strokeWidth: 4,
            backgroundColor: Colors.white.withOpacity(0.2),
            valueColor:
                const AlwaysStoppedAnimation<Color>(Colors.white),
          ),
        ),
        // Core button
        Container(
          width: 170,
          height: 170,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            color: Color(0xFFDC2626),
            boxShadow: [
              BoxShadow(
                  color: Color(0x55DC2626),
                  blurRadius: 32,
                  spreadRadius: 4),
            ],
          ),
          child: const Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.warning_rounded, color: Colors.white, size: 36),
              SizedBox(height: 6),
              Text('SOS',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 2)),
              SizedBox(height: 2),
              Text('Hold 3 sec',
                  style: TextStyle(
                      color: Colors.white60,
                      fontSize: 11,
                      fontWeight: FontWeight.w500)),
            ],
          ),
        ),
      ]),
    );
  }

  Widget _buildCancelBanner() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(color: Colors.black.withOpacity(0.3), blurRadius: 20)
        ],
      ),
      child: Row(children: [
        const Expanded(
          child: Text('SOS triggered',
              style: TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w600)),
        ),
        GestureDetector(
          onTap: _cancelSos,
          child: Container(
            padding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Text('Cancel',
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w600)),
          ),
        ),
      ]),
    );
  }

  Widget _buildAlertBottomPanel(double height) {
    return Container(
      height: height,
      decoration: const BoxDecoration(
        color: Color(0xFF0F172A),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        boxShadow: [
          BoxShadow(color: Colors.black54, blurRadius: 24, spreadRadius: 4)
        ],
      ),
      child: Column(children: [
        // Drag handle
        Center(
          child: Container(
            margin: const EdgeInsets.only(top: 12),
            width: 36,
            height: 4,
            decoration: BoxDecoration(
              color: Colors.white24,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              // ── Responders section ───────────────────────────────────
              _buildSectionHeader(
                Icons.people_rounded,
                'Responders',
                _connections.isEmpty ? null : '${_connections.length}',
              ),
              const SizedBox(height: 10),
              if (_connections.isEmpty)
                _buildSearchingCard()
              else
                ..._connections.map(_buildResponderCard),

              const SizedBox(height: 20),

              // ── Safety locations section ─────────────────────────────
              _buildSectionHeader(
                  Icons.location_on_rounded, 'Nearby Safety', null),
              const SizedBox(height: 10),
              if (_safetyLocations.isEmpty)
                const Text('Fetching nearby locations...',
                    style: TextStyle(
                        color: Colors.white38, fontSize: 13))
              else
                ..._safetyLocations.map(_buildSafetyCard),
            ],
          ),
        ),
      ]),
    );
  }

  Widget _buildSectionHeader(IconData icon, String title, String? badge) {
    return Row(children: [
      Icon(icon, size: 16, color: Colors.white54),
      const SizedBox(width: 6),
      Text(title,
          style: const TextStyle(
              color: Colors.white70,
              fontSize: 12,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.8)),
      if (badge != null) ...[
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(
            color: const Color(0xFFDC2626).withOpacity(0.25),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(badge,
              style: const TextStyle(
                  color: Color(0xFFDC2626),
                  fontSize: 11,
                  fontWeight: FontWeight.w700)),
        ),
      ],
    ]);
  }

  Widget _buildSearchingCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.04),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white10),
      ),
      child: Row(children: [
        SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(
              strokeWidth: 2,
              color: const Color(0xFFDC2626).withOpacity(0.7)),
        ),
        const SizedBox(width: 14),
        const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Searching for responders...',
              style: TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w600)),
          SizedBox(height: 3),
          Text('Nearby police & hospitals listed below',
              style: TextStyle(color: Colors.white38, fontSize: 12)),
        ]),
      ]),
    );
  }

  Widget _buildResponderCard(Connection conn) {
    final distanceLabel = _responderLocations.containsKey(conn.responderId)
        ? _liveDistanceLabel(conn.responderId)
        : 'Responding';

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.06),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white12),
      ),
      child: Row(children: [
        // Avatar
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: const Color(0xFF4ADE80).withOpacity(0.15),
            shape: BoxShape.circle,
          ),
          child: const Icon(Icons.person_rounded,
              color: Color(0xFF4ADE80), size: 20),
        ),
        const SizedBox(width: 12),
        // Info
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(conn.responderName,
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w600)),
              const SizedBox(height: 3),
              Row(children: [
                Icon(
                  conn.shareContact
                      ? Icons.location_on_rounded
                      : Icons.location_off_outlined,
                  size: 12,
                  color: conn.shareContact
                      ? const Color(0xFF4ADE80)
                      : Colors.white38,
                ),
                const SizedBox(width: 4),
                Text(distanceLabel,
                    style: const TextStyle(
                        color: Colors.white54, fontSize: 12)),
                if (conn.shareContact && conn.responderPhone != null) ...[
                  const SizedBox(width: 10),
                  GestureDetector(
                    onTap: () => _callNumber(conn.responderPhone!),
                    child: const Icon(Icons.phone_rounded,
                        size: 14, color: Color(0xFF4ADE80)),
                  ),
                ],
              ]),
            ],
          ),
        ),
        // Chat button
        GestureDetector(
          onTap: () => _openChat(conn),
          child: Container(
            padding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFFDC2626),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Text('Chat',
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w600)),
          ),
        ),
      ]),
    );
  }

  Widget _buildSafetyCard(SafetyLocation loc) {
    final isPolice = loc.type == SafetyType.police;
    final color =
        isPolice ? const Color(0xFF60A5FA) : const Color(0xFFFBBF24);
    final icon =
        isPolice ? Icons.local_police_rounded : Icons.local_hospital_rounded;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.04),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withOpacity(0.06)),
      ),
      child: Row(children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 12),
        Expanded(
          child: Text(loc.name,
              style: const TextStyle(
                  color: Colors.white, fontSize: 13, fontWeight: FontWeight.w500)),
        ),
        Text(loc.distanceLabel,
            style: const TextStyle(color: Colors.white38, fontSize: 12)),
        const SizedBox(width: 12),
        GestureDetector(
          onTap: () => _callNumber(loc.phone),
          child: Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: color.withOpacity(0.15),
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.phone_rounded, size: 15, color: color),
          ),
        ),
      ]),
    );
  }

  Widget _buildMyLocationFab() {
    return GestureDetector(
      onTap: () async {
        final pos = await LocationService().getCurrentPosition();
        if (pos != null && _mapController.isCompleted) {
          final ctrl = await _mapController.future;
          ctrl.animateCamera(CameraUpdate.newLatLngZoom(
              LatLng(pos.latitude, pos.longitude), 15));
        }
      },
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: _appMode == AppMode.alert
              ? const Color(0xFF1E293B)
              : Colors.white,
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(color: Colors.black.withOpacity(0.15), blurRadius: 8)
          ],
        ),
        child: Icon(Icons.my_location_rounded,
            color: _appMode == AppMode.alert
                ? Colors.white70
                : const Color(0xFF0F172A),
            size: 20),
      ),
    );
  }

  Widget _buildHeatmapToggle() {
    return GestureDetector(
      onTap: () {
        setState(() => _showHeatmap = !_showHeatmap);
        _rebuildMarkers();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: _showHeatmap ? const Color(0xFFDC2626) : Colors.white,
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(color: Colors.black.withOpacity(0.15), blurRadius: 8)
          ],
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.layers_rounded,
              size: 16,
              color: _showHeatmap ? Colors.white : const Color(0xFF0F172A)),
          const SizedBox(width: 5),
          Text(
            'Heatmap',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: _showHeatmap ? Colors.white : const Color(0xFF0F172A),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _buildFallToggle() {
    final on = _fallMode != FallMode.off;
    final color = on ? Colors.white : const Color(0xFF0F172A);
    final label = switch (_fallMode) {
      FallMode.always => 'Fall alert: always',
      FallMode.whileOpen => 'Fall alert: app open',
      FallMode.off => 'Fall alert: off',
    };
    return GestureDetector(
      onTap: _openFallSettings,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: on ? const Color(0xFF16A34A) : Colors.white,
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(color: Colors.black.withOpacity(0.15), blurRadius: 8)
          ],
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.sensors_rounded, size: 16, color: color),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
                fontSize: 12, fontWeight: FontWeight.w600, color: color),
          ),
        ]),
      ),
    );
  }

  String _liveDistanceLabel(String responderId) {
    final loc = _responderLocations[responderId];
    if (loc == null || _currentPosition == null) return 'Nearby';
    final d = Geolocator.distanceBetween(
      _currentPosition!.latitude,
      _currentPosition!.longitude,
      loc.latitude,
      loc.longitude,
    );
    if (d < 100) return 'Very close';
    if (d < 1000) return '${d.round()}m away';
    return '${(d / 1000).toStringAsFixed(1)}km away';
  }

  void _openChat(Connection conn) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => StreamBuilder<Connection?>(
          stream: AlertService().watchConnection(conn.connectionId),
          builder: (ctx, snap) {
            final connection = snap.data ?? conn;
            return ConnectionScreen(connection: connection);
          },
        ),
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _nearbyAlertsSub?.cancel();
    _connectionsSub?.cancel();
    _responderLocSubs.forEach((_, sub) => sub.cancel());
    for (final c in _rippleControllers) c.dispose();
    _progressController.dispose();
    _holdTimer?.cancel();
    _cancelWindowTimer?.cancel();
    LocationService().stopPeriodicUpdates();
    FallDetectionService().stop();
    FlutterForegroundTask.removeTaskDataCallback(_onFallServiceMessage);
    super.dispose();
  }

  // ── Map styles ─────────────────────────────────────────────────────────────

  static const String _lightMapStyle = '''[
    {"elementType":"geometry","stylers":[{"color":"#f5f5f0"}]},
    {"elementType":"labels.text.fill","stylers":[{"color":"#616161"}]},
    {"elementType":"labels.text.stroke","stylers":[{"color":"#f5f5f5"}]},
    {"featureType":"road","elementType":"geometry","stylers":[{"color":"#ffffff"}]},
    {"featureType":"road","elementType":"geometry.stroke","stylers":[{"color":"#e0e0e0"}]},
    {"featureType":"water","elementType":"geometry","stylers":[{"color":"#c9e8f0"}]},
    {"featureType":"poi","elementType":"geometry","stylers":[{"color":"#eeeeee"}]},
    {"featureType":"poi.park","elementType":"geometry","stylers":[{"color":"#e5f5e0"}]}
  ]''';

  static const String _darkMapStyle = '''[
    {"elementType":"geometry","stylers":[{"color":"#1a1a2e"}]},
    {"elementType":"labels.text.fill","stylers":[{"color":"#8d9199"}]},
    {"elementType":"labels.text.stroke","stylers":[{"color":"#1a1a2e"}]},
    {"featureType":"road","elementType":"geometry","stylers":[{"color":"#2d2d44"}]},
    {"featureType":"road","elementType":"geometry.stroke","stylers":[{"color":"#1a1a2e"}]},
    {"featureType":"road.highway","elementType":"geometry","stylers":[{"color":"#373759"}]},
    {"featureType":"water","elementType":"geometry","stylers":[{"color":"#0d1117"}]},
    {"featureType":"poi","elementType":"geometry","stylers":[{"color":"#151528"}]},
    {"featureType":"poi.park","elementType":"geometry","stylers":[{"color":"#1a2a1a"}]},
    {"featureType":"transit","elementType":"geometry","stylers":[{"color":"#1f1f35"}]}
  ]''';
}

// ── Bottom sheet shown when responder taps an SOS pin ─────────────────────────

class _AlertOfferSheet extends StatefulWidget {
  final Alert alert;
  final VoidCallback onRespond;
  const _AlertOfferSheet({required this.alert, required this.onRespond});
  @override
  State<_AlertOfferSheet> createState() => _AlertOfferSheetState();
}

class _AlertOfferSheetState extends State<_AlertOfferSheet> {
  double _distanceMeters = 0;

  @override
  void initState() {
    super.initState();
    _calcDistance();
  }

  Future<void> _calcDistance() async {
    final d = await AlertService().getDistanceToAlert(widget.alert);
    if (mounted) setState(() => _distanceMeters = d);
  }

  String get _distLabel {
    if (_distanceMeters < 100) return 'Very close';
    if (_distanceMeters < 1000) return '${_distanceMeters.round()}m away';
    return '${(_distanceMeters / 1000).toStringAsFixed(1)}km away';
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFF0F172A),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.fromLTRB(
          24, 20, 24, MediaQuery.of(context).padding.bottom + 24),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
            width: 36,
            height: 4,
            margin: const EdgeInsets.only(bottom: 20),
            decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(2))),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: const Color(0xFFDC2626).withOpacity(0.15),
            borderRadius: BorderRadius.circular(20),
            border:
                Border.all(color: const Color(0xFFDC2626).withOpacity(0.3)),
          ),
          child: const Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.warning_rounded,
                color: Color(0xFFDC2626), size: 13),
            SizedBox(width: 5),
            Text('SOS ALERT',
                style: TextStyle(
                    color: Color(0xFFDC2626),
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1)),
          ]),
        ),
        const SizedBox(height: 16),
        const Text('Someone nearby needs help',
            style: TextStyle(
                color: Colors.white,
                fontSize: 22,
                fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          const Icon(Icons.location_on_outlined,
              color: Colors.white38, size: 15),
          const SizedBox(width: 4),
          Text(_distLabel,
              style:
                  const TextStyle(color: Colors.white54, fontSize: 14)),
        ]),
        const SizedBox(height: 28),
        SizedBox(
          width: double.infinity,
          height: 52,
          child: ElevatedButton(
            onPressed: widget.onRespond,
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)),
              elevation: 0,
            ),
            child: const Text("I'll respond",
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w700)),
          ),
        ),
        const SizedBox(height: 10),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('Not now',
              style: TextStyle(
                  color: Colors.white.withOpacity(0.35), fontSize: 14)),
        ),
      ]),
    );
  }
}
