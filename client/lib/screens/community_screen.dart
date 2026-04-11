import 'dart:async';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../models/community_models.dart';
import '../services/community_service.dart';
import '../services/location_service.dart';
import 'create_post_screen.dart';
import 'post_detail_screen.dart';

class CommunityScreen extends StatefulWidget {
  const CommunityScreen({super.key});
  @override
  State<CommunityScreen> createState() => _CommunityScreenState();
}

class _CommunityScreenState extends State<CommunityScreen> {
  final _svc = CommunityService();
  String? _myId;

  List<String> _followedIds = [];
  String? _activeCommunityId; // null = "All"
  Community? _gpsSuggestion;

  StreamSubscription<List<String>>? _followSub;

  @override
  void initState() {
    super.initState();
    _myId = FirebaseAuth.instance.currentUser?.uid;
    _init();
  }

  Future<void> _init() async {
    // GPS suggestion (fire and forget)
    LocationService().getCurrentPosition().then((pos) {
      if (pos != null && mounted) {
        setState(() {
          _gpsSuggestion =
              _svc.suggestByLocation(pos.latitude, pos.longitude);
        });
      }
    });

    // Watch followed communities
    _followSub = _svc.watchFollowedCommunities().listen((ids) {
      if (!mounted) return;
      setState(() {
        _followedIds = ids;
        // If active community was unfollowed, reset
        if (_activeCommunityId != null &&
            !ids.contains(_activeCommunityId)) {
          _activeCommunityId = ids.isNotEmpty ? null : null;
        }
      });
    });
  }

  @override
  void dispose() {
    _followSub?.cancel();
    super.dispose();
  }

  // ── Helpers ───────────────────────────────────────────────────────────────────

  Community? _communityById(String id) {
    try {
      return _svc.allCommunities.firstWhere((c) => c.id == id);
    } catch (_) {
      return null;
    }
  }

  String _timeAgo(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m';
    if (diff.inHours < 24) return '${diff.inHours}h';
    if (diff.inDays < 7) return '${diff.inDays}d';
    return '${(diff.inDays / 7).floor()}w';
  }

