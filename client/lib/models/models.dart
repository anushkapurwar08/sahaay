import 'package:cloud_firestore/cloud_firestore.dart';

// ─── User Model ───────────────────────────────────────────────────────────────

class SahaayUser {
  final String userId;
  final String name;
  final String phoneNumber;
  final String? profilePhotoUrl;
  final GeoPoint location;
  final String geohash;
  final bool isAvailableForHelp;
  final DateTime lastActive;

  SahaayUser({
    required this.userId,
    required this.name,
    required this.phoneNumber,
    this.profilePhotoUrl,
    required this.location,
    required this.geohash,
    required this.isAvailableForHelp,
    required this.lastActive,
  });

  factory SahaayUser.fromDoc(DocumentSnapshot doc) {
    final d = doc.data() as Map<String, dynamic>;
    return SahaayUser.fromMap(doc.id, d);
  }

  factory SahaayUser.fromMap(String id, Map<String, dynamic> d) {
    return SahaayUser(
      userId: id,
      name: d['name'] ?? 'Anonymous',
      phoneNumber: d['phone_number'] ?? '',
      profilePhotoUrl: d['profile_photo_url'],
      location: d['location'] as GeoPoint? ?? const GeoPoint(0, 0),
      geohash: d['geohash'] ?? '',
      isAvailableForHelp: d['is_available_for_help'] ?? false,
      lastActive: (d['last_active'] as Timestamp?)?.toDate() ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toMap() => {
        'name': name,
        'phone_number': phoneNumber,
        'profile_photo_url': profilePhotoUrl,
        'location': location,
        'geohash': geohash,
        'is_available_for_help': isAvailableForHelp,
        'last_active': Timestamp.fromDate(lastActive),
      };
}

// ─── Alert ────────────────────────────────────────────────────────────────────

enum AlertStatus { active, connected, resolved, expired }

class Alert {
  final String alertId;
  final String userId;
  final GeoPoint location;
  final AlertStatus status;
  final DateTime createdAt;

  Alert({
    required this.alertId,
    required this.userId,
    required this.location,
    required this.status,
    required this.createdAt,
  });

  factory Alert.fromDoc(DocumentSnapshot doc) {
    final d = doc.data() as Map<String, dynamic>;
    return Alert(
      alertId: doc.id,
      userId: d['userId'] ?? '',
      location: d['location'] as GeoPoint? ?? const GeoPoint(0, 0),
      status: AlertStatus.values.firstWhere(
        (s) => s.name == (d['status'] as String?)?.toLowerCase(),
        orElse: () => AlertStatus.active,
      ),
      createdAt: (d['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toMap() => {
        'userId': userId,
        'location': location,
        'status': status.name,
        'createdAt': Timestamp.fromDate(createdAt),
      };
}

// ─── Alert Response ───────────────────────────────────────────────────────────

// Keep ResponseMode for backward compat with ConnectionScreen call checks
enum ResponseMode { chat, phone, both }
enum ResponseStatus { pending, accepted, rejected, expired }

class AlertResponse {
  final String responseId;
  final String alertId;
  final String responderId;
  final String responderName;
  final double distanceMeters;
  final bool shareContact; // true = responder shares name + phone + live location
  final ResponseStatus status;
  final DateTime createdAt;

  AlertResponse({
    required this.responseId,
    required this.alertId,
    required this.responderId,
    required this.responderName,
    required this.distanceMeters,
    required this.shareContact,
    required this.status,
    required this.createdAt,
  });

  factory AlertResponse.fromDoc(DocumentSnapshot doc) {
    final d = doc.data() as Map<String, dynamic>;
    return AlertResponse(
      responseId: doc.id,
      alertId: d['alertId'] ?? '',
      responderId: d['responderId'] ?? '',
      responderName: d['responderName'] ?? 'Anonymous',
      distanceMeters: (d['distanceMeters'] as num?)?.toDouble() ?? 0,
      shareContact: d['shareContact'] as bool? ?? false,
      status: ResponseStatus.values.firstWhere(
        (s) => s.name == d['status'],
        orElse: () => ResponseStatus.pending,
      ),
      createdAt: (d['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toMap() => {
        'alertId': alertId,
        'responderId': responderId,
        'responderName': responderName,
        'distanceMeters': distanceMeters,
        'shareContact': shareContact,
        'status': status.name,
        'createdAt': Timestamp.fromDate(createdAt),
      };
}

// ─── Connection ───────────────────────────────────────────────────────────────

enum ConnectionStatus { active, inactive }

class Connection {
  final String connectionId;
  final String alertId;
  final String victimId;
  final String responderId;
  final String responderName;
  final String? responderPhone; // only populated when shareContact=true
  final bool shareContact;
  final ConnectionStatus status;
  final bool isResolved; // true when victim confirmed "I'm safe"
  final DateTime createdAt;

  Connection({
    required this.connectionId,
    required this.alertId,
    required this.victimId,
    required this.responderId,
    required this.responderName,
    this.responderPhone,
    required this.shareContact,
    required this.status,
    required this.isResolved,
    required this.createdAt,
  });

  factory Connection.fromDoc(DocumentSnapshot doc) {
    final d = doc.data() as Map<String, dynamic>;
    return Connection(
      connectionId: doc.id,
      alertId: d['alertId'] ?? '',
      victimId: d['victimId'] ?? '',
      responderId: d['responderId'] ?? '',
      responderName: d['responderName'] ?? 'Anonymous',
      responderPhone: d['responderPhone'] as String?,
      shareContact: d['shareContact'] as bool? ?? false,
      status: ConnectionStatus.values.firstWhere(
        (s) => s.name == d['status'],
        orElse: () => ConnectionStatus.active,
      ),
      isResolved: d['isResolved'] as bool? ?? false,
      createdAt: (d['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
    );
  }
}

// ─── Chat Message ─────────────────────────────────────────────────────────────

class ChatMessage {
  final String messageId;
  final String senderId;
  final String text;
  final DateTime createdAt;

  ChatMessage({
    required this.messageId,
    required this.senderId,
    required this.text,
    required this.createdAt,
  });

  factory ChatMessage.fromDoc(DocumentSnapshot doc) {
    final d = doc.data() as Map<String, dynamic>;
    return ChatMessage(
      messageId: doc.id,
      senderId: d['senderId'] ?? '',
      text: d['text'] ?? '',
      createdAt: (d['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toMap() => {
        'senderId': senderId,
        'text': text,
        'createdAt': Timestamp.fromDate(createdAt),
      };
}

// ─── Legacy SOS models (kept for compatibility) ───────────────────────────────

enum SosStatus { active, resolved, expired }

class SosEvent {
  final String sosId;
  final String triggeredBy;
  final GeoPoint location;
  final DateTime timestamp;
  final SosStatus status;
  final List<String> responders;

  SosEvent({
    required this.sosId,
    required this.triggeredBy,
    required this.location,
    required this.timestamp,
    required this.status,
    required this.responders,
  });

  factory SosEvent.fromDoc(DocumentSnapshot doc) {
    final d = doc.data() as Map<String, dynamic>;
    return SosEvent(
      sosId: doc.id,
      triggeredBy: d['triggered_by'] ?? '',
      location: d['location'] as GeoPoint? ?? const GeoPoint(0, 0),
      timestamp: (d['timestamp'] as Timestamp?)?.toDate() ?? DateTime.now(),
      status: SosStatus.values.firstWhere(
        (s) => s.name == (d['status'] as String?)?.toLowerCase(),
        orElse: () => SosStatus.active,
      ),
      responders: List<String>.from(d['responders'] ?? []),
    );
  }

  factory SosEvent.fromMap(String id, Map<String, dynamic> d) {
    return SosEvent(
      sosId: id,
      triggeredBy: d['triggered_by'] ?? '',
      location: d['location'] is GeoPoint
          ? d['location'] as GeoPoint
          : GeoPoint(
              (d['location']?['lat'] as num?)?.toDouble() ?? 0,
              (d['location']?['lng'] as num?)?.toDouble() ?? 0,
            ),
      timestamp: d['timestamp'] is Timestamp
          ? (d['timestamp'] as Timestamp).toDate()
          : DateTime.tryParse(d['timestamp'] ?? '') ?? DateTime.now(),
      status: SosStatus.values.firstWhere(
        (s) => s.name == (d['status'] as String?)?.toLowerCase(),
        orElse: () => SosStatus.active,
      ),
      responders: List<String>.from(d['responders'] ?? []),
    );
  }

  Map<String, dynamic> toMap() => {
        'triggered_by': triggeredBy,
        'location': location,
        'timestamp': Timestamp.fromDate(timestamp),
        'status': status.name.toUpperCase(), // what firestore.rules expects
        'responders': responders,
      };
}
