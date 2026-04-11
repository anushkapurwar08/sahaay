import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import '../models/models.dart';
import '../services/alert_service.dart';
import '../services/location_service.dart';
import 'connection_screen.dart';

class ResponderScreen extends StatefulWidget {
  final Alert alert;
  const ResponderScreen({super.key, required this.alert});

  @override
  State<ResponderScreen> createState() => _ResponderScreenState();
}

class _ResponderScreenState extends State<ResponderScreen> {
  bool _submitting = false;
  double _distanceMeters = 0;

  @override
  void initState() {
    super.initState();
    _calculateDistance();
  }

  Future<void> _calculateDistance() async {
    final pos = await LocationService().getCurrentPosition();
    if (pos != null && mounted) {
      final d = Geolocator.distanceBetween(
        pos.latitude,
        pos.longitude,
        widget.alert.location.latitude,
        widget.alert.location.longitude,
      );
      setState(() => _distanceMeters = d);
    }
  }

  // ── "I'll respond" → show share contact dialog ────────────────────────────
  void _showShareContactDialog() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => _ShareContactSheet(
        onYes: () {
          Navigator.pop(context);
          _submitResponse(shareContact: true);
        },
        onNo: () {
          Navigator.pop(context);
          _submitResponse(shareContact: false);
        },
      ),
    );
  }

  Future<void> _submitResponse({required bool shareContact}) async {
    if (_submitting) return;
    setState(() => _submitting = true);

    try {
      final connectionId = await AlertService().submitResponse(
        alertId: widget.alert.alertId,
        shareContact: shareContact,
        distanceMeters: _distanceMeters,
      );

      if (!mounted) return;

      // Navigate directly to ConnectionScreen — connection is auto-created
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => StreamBuilder<Connection?>(
            stream: AlertService().watchConnection(connectionId),
            builder: (ctx, snap) {
              if (!snap.hasData || snap.data == null) {
                return const Scaffold(
                  backgroundColor: Color(0xFF0F172A),
                  body: Center(
                    child: CircularProgressIndicator(
                        color: Color(0xFFDC2626)),
                  ),
                );
              }
              return ConnectionScreen(connection: snap.data!);
            },
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() => _submitting = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(e.toString()),
          backgroundColor: const Color(0xFF0F172A),
        ));
      }
    }
  }

  String get _distanceLabel {
    if (_distanceMeters < 100) return 'Very close';
    if (_distanceMeters < 1000) return '${_distanceMeters.round()}m away';
    return '${(_distanceMeters / 1000).toStringAsFixed(1)}km away';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0F172A),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Alert badge
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFFDC2626).withOpacity(0.15),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                      color: const Color(0xFFDC2626).withOpacity(0.3)),
                ),
                child: const Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.warning_rounded,
                      color: Color(0xFFDC2626), size: 14),
                  SizedBox(width: 6),
                  Text('SOS ALERT',
                      style: TextStyle(
                          color: Color(0xFFDC2626),
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1)),
                ]),
              ),

              const SizedBox(height: 32),

              const Text('Someone nearby\nneeds help',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 32,
                      fontWeight: FontWeight.w700,
                      height: 1.2)),

              const SizedBox(height: 16),

              Row(children: [
                const Icon(Icons.location_on_outlined,
                    color: Colors.white54, size: 16),
                const SizedBox(width: 6),
                Text(_distanceLabel,
                    style: const TextStyle(
                        color: Colors.white54, fontSize: 14)),
              ]),

              const Spacer(),

              // Privacy info card
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.05),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(children: [
                  const Icon(Icons.shield_outlined,
                      color: Colors.white54, size: 18),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      "You'll be asked if you want to share your contact with them.",
                      style: TextStyle(
                          color: Colors.white.withOpacity(0.5),
                          fontSize: 12,
                          height: 1.5),
                    ),
                  ),
                ]),
              ),

              const SizedBox(height: 16),

              // Help button
              SizedBox(
                width: double.infinity,
                height: 56,
                child: ElevatedButton(
                  onPressed: _submitting ? null : _showShareContactDialog,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFDC2626),
                    disabledBackgroundColor:
                        const Color(0xFFDC2626).withOpacity(0.4),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                    elevation: 0,
                  ),
                  child: _submitting
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                              color: Colors.white, strokeWidth: 2.5))
                      : const Text("I'll respond",
                          style: TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w700)),
                ),
              ),

              const SizedBox(height: 12),

              SizedBox(
                width: double.infinity,
                height: 48,
                child: TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text('Not now',
                      style: TextStyle(
                          color: Colors.white.withOpacity(0.4),
                          fontSize: 14)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Share contact bottom sheet ─────────────────────────────────────────────────

class _ShareContactSheet extends StatelessWidget {
  final VoidCallback onYes;
  final VoidCallback onNo;
  const _ShareContactSheet({required this.onYes, required this.onNo});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFF1E293B),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.fromLTRB(
          24, 20, 24, MediaQuery.of(context).padding.bottom + 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(bottom: 24),
              decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(2)),
            ),
          ),

          const Text('Share your contact\nwith the victim?',
              style: TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  height: 1.3)),

          const SizedBox(height: 8),
          Text('They can see your name, phone number and live location.',
              style: TextStyle(
                  color: Colors.white.withOpacity(0.5),
                  fontSize: 13,
                  height: 1.5)),

          const SizedBox(height: 28),

          // YES option
          GestureDetector(
            onTap: onYes,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFF4ADE80).withOpacity(0.1),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                    color: const Color(0xFF4ADE80).withOpacity(0.3)),
              ),
              child: Row(children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: const Color(0xFF4ADE80).withOpacity(0.15),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.share_location_rounded,
                      color: Color(0xFF4ADE80), size: 20),
                ),
                const SizedBox(width: 14),
                const Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Yes, share contact',
                            style: TextStyle(
                                color: Color(0xFF4ADE80),
                                fontSize: 15,
                                fontWeight: FontWeight.w700)),
                        SizedBox(height: 2),
                        Text('Name + phone + live location shared',
                            style: TextStyle(
                                color: Colors.white38, fontSize: 12)),
                      ]),
                ),
                const Icon(Icons.chevron_right_rounded,
                    color: Color(0xFF4ADE80), size: 20),
              ]),
            ),
          ),

          const SizedBox(height: 12),

          // NO option
          GestureDetector(
            onTap: onNo,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.05),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.white12),
              ),
              child: Row(children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.08),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.chat_bubble_outline_rounded,
                      color: Colors.white70, size: 20),
                ),
                const SizedBox(width: 14),
                const Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('No, chat only',
                            style: TextStyle(
                                color: Colors.white,
                                fontSize: 15,
                                fontWeight: FontWeight.w600)),
                        SizedBox(height: 2),
                        Text('Only your name and chat enabled',
                            style: TextStyle(
                                color: Colors.white38, fontSize: 12)),
                      ]),
                ),
                const Icon(Icons.chevron_right_rounded,
                    color: Colors.white38, size: 20),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}
