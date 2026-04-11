import 'package:cloud_firestore/cloud_firestore.dart';

// ─── Community ─────────────────────────────────────────────────────────────────

class Community {
  final String id; // e.g. "delhi"
  final String handle; // e.g. "delhi"
  final String displayName; // e.g. "s/delhi"
  final String description;
  final String city;
  final double lat;
  final double lng;
  final int memberCount;

  const Community({
    required this.id,
    required this.handle,
    required this.displayName,
    required this.description,
    required this.city,
    required this.lat,
    required this.lng,
    this.memberCount = 0,
  });

  factory Community.fromDoc(DocumentSnapshot doc) {
    final d = doc.data() as Map<String, dynamic>;
    return Community(
      id: doc.id,
      handle: d['handle'] as String? ?? doc.id,
      displayName: d['displayName'] as String? ?? 's/${doc.id}',
      description: d['description'] as String? ?? '',
      city: d['city'] as String? ?? '',
      lat: (d['lat'] as num?)?.toDouble() ?? 0,
      lng: (d['lng'] as num?)?.toDouble() ?? 0,
      memberCount: (d['memberCount'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toMap() => {
        'handle': handle,
        'displayName': displayName,
        'description': description,
        'city': city,
        'lat': lat,
        'lng': lng,
        'memberCount': memberCount,
      };
}

// ─── Community Post ────────────────────────────────────────────────────────────

class CommunityPost {
  final String id;
  final String communityId;
  final String communityHandle;
  final String authorId;
  final String authorHandle;
  final String content;
  final bool isAnonymous;
  final int sameCount;
  final int commentCount;
  final DateTime createdAt;

  CommunityPost({
    required this.id,
    required this.communityId,
    required this.communityHandle,
    required this.authorId,
    required this.authorHandle,
    required this.content,
    required this.isAnonymous,
    required this.sameCount,
    required this.commentCount,
    required this.createdAt,
  });

  factory CommunityPost.fromDoc(DocumentSnapshot doc) {
    final d = doc.data() as Map<String, dynamic>;
    return CommunityPost(
      id: doc.id,
      communityId: d['communityId'] as String? ?? '',
      communityHandle: d['communityHandle'] as String? ?? '',
      authorId: d['authorId'] as String? ?? '',
      authorHandle: d['authorHandle'] as String? ?? 'u/unknown',
      content: d['content'] as String? ?? '',
      isAnonymous: d['isAnonymous'] as bool? ?? true,
      sameCount: (d['sameCount'] as num?)?.toInt() ?? 0,
      commentCount: (d['commentCount'] as num?)?.toInt() ?? 0,
      createdAt: (d['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toMap() => {
        'communityId': communityId,
        'communityHandle': communityHandle,
        'authorId': authorId,
        'authorHandle': authorHandle,
        'content': content,
        'isAnonymous': isAnonymous,
        'sameCount': sameCount,
        'commentCount': commentCount,
        'createdAt': Timestamp.fromDate(createdAt),
      };

  CommunityPost copyWith({int? sameCount, int? commentCount}) => CommunityPost(
        id: id,
        communityId: communityId,
        communityHandle: communityHandle,
        authorId: authorId,
        authorHandle: authorHandle,
        content: content,
        isAnonymous: isAnonymous,
        sameCount: sameCount ?? this.sameCount,
        commentCount: commentCount ?? this.commentCount,
        createdAt: createdAt,
      );
}

// ─── Post Comment ──────────────────────────────────────────────────────────────

class PostComment {
  final String id;
  final String postId;
  final String communityId;
  final String authorId;
  final String authorHandle;
  final String content;
  final bool isAnonymous;
  final DateTime createdAt;

  PostComment({
    required this.id,
    required this.postId,
    required this.communityId,
    required this.authorId,
    required this.authorHandle,
    required this.content,
    required this.isAnonymous,
    required this.createdAt,
  });

  factory PostComment.fromDoc(DocumentSnapshot doc) {
    final d = doc.data() as Map<String, dynamic>;
    return PostComment(
      id: doc.id,
      postId: d['postId'] as String? ?? '',
      communityId: d['communityId'] as String? ?? '',
      authorId: d['authorId'] as String? ?? '',
      authorHandle: d['authorHandle'] as String? ?? 'u/unknown',
      content: d['content'] as String? ?? '',
      isAnonymous: d['isAnonymous'] as bool? ?? false,
      createdAt: (d['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toMap() => {
        'postId': postId,
        'communityId': communityId,
        'authorId': authorId,
        'authorHandle': authorHandle,
        'content': content,
        'isAnonymous': isAnonymous,
        'createdAt': Timestamp.fromDate(createdAt),
      };
}

// ─── Conversation (Community DM) ───────────────────────────────────────────────

class Conversation {
  final String id;
  final List<String> participantIds;
  final Map<String, String> participantHandles; // uid → handle
  final String? initiatedFromPostId;
  final String? postContentPreview;
  final String lastMessage;
  final DateTime lastMessageAt;

  Conversation({
    required this.id,
    required this.participantIds,
    required this.participantHandles,
    this.initiatedFromPostId,
    this.postContentPreview,
    required this.lastMessage,
    required this.lastMessageAt,
  });

  factory Conversation.fromDoc(DocumentSnapshot doc) {
    final d = doc.data() as Map<String, dynamic>;
    final rawHandles = d['participantHandles'] as Map<String, dynamic>?;
    final handles = rawHandles?.map((k, v) => MapEntry(k, v as String)) ?? {};
    return Conversation(
      id: doc.id,
      participantIds: List<String>.from(d['participantIds'] ?? []),
      participantHandles: handles,
      initiatedFromPostId: d['initiatedFromPostId'] as String?,
      postContentPreview: d['postContentPreview'] as String?,
      lastMessage: d['lastMessage'] as String? ?? '',
      lastMessageAt:
          (d['lastMessageAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toMap() => {
        'participantIds': participantIds,
        'participantHandles': participantHandles,
        'initiatedFromPostId': initiatedFromPostId,
        'postContentPreview': postContentPreview,
        'lastMessage': lastMessage,
        'lastMessageAt': Timestamp.fromDate(lastMessageAt),
      };

  String partnerHandle(String myId) {
    final pid =
        participantIds.firstWhere((id) => id != myId, orElse: () => '');
    return participantHandles[pid] ?? 'u/unknown';
  }

  String partnerIdFor(String myId) =>
      participantIds.firstWhere((id) => id != myId, orElse: () => '');
}

// ─── Direct Message ────────────────────────────────────────────────────────────

class DirectMessage {
  final String id;
  final String conversationId;
  final String senderId;
  final String text;
  final DateTime createdAt;

  DirectMessage({
    required this.id,
    required this.conversationId,
    required this.senderId,
    required this.text,
    required this.createdAt,
  });

  factory DirectMessage.fromDoc(DocumentSnapshot doc) {
    final d = doc.data() as Map<String, dynamic>;
    return DirectMessage(
      id: doc.id,
      conversationId: d['conversationId'] as String? ?? '',
      senderId: d['senderId'] as String? ?? '',
      text: d['text'] as String? ?? '',
      createdAt: (d['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toMap() => {
        'conversationId': conversationId,
        'senderId': senderId,
        'text': text,
        'createdAt': Timestamp.fromDate(createdAt),
      };
}
