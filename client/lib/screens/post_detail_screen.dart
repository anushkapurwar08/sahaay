import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../models/community_models.dart';
import '../services/community_service.dart';
import '../services/chat_service.dart';
import 'direct_message_screen.dart';

class PostDetailScreen extends StatefulWidget {
  const PostDetailScreen({super.key, required this.post});
  final CommunityPost post;

  @override
  State<PostDetailScreen> createState() => _PostDetailScreenState();
}

class _PostDetailScreenState extends State<PostDetailScreen> {
  final _commentCtrl = TextEditingController();
  bool _commentAnon = true;
  bool _sending = false;
  String? _myId;

  @override
  void initState() {
    super.initState();
    _myId = FirebaseAuth.instance.currentUser?.uid;
  }

  @override
  void dispose() {
    _commentCtrl.dispose();
    super.dispose();
  }

  String _timeAgo(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return '${(diff.inDays / 7).floor()}w ago';
  }

  Future<void> _sendComment() async {
    final text = _commentCtrl.text.trim();
    if (text.isEmpty) return;
    setState(() => _sending = true);
    await CommunityService().addComment(
      postId: widget.post.id,
      communityId: widget.post.communityId,
      content: text,
      isAnonymous: _commentAnon,
    );
    _commentCtrl.clear();
    if (mounted) setState(() => _sending = false);
  }

  Future<void> _openDm({
    required String partnerId,
    required String partnerHandle,
  }) async {
    final convId = await ChatService().getOrCreateConversation(
      partnerId: partnerId,
      partnerHandle: partnerHandle,
      fromPostId: widget.post.id,
      postContentPreview: widget.post.content,
    );
    if (mounted) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => DirectMessageScreen(
            conversationId: convId,
            partnerHandle: partnerHandle,
            postContextPreview: widget.post.content,
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final post = widget.post;
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: const Color(0xFFF8FAFC),
        elevation: 0,
        foregroundColor: const Color(0xFF0F172A),
        title: Text(
          's/${post.communityHandle}',
          style: const TextStyle(
            color: Color(0xFF0F172A),
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: CustomScrollView(
              slivers: [
                // ── Post content ───────────────────────────────────────────
                SliverToBoxAdapter(
                  child: Container(
                    color: Colors.white,
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Community + time
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0xFFDC2626)
                                    .withOpacity(0.08),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                's/${post.communityHandle}',
                                style: const TextStyle(
                                  color: Color(0xFFDC2626),
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const Spacer(),
                            Text(
                              _timeAgo(post.createdAt),
                              style: const TextStyle(
                                color: Color(0xFF94A3B8),
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),

                        // Full content
                        Text(
                          post.content,
                          style: const TextStyle(
                            color: Color(0xFF0F172A),
                            fontSize: 15,
                            height: 1.6,
                          ),
                        ),
                        const SizedBox(height: 14),

                        // Author row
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
                              post.isAnonymous
                                  ? 'Anonymous'
                                  : post.authorHandle,
                              style: const TextStyle(
                                color: Color(0xFF94A3B8),
                                fontSize: 13,
                              ),
                            ),
                            const Spacer(),
                            // DM button only for non-anonymous authors
                            if (!post.isAnonymous &&
                                post.authorId != _myId)
                              GestureDetector(
                                onTap: () => _openDm(
                                  partnerId: post.authorId,
                                  partnerHandle: post.authorHandle,
                                ),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF0F172A)
                                        .withOpacity(0.06),
                                    borderRadius:
                                        BorderRadius.circular(8),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.chat_bubble_outline_rounded,
                                        size: 13,
                                        color: Color(0xFF0F172A),
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        'Message ${post.authorHandle}',
                                        style: const TextStyle(
                                          color: Color(0xFF0F172A),
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 20),

                        // Experienced the same CTA
                        StreamBuilder<bool>(
                          stream: CommunityService()
                              .watchHasReacted(post.id),
                          builder: (context, snap) {
                            final reacted = snap.data ?? false;
                            return _SameButton(
                              postId: post.id,
                              sameCount: post.sameCount,
                              reacted: reacted,
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ),

                // ── Comments header ────────────────────────────────────────
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: StreamBuilder<List<PostComment>>(
                      stream: CommunityService()
                          .watchComments(post.id),
                      builder: (context, snap) {
                        final count = snap.data?.length ?? 0;
                        return Text(
                          count == 0
                              ? 'Comments'
                              : '$count comment${count == 1 ? '' : 's'}',
                          style: const TextStyle(
                            color: Color(0xFF0F172A),
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        );
                      },
                    ),
                  ),
                ),

                // ── Comments list ──────────────────────────────────────────
                StreamBuilder<List<PostComment>>(
                  stream: CommunityService().watchComments(post.id),
                  builder: (context, snap) {
                    final comments = snap.data ?? [];
                    if (snap.connectionState ==
                            ConnectionState.waiting &&
                        comments.isEmpty) {
                      return const SliverToBoxAdapter(
                        child: SizedBox(
                          height: 60,
                          child: Center(
                            child: CircularProgressIndicator(
                                color: Color(0xFFDC2626),
                                strokeWidth: 2),
                          ),
                        ),
                      );
                    }
                    if (comments.isEmpty) {
                      return const SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(16, 4, 16, 20),
                          child: Text(
                            'No comments yet. Share your thoughts.',
                            style: TextStyle(
                              color: Color(0xFF94A3B8),
                              fontSize: 13,
                            ),
                          ),
                        ),
                      );
                    }
                    return SliverList(
                      delegate: SliverChildBuilderDelegate(
                        (context, i) => _CommentTile(
                          comment: comments[i],
                          myId: _myId ?? '',
                          timeAgo: _timeAgo(comments[i].createdAt),
                          onMessageAuthor: (!comments[i].isAnonymous &&
                                  comments[i].authorId != _myId)
                              ? () => _openDm(
                                    partnerId: comments[i].authorId,
                                    partnerHandle:
                                        comments[i].authorHandle,
                                  )
                              : null,
                        ),
                        childCount: comments.length,
                      ),
                    );
                  },
                ),

                const SliverToBoxAdapter(child: SizedBox(height: 16)),
              ],
            ),
          ),

          // ── Comment input ────────────────────────────────────────────────
          _buildCommentInput(),
        ],
      ),
    );
  }

