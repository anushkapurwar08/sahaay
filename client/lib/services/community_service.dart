import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../models/community_models.dart';

// ─── Hardcoded demo communities ────────────────────────────────────────────────

const List<Community> kDemoCommunities = [
  Community(
    id: 'delhi',
    handle: 'delhi',
    displayName: 's/delhi',
    description: 'Safety & incident reports for Delhi NCR residents',
    city: 'Delhi',
    lat: 28.6139,
    lng: 77.2090,
  ),
  Community(
    id: 'bangalore',
    handle: 'bangalore',
    displayName: 's/bangalore',
    description: 'Safety community for Bangalore residents',
    city: 'Bangalore',
    lat: 12.9716,
    lng: 77.5946,
  ),
  Community(
    id: 'mumbai',
    handle: 'mumbai',
    displayName: 's/mumbai',
    description: 'Safety community for Mumbai & MMR',
    city: 'Mumbai',
    lat: 19.0760,
    lng: 72.8777,
  ),
  Community(
    id: 'hyderabad',
    handle: 'hyderabad',
    displayName: 's/hyderabad',
    description: 'Safety community for Hyderabad residents',
    city: 'Hyderabad',
    lat: 17.3850,
    lng: 78.4867,
  ),
  Community(
    id: 'pune',
    handle: 'pune',
    displayName: 's/pune',
    description: 'Safety community for Pune residents',
    city: 'Pune',
    lat: 18.5204,
    lng: 73.8567,
  ),
  Community(
    id: 'chennai',
    handle: 'chennai',
    displayName: 's/chennai',
    description: 'Safety community for Chennai residents',
    city: 'Chennai',
    lat: 13.0827,
    lng: 80.2707,
  ),
];

// ─── GPS bounding boxes (lat/lng) for city detection ──────────────────────────

const List<Map<String, Object>> _kCityBounds = [
  {
    'id': 'delhi',
    'latMin': 28.4,
    'latMax': 28.9,
    'lngMin': 76.8,
    'lngMax': 77.5
  },
  {
    'id': 'bangalore',
    'latMin': 12.7,
    'latMax': 13.2,
    'lngMin': 77.3,
    'lngMax': 77.8
  },
  {
    'id': 'mumbai',
    'latMin': 18.8,
    'latMax': 19.3,
    'lngMin': 72.7,
    'lngMax': 73.1
  },
  {
    'id': 'hyderabad',
    'latMin': 17.2,
    'latMax': 17.6,
    'lngMin': 78.3,
    'lngMax': 78.7
  },
  {
    'id': 'pune',
    'latMin': 18.4,
    'latMax': 18.7,
    'lngMin': 73.7,
    'lngMax': 74.1
  },
  {
    'id': 'chennai',
    'latMin': 12.9,
    'latMax': 13.3,
    'lngMin': 80.0,
    'lngMax': 80.3
  },
];

// ─── Service ───────────────────────────────────────────────────────────────────

class CommunityService {
  static final CommunityService _instance = CommunityService._internal();
  factory CommunityService() => _instance;
  CommunityService._internal();

  final _db = FirebaseFirestore.instance;

  // ── Utility ──────────────────────────────────────────────────────────────────

  /// Derives a stable community handle from a Firebase UID.
  static String handleFromUid(String uid) {
    final short = uid.length >= 8 ? uid.substring(0, 8) : uid;
    return 'u/$short';
  }

  static String get _myId =>
      FirebaseAuth.instance.currentUser?.uid ?? '';

  static String get myHandle => handleFromUid(_myId);

  // ── Communities ───────────────────────────────────────────────────────────────

  List<Community> get allCommunities =>
      List.unmodifiable(kDemoCommunities);

  /// Case-insensitive search; strips leading "s/" prefix.
  List<Community> searchCommunities(String query) {
    if (query.trim().isEmpty) return allCommunities;
    final q = query.toLowerCase().replaceAll('s/', '').trim();
    return kDemoCommunities
        .where((c) =>
            c.handle.contains(q) ||
            c.city.toLowerCase().contains(q) ||
            c.displayName.toLowerCase().contains(q))
        .toList();
  }

  /// Returns the matching community for the given GPS coordinates, or null.
  Community? suggestByLocation(double lat, double lng) {
    for (final b in _kCityBounds) {
      if (lat >= (b['latMin'] as double) &&
          lat <= (b['latMax'] as double) &&
          lng >= (b['lngMin'] as double) &&
          lng <= (b['lngMax'] as double)) {
        try {
          return kDemoCommunities.firstWhere((c) => c.id == b['id']);
        } catch (_) {}
      }
    }
    return null;
  }

