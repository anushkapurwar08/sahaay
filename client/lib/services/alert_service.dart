import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:geolocator/geolocator.dart';
import 'package:uuid/uuid.dart';
import '../models/models.dart';
import 'location_service.dart';
import 'nearby.dart';

class NoLocationException implements Exception {
  const NoLocationException();
}

class AlertService {
  static final AlertService _instance = AlertService._internal();
  factory AlertService() => _instance;
  AlertService._internal();

  final _db = FirebaseFirestore.instance;
  final _uuid = const Uuid();

  String get _currentUserId =>
      FirebaseAuth.instance.currentUser?.uid ?? 'test_user';

  // ─── Create alert (victim triggers SOS) ──────────────────────────────────

  Future<String> createAlert() async {
    final pos = await LocationService().getCurrentPosition();
    // Never guess: helpers would go to the wrong place.
    if (pos == null) throw const NoLocationException();
    final alertRef = _db.collection('alerts').doc();

    await alertRef.set({
      'userId': _currentUserId,
      'location': GeoPoint(
        pos.latitude,
        pos.longitude,
      ),
      'status': AlertStatus.active.name,
      'createdAt': FieldValue.serverTimestamp(),
      'responderCount': 0,
    });

    // Auto-expire after 20 minutes
    Future.delayed(const Duration(minutes: 20), () async {
      final doc = await alertRef.get();
      if (doc.exists) {
        final status = (doc.data() as Map)['status'];
        if (status == AlertStatus.active.name ||
            status == AlertStatus.connected.name) {
          await alertRef.update({'status': AlertStatus.expired.name});
        }
      }
    });

    return alertRef.id;
  }

  // ─── Cancel alert ─────────────────────────────────────────────────────────

  Future<void> cancelAlert(String alertId) async {
    await _db.collection('alerts').doc(alertId).update({
      'status': AlertStatus.resolved.name,
      'cancelledAt': FieldValue.serverTimestamp(),
    });
  }

  // ─── Watch victim's active alert ──────────────────────────────────────────

  Stream<Alert?> watchMyActiveAlert() {
    return _db
        .collection('alerts')
        .where('userId', isEqualTo: _currentUserId)
        .where('status', whereIn: [
          AlertStatus.active.name,
          AlertStatus.connected.name,
        ])
        .orderBy('createdAt', descending: true)
        .limit(1)
        .snapshots()
        .map((s) => s.docs.isEmpty ? null : Alert.fromDoc(s.docs.first));
  }

  // ─── Watch nearby active alerts (responder side) ──────────────────────────

  // Checks again whenever an alert changes or this phone moves.
  Stream<List<Alert>> watchNearbyAlerts() {
    List<Alert>? recent; // null until the first load
    final subs = <StreamSubscription>[];
    late final StreamController<List<Alert>> controller;

    void emit() {
      final here = LocationService().lastKnownPosition;
      final alerts = recent;
      if (here == null || alerts == null) return;
      controller.add(nearbyAlerts(alerts,
          lat: here.latitude, lng: here.longitude, now: DateTime.now()));
    }

    controller = StreamController(
      onListen: () {
        subs.add(LocationService().positions.listen((_) => emit()));
        subs.add(_db
            .collection('alerts')
            .where('status', whereIn: [
              AlertStatus.active.name,
              AlertStatus.connected.name,
            ])
            .where('createdAt',
                isGreaterThan: Timestamp.fromDate(
                    DateTime.now().subtract(alertLifetime)))
            .orderBy('createdAt', descending: true)
            .limit(200)
            .snapshots()
            .listen((s) {
          recent = s.docs
              .map(Alert.fromDoc)
              .where((a) => a.userId != _currentUserId)
              .toList();
          emit();
        }, onError: controller.addError));
      },
      onCancel: () => Future.wait(subs.map((s) => s.cancel())),
    );
    return controller.stream;
  }

  /// The alert, or null if it is over.
  Future<Alert?> getOpenAlert(String alertId) async {
    final doc = await _db.collection('alerts').doc(alertId).get();
    if (!doc.exists) return null;
    final alert = Alert.fromDoc(doc);
    final open = alert.status == AlertStatus.active ||
        alert.status == AlertStatus.connected;
    return open ? alert : null;
  }

  // ─── Submit response + auto-create connection (responder action) ──────────
  // Returns the connectionId so responder navigates directly to chat.