  Widget _buildCommentInput() {
    return Container(
      color: Colors.white,
      padding: EdgeInsets.fromLTRB(
          12, 10, 12, 10 + MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        top: false,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            // Anonymous toggle icon
            GestureDetector(
              onTap: () =>
                  setState(() => _commentAnon = !_commentAnon),
              child: Padding(
                padding: const EdgeInsets.only(bottom: 10, right: 8),
                child: Icon(
                  _commentAnon
                      ? Icons.person_off_outlined
                      : Icons.person_outline_rounded,
                  size: 20,
                  color: _commentAnon
                      ? const Color(0xFF64748B)
                      : const Color(0xFFDC2626),
                ),
              ),
            ),
            // Text field
            Expanded(
              child: TextField(
                controller: _commentCtrl,
                maxLines: 4,
                minLines: 1,
                style: const TextStyle(
                    color: Color(0xFF0F172A), fontSize: 14),
                decoration: InputDecoration(
                  hintText: _commentAnon
                      ? 'Comment anonymously...'
                      : 'Comment as ${CommunityService.myHandle}...',
                  hintStyle: const TextStyle(
                      color: Color(0xFF94A3B8), fontSize: 14),
                  filled: true,
                  fillColor: const Color(0xFFF8FAFC),
                  contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14, vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(20),
                    borderSide:
                        const BorderSide(color: Color(0xFFE2E8F0)),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(20),
                    borderSide:
                        const BorderSide(color: Color(0xFFE2E8F0)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(20),
                    borderSide:
                        const BorderSide(color: Color(0xFFDC2626)),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            // Send button
            GestureDetector(
              onTap: _sending ? null : _sendComment,
              child: Container(
                width: 38,
                height: 38,
                decoration: const BoxDecoration(
                  color: Color(0xFFDC2626),
                  shape: BoxShape.circle,
                ),
                child: _sending
                    ? const Padding(
                        padding: EdgeInsets.all(10),
                        child: CircularProgressIndicator(
                            color: Colors.white, strokeWidth: 2))
                    : const Icon(Icons.send_rounded,
                        color: Colors.white, size: 18),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── "Experienced the same" big button ────────────────────────────────────────

class _SameButton extends StatelessWidget {
  const _SameButton({
    required this.postId,
    required this.sameCount,
    required this.reacted,
  });
  final String postId;
  final int sameCount;
  final bool reacted;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: GestureDetector(
        onTap: () => CommunityService().toggleSame(postId),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(
            color: reacted
                ? const Color(0xFFDC2626).withOpacity(0.1)
                : const Color(0xFF0F172A).withOpacity(0.04),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: reacted
                  ? const Color(0xFFDC2626).withOpacity(0.4)
                  : const Color(0xFF0F172A).withOpacity(0.1),
              width: reacted ? 1.5 : 1,
            ),
          ),
          child: Column(
            children: [
              Text(
                '🤝',
                style: TextStyle(fontSize: reacted ? 26 : 22),
              ),
              const SizedBox(height: 6),
              Text(
                reacted
                    ? 'You experienced this too'
                    : 'Experienced the same?',
                style: TextStyle(
                  color: reacted
                      ? const Color(0xFFDC2626)
                      : const Color(0xFF0F172A),
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (sameCount > 0) ...[
                const SizedBox(height: 3),
                Text(
                  '$sameCount ${sameCount == 1 ? 'person' : 'people'} experienced this',
                  style: const TextStyle(
                    color: Color(0xFF64748B),
                    fontSize: 12,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ─── Comment tile ─────────────────────────────────────────────────────────────

class _CommentTile extends StatelessWidget {
  const _CommentTile({
    required this.comment,
    required this.myId,
    required this.timeAgo,
    this.onMessageAuthor,
  });
  final PostComment comment;
  final String myId;
  final String timeAgo;
  final VoidCallback? onMessageAuthor;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Avatar
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: comment.isAnonymous
                  ? const Color(0xFFE2E8F0)
                  : const Color(0xFFDC2626).withOpacity(0.1),
              shape: BoxShape.circle,
            ),
            child: Center(
              child: Icon(
                comment.isAnonymous
                    ? Icons.person_off_outlined
                    : Icons.person_outline_rounded,
                size: 15,
                color: comment.isAnonymous
                    ? const Color(0xFF94A3B8)
                    : const Color(0xFFDC2626),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Handle + time + message button
                Row(
                  children: [
                    Text(
                      comment.isAnonymous
                          ? 'Anonymous'
                          : comment.authorHandle,
                      style: const TextStyle(
                        color: Color(0xFF0F172A),
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      timeAgo,
                      style: const TextStyle(
                        color: Color(0xFF94A3B8),
                        fontSize: 11,
                      ),
                    ),
                    const Spacer(),
                    if (onMessageAuthor != null)
                      GestureDetector(
                        onTap: onMessageAuthor,
                        child: const Icon(
                          Icons.chat_bubble_outline_rounded,
                          size: 15,
                          color: Color(0xFF94A3B8),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  comment.content,
                  style: const TextStyle(
                    color: Color(0xFF334155),
                    fontSize: 14,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
