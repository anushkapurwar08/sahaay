import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../models/community_models.dart';
import 'community_service.dart';

class ChatService {
  static final ChatService _instance = ChatService._internal();
  factory ChatService() => _instance;
  ChatService._internal();

  final _db = FirebaseFirestore.instance;

  String get _myId => FirebaseAuth.instance.currentUser?.uid ?? '';

  // ── Get or create conversation ────────────────────────────────────────────────

  /// Returns the conversation ID, creating a new one if needed.
  /// [fromPostId] / [postContentPreview] are stored for context.
  Future<String> getOrCreateConversation({
    required String partnerId,
    required String partnerHandle,
    String? fromPostId,
    String? postContentPreview,
  }) async {
    // Check for existing conversation with this partner
    final existing = await _db
        .collection('conversations')
        .where('participantIds', arrayContains: _myId)
        .get();

    for (final doc in existing.docs) {
      final ids = List<String>.from(doc['participantIds'] ?? []);
      if (ids.contains(partnerId)) return doc.id;
    }

    // Create new
    final ref = _db.collection('conversations').doc();
    final preview = postContentPreview != null
        ? (postContentPreview.length > 100
            ? '${postContentPreview.substring(0, 100)}…'
            : postContentPreview)
        : null;

    await ref.set({
      'participantIds': [_myId, partnerId],
      'participantHandles': {
        _myId: CommunityService.myHandle,
        partnerId: partnerHandle,
      },
      'initiatedFromPostId': fromPostId,
      'postContentPreview': preview,
      'lastMessage': '',
      'lastMessageAt': FieldValue.serverTimestamp(),
    });
    return ref.id;
  }

  // ── Conversations list ────────────────────────────────────────────────────────

  Stream<List<Conversation>> watchConversations() {
    if (_myId.isEmpty) return Stream.value([]);
    return _db
        .collection('conversations')
        .where('participantIds', arrayContains: _myId)
        .orderBy('lastMessageAt', descending: true)
        .snapshots()
        .map((s) => s.docs.map(Conversation.fromDoc).toList());
  }

  // ── Messages ──────────────────────────────────────────────────────────────────

  Stream<List<DirectMessage>> watchMessages(String conversationId) =>
      _db
          .collection('conversations')
          .doc(conversationId)
          .collection('messages')
          .orderBy('createdAt', descending: false)
          .snapshots()
          .map((s) => s.docs.map(DirectMessage.fromDoc).toList());

  Future<void> sendMessage({
    required String conversationId,
    required String text,
  }) async {
    if (_myId.isEmpty || text.trim().isEmpty) return;
    final trimmed = text.trim();
    final batch = _db.batch();

    final msgRef = _db
        .collection('conversations')
        .doc(conversationId)
        .collection('messages')
        .doc();
    batch.set(msgRef, {
      'conversationId': conversationId,
      'senderId': _myId,
      'text': trimmed,
      'createdAt': FieldValue.serverTimestamp(),
    });
    batch.update(_db.collection('conversations').doc(conversationId), {
      'lastMessage': trimmed,
      'lastMessageAt': FieldValue.serverTimestamp(),
    });
    await batch.commit();
  }
}