  Future<String> submitResponse({
    required String alertId,
    required bool shareContact,
    required double distanceMeters,
  }) async {
    final uid = _currentUserId;

    // Fetch responder's user profile for name + phone
    final userDoc = await _db.collection('users').doc(uid).get();
    final userData = userDoc.data() ?? {};
    final responderName = userData['name'] as String? ?? 'Anonymous';
    final responderPhone =
        shareContact ? userData['phone_number'] as String? : null;

    // Fetch alert to get victimId
    final alertDoc = await _db.collection('alerts').doc(alertId).get();
    final alertData = alertDoc.data() ?? {};
    final victimId = alertData['userId'] as String? ?? '';

    // Check if this responder already responded
    final existing = await _db
        .collection('alerts')
        .doc(alertId)
        .collection('responses')
        .where('responderId', isEqualTo: uid)
        .get();
    if (existing.docs.isNotEmpty) {
      // Already responded — return existing connection
      final existingConn = await _db
          .collection('connections')
          .where('alertId', isEqualTo: alertId)
          .where('responderId', isEqualTo: uid)
          .where('status', isEqualTo: ConnectionStatus.active.name)
          .limit(1)
          .get();
      if (existingConn.docs.isNotEmpty) return existingConn.docs.first.id;
    }

    // Check max 10 responders
    final responderCount = existing.docs.length;
    if (responderCount >= 10) {
      throw Exception('Maximum responders reached for this alert');
    }

    final batch = _db.batch();
    final responseRef = _db
        .collection('alerts')
        .doc(alertId)
        .collection('responses')
        .doc(_uuid.v4());
    final connectionRef = _db.collection('connections').doc(_uuid.v4());

    // Create response document
    batch.set(responseRef, {
      'alertId': alertId,
      'responderId': uid,
      'responderName': responderName,
      'distanceMeters': distanceMeters,
      'shareContact': shareContact,
      'status': ResponseStatus.accepted.name,
      'createdAt': FieldValue.serverTimestamp(),
    });

    // Auto-create connection immediately (no victim acceptance needed)
    batch.set(connectionRef, {
      'alertId': alertId,
      'victimId': victimId,
      'responderId': uid,
      'responderName': responderName,
      'responderPhone': responderPhone,
      'shareContact': shareContact,
      'status': ConnectionStatus.active.name,
      'isResolved': false,
      'createdAt': FieldValue.serverTimestamp(),
    });

    // Increment responder count + mark alert as connected
    batch.update(_db.collection('alerts').doc(alertId), {
      'responderCount': FieldValue.increment(1),
      'status': AlertStatus.connected.name,
    });

    await batch.commit();
    return connectionRef.id;
  }

  // ─── Watch all connections for a victim's active alert ────────────────────

  Stream<List<Connection>> watchConnectionsForAlert(String alertId) {
    return _db
        .collection('connections')
        .where('alertId', isEqualTo: alertId)
        // The database rules only allow reading your own connections.
        .where('victimId', isEqualTo: _currentUserId)
        .where('status', isEqualTo: ConnectionStatus.active.name)
        .snapshots()
        .map((s) => s.docs.map(Connection.fromDoc).toList());
  }

  // ─── Watch a single connection ────────────────────────────────────────────

  Stream<Connection?> watchConnection(String connectionId) {
    return _db
        .collection('connections')
        .doc(connectionId)
        .snapshots()
        .map((s) => s.exists ? Connection.fromDoc(s) : null);
  }

  // ─── Send chat message ────────────────────────────────────────────────────

  Future<void> sendMessage({
    required String connectionId,
    required String text,
  }) async {
    if (text.trim().isEmpty) return;
    await _db
        .collection('connections')
        .doc(connectionId)
        .collection('messages')
        .add({
      'senderId': _currentUserId,
      'text': text.trim(),
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  // ─── Watch messages ───────────────────────────────────────────────────────

  Stream<List<ChatMessage>> watchMessages(String connectionId) {
    return _db
        .collection('connections')
        .doc(connectionId)
        .collection('messages')
        .orderBy('createdAt')
        .snapshots()
        .map((s) => s.docs.map(ChatMessage.fromDoc).toList());
  }

  // ─── End single connection (responder drops off) ──────────────────────────

  Future<void> endConnection(String connectionId) async {
    await _db.collection('connections').doc(connectionId).update({
      'status': ConnectionStatus.inactive.name,
      'isResolved': false,
      'endedAt': FieldValue.serverTimestamp(),
    });
  }

  // ─── Resolve alert (victim confirms "I'm safe") ───────────────────────────
  // Marks alert resolved, closes all active connections with isResolved=true.

  Future<void> resolveAlert(String alertId) async {
    final batch = _db.batch();

    batch.update(_db.collection('alerts').doc(alertId), {
      'status': AlertStatus.resolved.name,
      'resolvedAt': FieldValue.serverTimestamp(),
    });

    final conns = await _db
        .collection('connections')
        .where('alertId', isEqualTo: alertId)
        // The database rules only allow reading your own connections.
        .where('victimId', isEqualTo: _currentUserId)
        .where('status', isEqualTo: ConnectionStatus.active.name)
        .get();

    for (final doc in conns.docs) {
      batch.update(doc.reference, {
        'status': ConnectionStatus.inactive.name,
        'isResolved': true,
        'resolvedAt': FieldValue.serverTimestamp(),
      });
    }

    await batch.commit();
  }

  // ─── Get distance to alert ────────────────────────────────────────────────

  Future<double> getDistanceToAlert(Alert alert) async {
    final pos = await LocationService().getCurrentPosition();
    if (pos == null) return 0;
    return Geolocator.distanceBetween(
      pos.latitude,
      pos.longitude,
      alert.location.latitude,
      alert.location.longitude,
    );
  }
}