  void _showDiscover() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _DiscoverSheet(
        allCommunities: _svc.allCommunities,
        followedIds: _followedIds,
        gpsSuggestion: _gpsSuggestion,
        onFollow: (id) async {
          await _svc.followCommunity(id);
        },
        onUnfollow: (id) async {
          await _svc.unfollowCommunity(id);
        },
      ),
    );
  }

  // ── Build ─────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: const Text(
          'Community',
          style: TextStyle(
            color: Color(0xFF0F172A),
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        backgroundColor: const Color(0xFFF8FAFC),
        elevation: 0,
        automaticallyImplyLeading: false,
        actions: [
          IconButton(
            onPressed: _showDiscover,
            icon: const Icon(Icons.search_rounded, color: Color(0xFF0F172A)),
            tooltip: 'Find communities',
          ),
        ],
      ),
      body: Column(
        children: [
          _buildPillRow(),
          const Divider(
              height: 1, thickness: 1, color: Color(0xFFE2E8F0)),
          Expanded(child: _buildBody()),
        ],
      ),
      floatingActionButton: _followedIds.isNotEmpty
          ? FloatingActionButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => CreatePostScreen(
                    preSelectedCommunityId:
                        _activeCommunityId ?? _followedIds.first,
                    followedIds: _followedIds,
                  ),
                ),
              ),
              backgroundColor: const Color(0xFFDC2626),
              elevation: 4,
              child: const Icon(Icons.edit_rounded, color: Colors.white),
            )
          : null,
    );
  }

  // ── Community pills ───────────────────────────────────────────────────────────

  Widget _buildPillRow() {
    return SizedBox(
      height: 52,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        children: [
          if (_followedIds.length > 1) ...[
            _Pill(
              label: 'All',
              selected: _activeCommunityId == null,
              onTap: () => setState(() => _activeCommunityId = null),
            ),
            const SizedBox(width: 8),
          ],
          for (final id in _followedIds) ...[
            _Pill(
              label: _communityById(id)?.displayName ?? 's/$id',
              selected: _activeCommunityId == id ||
                  (_followedIds.length == 1 && _activeCommunityId == null),
              onTap: () => setState(() => _activeCommunityId = id),
            ),
            const SizedBox(width: 8),
          ],
          _Pill(
            label: '+ Discover',
            selected: false,
            onTap: _showDiscover,
            isAction: true,
          ),
        ],
      ),
    );
  }

  // ── Body ──────────────────────────────────────────────────────────────────────

  Widget _buildBody() {
    if (_followedIds.isEmpty) return _buildDiscoverState();

    final stream = _activeCommunityId != null
        ? _svc.watchCommunityPosts(_activeCommunityId!)
        : _svc.watchFeed(_followedIds);

    return StreamBuilder<List<CommunityPost>>(
      stream: stream,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting &&
            !snap.hasData) {
          return const Center(
            child: CircularProgressIndicator(color: Color(0xFFDC2626)),
          );
        }
        final posts = snap.data ?? [];
        if (posts.isEmpty) {
          return _buildEmptyCommunity();
        }
        return ListView.separated(
          padding: const EdgeInsets.only(top: 4, bottom: 80),
          itemCount: posts.length,
          separatorBuilder: (_, __) =>
              const Divider(height: 1, color: Color(0xFFE2E8F0)),
          itemBuilder: (context, i) => _PostCard(
            post: posts[i],
            myId: _myId ?? '',
            timeAgo: _timeAgo(posts[i].createdAt),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (_) => PostDetailScreen(post: posts[i])),
            ),
          ),
        );
      },
    );
  }

  Widget _buildEmptyCommunity() {
    final label = _activeCommunityId != null
        ? (_communityById(_activeCommunityId!)?.displayName ??
            's/$_activeCommunityId')
        : 'your communities';
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.forum_outlined,
                size: 52, color: Color(0xFFCBD5E1)),
            const SizedBox(height: 16),
            Text(
              'No posts in $label yet',
              style: const TextStyle(
                color: Color(0xFF64748B),
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            const Text(
              'Be the first to share an experience',
              style: TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDiscoverState() {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 80),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_gpsSuggestion != null) ...[
            _GpsBanner(
              community: _gpsSuggestion!,
              onJoin: () async {
                await _svc.followCommunity(_gpsSuggestion!.id);
                if (mounted) {
                  setState(() =>
                      _activeCommunityId = _gpsSuggestion!.id);
                }
              },
            ),
            const SizedBox(height: 24),
          ],
          const Text(
            'Choose your city',
            style: TextStyle(
              color: Color(0xFF0F172A),
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Follow communities to see posts in your feed',
            style: TextStyle(color: Color(0xFF64748B), fontSize: 13),
          ),
          const SizedBox(height: 14),
          ...kDemoCommunities.map(
            (c) => _CommunityRow(
              community: c,
              isFollowed: _followedIds.contains(c.id),
              onFollow: () => _svc.followCommunity(c.id),
              onUnfollow: () => _svc.unfollowCommunity(c.id),
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Pill chip ─────────────────────────────────────────────────────────────────

class _Pill extends StatelessWidget {
  const _Pill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.isAction = false,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool isAction;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? const Color(0xFFDC2626)
              : isAction
                  ? const Color(0xFF0F172A).withOpacity(0.06)
                  : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected
                ? const Color(0xFFDC2626)
                : const Color(0xFF0F172A).withOpacity(0.12),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: selected
                ? Colors.white
                : isAction
                    ? const Color(0xFF0F172A)
                    : const Color(0xFF475569),
          ),
        ),
      ),
    );
  }
}

// ─── Post card ─────────────────────────────────────────────────────────────────

