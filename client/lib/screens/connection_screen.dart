import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/models.dart';
import '../services/alert_service.dart';

class ConnectionScreen extends StatefulWidget {
  final Connection connection;
  const ConnectionScreen({super.key, required this.connection});

  @override
  State<ConnectionScreen> createState() => _ConnectionScreenState();
}

class _ConnectionScreenState extends State<ConnectionScreen> {
  final _msgController = TextEditingController();
  final _scrollController = ScrollController();
  bool _sending = false;
  bool _resolvedBannerDismissed = false;

  String get _myId =>
      FirebaseAuth.instance.currentUser?.uid ?? 'test_user';

  bool get _isResolved =>
      widget.connection.isResolved ||
      widget.connection.status == ConnectionStatus.inactive;

  bool get _canCall =>
      widget.connection.shareContact &&
      widget.connection.responderPhone != null &&
      widget.connection.responderPhone!.isNotEmpty;

  Future<void> _send() async {
    if (_isResolved) return;
    final text = _msgController.text.trim();
    if (text.isEmpty) return;
    setState(() => _sending = true);
    _msgController.clear();
    await AlertService().sendMessage(
      connectionId: widget.connection.connectionId,
      text: text,
    );
    setState(() => _sending = false);
    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _callResponder() async {
    final phone = widget.connection.responderPhone;
    if (phone == null || phone.isEmpty) return;
    final uri = Uri(scheme: 'tel', path: phone);
    if (await canLaunchUrl(uri)) await launchUrl(uri);
  }

  Future<void> _endConnection() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: Colors.white,
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('End connection?',
            style: TextStyle(
                color: Color(0xFF0F172A), fontWeight: FontWeight.w700)),
        content: const Text('This will close the chat with this responder.',
            style: TextStyle(color: Color(0xFF64748B))),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel',
                style: TextStyle(color: Color(0xFF64748B)))),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('End',
                style: TextStyle(
                    color: Color(0xFFDC2626),
                    fontWeight: FontWeight.w600))),
        ],
      ),
    );
    if (confirm == true) {
      await AlertService().endConnection(widget.connection.connectionId);
      if (mounted) Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEmergencyResolved =
        widget.connection.isResolved && !_resolvedBannerDismissed;

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded,
              color: Color(0xFF0F172A)),
          onPressed: () => Navigator.pop(context),
        ),
        title: Row(children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: const Color(0xFFDC2626).withOpacity(0.08),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.person_rounded,
                color: Color(0xFFDC2626), size: 16),
          ),
          const SizedBox(width: 10),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(widget.connection.responderName,
                style: const TextStyle(
                    color: Color(0xFF0F172A),
                    fontSize: 15,
                    fontWeight: FontWeight.w600)),
            Text(
              _isResolved ? 'Disconnected' : 'Connected',
              style: TextStyle(
                  color: _isResolved
                      ? const Color(0xFF64748B)
                      : const Color(0xFF16A34A),
                  fontSize: 11),
            ),
          ]),
        ]),
        actions: [
          if (_canCall && !_isResolved)
            IconButton(
              icon: const Icon(Icons.phone_rounded,
                  color: Color(0xFF16A34A), size: 22),
              onPressed: _callResponder,
            ),
          if (!_isResolved)
            IconButton(
              icon: const Icon(Icons.close_rounded,
                  color: Color(0xFF0F172A), size: 22),
              onPressed: _endConnection,
            ),
        ],
      ),
      body: Column(children: [
        // ── Emergency resolved banner ──────────────────────────────────
        if (isEmergencyResolved)
          Container(
            width: double.infinity,
            padding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            color: const Color(0xFF4ADE80).withOpacity(0.12),
            child: Row(children: [
              const Icon(Icons.check_circle_rounded,
                  color: Color(0xFF16A34A), size: 18),
              const SizedBox(width: 10),
              const Expanded(
                child: Text('Emergency resolved — victim is safe',
                    style: TextStyle(
                        color: Color(0xFF16A34A),
                        fontSize: 13,
                        fontWeight: FontWeight.w600)),
              ),
              GestureDetector(
                onTap: () =>
                    setState(() => _resolvedBannerDismissed = true),
                child: const Icon(Icons.close_rounded,
                    color: Color(0xFF16A34A), size: 16),
              ),
            ]),
          )
        // ── Normal connection status banner ────────────────────────────
        else
          Container(
            width: double.infinity,
            padding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            color: _isResolved
                ? const Color(0xFF64748B).withOpacity(0.08)
                : const Color(0xFF16A34A).withOpacity(0.08),
            child: Row(children: [
              Icon(
                _isResolved
                    ? Icons.info_outline_rounded
                    : Icons.check_circle_outline_rounded,
                color: _isResolved
                    ? const Color(0xFF64748B)
                    : const Color(0xFF16A34A),
                size: 15,
              ),
              const SizedBox(width: 8),
              Text(
                _isResolved
                    ? 'This connection has ended — chat history preserved'
                    : _connectionLabel,
                style: TextStyle(
                    color: _isResolved
                        ? const Color(0xFF64748B)
                        : const Color(0xFF16A34A),
                    fontSize: 12,
                    fontWeight: FontWeight.w500),
              ),
            ]),
          ),

        // ── Messages ───────────────────────────────────────────────────
        Expanded(
          child: StreamBuilder<List<ChatMessage>>(
            stream:
                AlertService().watchMessages(widget.connection.connectionId),
            builder: (context, snap) {
              final messages = snap.data ?? [];

              if (messages.isEmpty) {
                return Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.chat_bubble_outline_rounded,
                          size: 40,
                          color: const Color(0xFF0F172A).withOpacity(0.15)),
                      const SizedBox(height: 12),
                      Text('Start the conversation',
                          style: TextStyle(
                              color:
                                  const Color(0xFF0F172A).withOpacity(0.35),
                              fontSize: 14)),
                    ],
                  ),
                );
              }

              WidgetsBinding.instance
                  .addPostFrameCallback((_) => _scrollToBottom());

              return ListView.builder(
                controller: _scrollController,
                padding: const EdgeInsets.symmetric(
                    horizontal: 16, vertical: 12),
                itemCount: messages.length,
                itemBuilder: (_, i) => _buildMessage(messages[i]),
              );
            },
          ),
        ),

        // ── Input bar ──────────────────────────────────────────────────
        if (!_isResolved)
          Container(
            color: Colors.white,
            padding: EdgeInsets.only(
              left: 16,
              right: 8,
              top: 10,
              bottom: MediaQuery.of(context).padding.bottom + 10,
            ),
            child: Row(children: [
              Expanded(
                child: TextField(
                  controller: _msgController,
                  style: const TextStyle(
                      color: Color(0xFF0F172A), fontSize: 15),
                  decoration: InputDecoration(
                    hintText: 'Message...',
                    hintStyle: TextStyle(
                        color: const Color(0xFF0F172A).withOpacity(0.3),
                        fontSize: 15),
                    filled: true,
                    fillColor: const Color(0xFFF8FAFC),
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 10),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: BorderSide.none),
                  ),
                  onSubmitted: (_) => _send(),
                  textInputAction: TextInputAction.send,
                ),
              ),
              const SizedBox(width: 8),
              GestureDetector(
                onTap: _sending ? null : _send,
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: const BoxDecoration(
                      color: Color(0xFFDC2626), shape: BoxShape.circle),
                  child: _sending
                      ? const Padding(
                          padding: EdgeInsets.all(12),
                          child: CircularProgressIndicator(
                              color: Colors.white, strokeWidth: 2))
                      : const Icon(Icons.send_rounded,
                          color: Colors.white, size: 18),
                ),
              ),
            ]),
          )
        else
          Container(
            color: Colors.white,
            padding: EdgeInsets.only(
              left: 16,
              right: 16,
              top: 12,
              bottom: MediaQuery.of(context).padding.bottom + 12,
            ),
            child: Text(
              'Chat ended — messages are preserved for your records',
              textAlign: TextAlign.center,
              style: TextStyle(
                  color: const Color(0xFF64748B).withOpacity(0.7),
                  fontSize: 12),
            ),
          ),
      ]),
    );
  }

  String get _connectionLabel {
    if (widget.connection.shareContact) {
      return widget.connection.responderPhone != null
          ? 'Contact shared — chat + call enabled'
          : 'Chat enabled — contact shared';
    }
    return 'Chat enabled — name only shared';
  }

  Widget _buildMessage(ChatMessage msg) {
    final isMe = msg.senderId == _myId;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        mainAxisAlignment:
            isMe ? MainAxisAlignment.end : MainAxisAlignment.start,
        children: [
          Container(
            constraints: BoxConstraints(
                maxWidth: MediaQuery.of(context).size.width * 0.72),
            padding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: isMe ? const Color(0xFFDC2626) : Colors.white,
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(16),
                topRight: const Radius.circular(16),
                bottomLeft: Radius.circular(isMe ? 16 : 4),
                bottomRight: Radius.circular(isMe ? 4 : 16),
              ),
              boxShadow: [
                BoxShadow(
                    color: Colors.black.withOpacity(0.04),
                    blurRadius: 4,
                    offset: const Offset(0, 1))
              ],
            ),
            child: Text(msg.text,
                style: TextStyle(
                    color: isMe ? Colors.white : const Color(0xFF0F172A),
                    fontSize: 14,
                    height: 1.4)),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _msgController.dispose();
    _scrollController.dispose();
    super.dispose();
  }
}