  // ── Follow / Unfollow ─────────────────────────────────────────────────────────

  Future<void> followCommunity(String communityId) async {
    if (_myId.isEmpty) return;
    await _db.collection('users').doc(_myId).set(
      {'followedCommunities': FieldValue.arrayUnion([communityId])},
      SetOptions(merge: true),
    );
  }

  Future<void> unfollowCommunity(String communityId) async {
    if (_myId.isEmpty) return;
    await _db.collection('users').doc(_myId).set(
      {'followedCommunities': FieldValue.arrayRemove([communityId])},
      SetOptions(merge: true),
    );
  }

  Stream<List<String>> watchFollowedCommunities() {
    if (_myId.isEmpty) return Stream.value([]);
    return _db.collection('users').doc(_myId).snapshots().map((doc) {
      if (!doc.exists) return <String>[];
      final d = doc.data() as Map<String, dynamic>;
      return List<String>.from(d['followedCommunities'] ?? []);
    });
  }

  // ── Posts ─────────────────────────────────────────────────────────────────────

  Stream<List<CommunityPost>> watchCommunityPosts(String communityId) =>
      _db
          .collection('posts')
          .where('communityId', isEqualTo: communityId)
          .orderBy('createdAt', descending: true)
          .limit(60)
          .snapshots()
          .map((s) => s.docs.map(CommunityPost.fromDoc).toList());

  Stream<List<CommunityPost>> watchFeed(List<String> communityIds) {
    if (communityIds.isEmpty) return Stream.value([]);
    final ids = communityIds.take(10).toList();
    return _db
        .collection('posts')
        .where('communityId', whereIn: ids)
        .orderBy('createdAt', descending: true)
        .limit(60)
        .snapshots()
        .map((s) => s.docs.map(CommunityPost.fromDoc).toList());
  }

  Future<String> createPost({
    required String communityId,
    required String communityHandle,
    required String content,
    required bool isAnonymous,
  }) async {
    if (_myId.isEmpty) throw Exception('Not signed in');
    final handle = isAnonymous ? 'Anonymous' : myHandle;
    final ref = _db.collection('posts').doc();
    await ref.set({
      'communityId': communityId,
      'communityHandle': communityHandle,
      'authorId': _myId,
      'authorHandle': handle,
      'content': content,
      'isAnonymous': isAnonymous,
      'sameCount': 0,
      'commentCount': 0,
      'createdAt': FieldValue.serverTimestamp(),
    });
    return ref.id;
  }

  // ── "Experienced the same" reactions ─────────────────────────────────────────

  Stream<bool> watchHasReacted(String postId) {
    if (_myId.isEmpty) return Stream.value(false);
    return _db
        .collection('posts')
        .doc(postId)
        .collection('experienced')
        .doc(_myId)
        .snapshots()
        .map((d) => d.exists);
  }

  Future<void> toggleSame(String postId) async {
    if (_myId.isEmpty) return;
    final reactionRef = _db
        .collection('posts')
        .doc(postId)
        .collection('experienced')
        .doc(_myId);
    final postRef = _db.collection('posts').doc(postId);

    await _db.runTransaction((tx) async {
      final snap = await tx.get(reactionRef);
      if (snap.exists) {
        tx.delete(reactionRef);
        tx.update(postRef, {'sameCount': FieldValue.increment(-1)});
      } else {
        tx.set(reactionRef, {
          'userId': _myId,
          'at': FieldValue.serverTimestamp(),
        });
        tx.update(postRef, {'sameCount': FieldValue.increment(1)});
      }
    });
  }

  // ── Comments ──────────────────────────────────────────────────────────────────

  Stream<List<PostComment>> watchComments(String postId) =>
      _db
          .collection('posts')
          .doc(postId)
          .collection('comments')
          .orderBy('createdAt', descending: false)
          .snapshots()
          .map((s) => s.docs.map(PostComment.fromDoc).toList());

  Future<void> addComment({
    required String postId,
    required String communityId,
    required String content,
    required bool isAnonymous,
  }) async {
    if (_myId.isEmpty) return;
    final handle = isAnonymous ? 'Anonymous' : myHandle;
    final batch = _db.batch();

    final commentRef = _db
        .collection('posts')
        .doc(postId)
        .collection('comments')
        .doc();
    batch.set(commentRef, {
      'postId': postId,
      'communityId': communityId,
      'authorId': _myId,
      'authorHandle': handle,
      'content': content,
      'isAnonymous': isAnonymous,
      'createdAt': FieldValue.serverTimestamp(),
    });
    batch.update(_db.collection('posts').doc(postId), {
      'commentCount': FieldValue.increment(1),
    });
    await batch.commit();
  }
}