class _PostCard extends StatelessWidget {
  const _PostCard({
    required this.post,
    required this.myId,
    required this.timeAgo,
    required this.onTap,
  });

  final CommunityPost post;
  final String myId;
  final String timeAgo;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Community + time row
            Row(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color:
                        const Color(0xFFDC2626).withOpacity(0.08),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    's/${post.communityHandle}',
                    style: const TextStyle(
                      color: Color(0xFFDC2626),
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.2,
                    ),
                  ),
                ),
                const Spacer(),
                Text(
                  timeAgo,
                  style: const TextStyle(
                    color: Color(0xFF94A3B8),
                    fontSize: 12,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // Content
            Text(
              post.content,
              style: const TextStyle(
                color: Color(0xFF0F172A),
                fontSize: 14,
                height: 1.5,
              ),
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 10),

            // Author + actions row
            Row(
              children: [
                Icon(
                  post.isAnonymous
                      ? Icons.person_off_outlined
                      : Icons.person_outline_rounded,
                  size: 14,
                  color: const Color(0xFF94A3B8),
                ),
                const SizedBox(width: 4),
                Text(
                  post.isAnonymous ? 'Anonymous' : post.authorHandle,
                  style: const TextStyle(
                    color: Color(0xFF94A3B8),
                    fontSize: 12,
                  ),
                ),
                const Spacer(),

                // Experienced the same — live reaction
                StreamBuilder<bool>(
                  stream: CommunityService().watchHasReacted(post.id),
                  builder: (context, snap) {
                    final reacted = snap.data ?? false;
                    return _ReactionButton(
                      postId: post.id,
                      sameCount: post.sameCount,
                      reacted: reacted,
                    );
                  },
                ),
                const SizedBox(width: 12),

                // Comment count
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.chat_bubble_outline_rounded,
                        size: 15, color: Color(0xFF94A3B8)),
                    const SizedBox(width: 4),
                    Text(
                      '${post.commentCount}',
                      style: const TextStyle(
                        color: Color(0xFF94A3B8),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Reaction button ──────────────────────────────────────────────────────────

class _ReactionButton extends StatelessWidget {
  const _ReactionButton({
    required this.postId,
    required this.sameCount,
    required this.reacted,
  });
  final String postId;
  final int sameCount;
  final bool reacted;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => CommunityService().toggleSame(postId),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: reacted
              ? const Color(0xFFDC2626).withOpacity(0.1)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: reacted
                ? const Color(0xFFDC2626).withOpacity(0.4)
                : const Color(0xFF0F172A).withOpacity(0.12),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '🤝',
              style: TextStyle(fontSize: reacted ? 13 : 12),
            ),
            const SizedBox(width: 4),
            Text(
              sameCount > 0
                  ? '$sameCount'
                  : 'Experienced the same',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: reacted
                    ? const Color(0xFFDC2626)
                    : const Color(0xFF64748B),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── GPS suggestion banner ────────────────────────────────────────────────────

class _GpsBanner extends StatelessWidget {
  const _GpsBanner({required this.community, required this.onJoin});
  final Community community;
  final VoidCallback onJoin;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFDC2626).withOpacity(0.05),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: const Color(0xFFDC2626).withOpacity(0.15),
        ),
      ),
      child: Row(
        children: [
          const Icon(Icons.location_on_rounded,
              color: Color(0xFFDC2626), size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'You\'re near ${community.city}',
                  style: const TextStyle(
                    color: Color(0xFF0F172A),
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  community.displayName,
                  style: const TextStyle(
                    color: Color(0xFF64748B),
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          GestureDetector(
            onTap: onJoin,
            child: Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              decoration: BoxDecoration(
                color: const Color(0xFFDC2626),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Text(
                'Join',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Community row (in discover list) ────────────────────────────────────────

class _CommunityRow extends StatelessWidget {
  const _CommunityRow({
    required this.community,
    required this.isFollowed,
    required this.onFollow,
    required this.onUnfollow,
  });
  final Community community;
  final bool isFollowed;
  final VoidCallback onFollow;
  final VoidCallback onUnfollow;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        padding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: const Color(0xFFDC2626).withOpacity(0.08),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Center(
                child: Text(
                  community.city.substring(0, 1),
                  style: const TextStyle(
                    color: Color(0xFFDC2626),
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    community.displayName,
                    style: const TextStyle(
                      color: Color(0xFF0F172A),
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    community.description,
                    style: const TextStyle(
                      color: Color(0xFF64748B),
                      fontSize: 12,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            GestureDetector(
              onTap: isFollowed ? onUnfollow : onFollow,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                padding: const EdgeInsets.symmetric(
                    horizontal: 14, vertical: 7),
                decoration: BoxDecoration(
                  color: isFollowed
                      ? Colors.white
                      : const Color(0xFFDC2626),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: isFollowed
                        ? const Color(0xFFDC2626)
                        : const Color(0xFFDC2626),
                  ),
                ),
                child: Text(
                  isFollowed ? 'Following' : 'Follow',
                  style: TextStyle(
                    color: isFollowed
                        ? const Color(0xFFDC2626)
                        : Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Discover bottom sheet ────────────────────────────────────────────────────

class _DiscoverSheet extends StatefulWidget {
  const _DiscoverSheet({
    required this.allCommunities,
    required this.followedIds,
    required this.gpsSuggestion,
    required this.onFollow,
    required this.onUnfollow,
  });
  final List<Community> allCommunities;
  final List<String> followedIds;
  final Community? gpsSuggestion;
  final Future<void> Function(String) onFollow;
  final Future<void> Function(String) onUnfollow;

  @override
  State<_DiscoverSheet> createState() => _DiscoverSheetState();
}

class _DiscoverSheetState extends State<_DiscoverSheet> {
  final _ctrl = TextEditingController();
  List<Community> _results = [];
  late List<String> _localFollowed;

  @override
  void initState() {
    super.initState();
    _results = widget.allCommunities;
    _localFollowed = List<String>.from(widget.followedIds);
    _ctrl.addListener(_onSearch);
  }

  void _onSearch() {
    setState(() {
      _results = CommunityService().searchCommunities(_ctrl.text);
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFFF8FAFC),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Handle
          Center(
            child: Container(
              margin: const EdgeInsets.only(top: 12),
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0xFF0F172A).withOpacity(0.15),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          // Header
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: Text(
              'Find communities',
              style: TextStyle(
                color: Color(0xFF0F172A),
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          // Search field
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              controller: _ctrl,
              autofocus: true,
              style: const TextStyle(
                  color: Color(0xFF0F172A), fontSize: 14),
              decoration: InputDecoration(
                hintText: 'Search by city (e.g. Delhi)',
                hintStyle: const TextStyle(
                    color: Color(0xFF94A3B8), fontSize: 14),
                prefixIcon: const Icon(Icons.search_rounded,
                    color: Color(0xFF94A3B8), size: 20),
                filled: true,
                fillColor: Colors.white,
                contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14, vertical: 12),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide:
                      const BorderSide(color: Color(0xFFDC2626)),
                ),
              ),
            ),
          ),
          // Community list
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 340),
            child: ListView.builder(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
              itemCount: _results.length,
              itemBuilder: (context, i) {
                final c = _results[i];
                final followed = _localFollowed.contains(c.id);
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _CommunityRow(
                    community: c,
                    isFollowed: followed,
                    onFollow: () async {
                      await widget.onFollow(c.id);
                      if (mounted) {
                        setState(() => _localFollowed.add(c.id));
                      }
                    },
                    onUnfollow: () async {
                      await widget.onUnfollow(c.id);
                      if (mounted) {
                        setState(() => _localFollowed.remove(c.id));
                      }
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
