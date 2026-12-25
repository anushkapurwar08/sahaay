import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Shown after a fall. Closes with true if an SOS should be sent (the countdown
/// ran out, or the user asked for help) and false if the user is okay.
class FallCountdownDialog extends StatefulWidget {
  final int seconds;
  const FallCountdownDialog({super.key, this.seconds = 15});

  @override
  State<FallCountdownDialog> createState() => _FallCountdownDialogState();
}

class _FallCountdownDialogState extends State<FallCountdownDialog> {
  late int _left = widget.seconds;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    HapticFeedback.vibrate();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_left <= 1) {
        _close(true);
        return;
      }
      HapticFeedback.vibrate();
      setState(() => _left--);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _close(bool sendSos) {
    // Only the first answer counts.
    if (_timer == null) return;
    _timer?.cancel();
    _timer = null;
    Navigator.of(context).pop(sendSos);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: AlertDialog(
        backgroundColor: const Color(0xFF1E293B),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Did you fall?',
            style: TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.w700)),
        content: Text('Sending an SOS to people nearby in $_left seconds.',
            style: const TextStyle(
                color: Colors.white70, fontSize: 15, height: 1.5)),
        actions: [
          TextButton(
            onPressed: () => _close(true),
            child: const Text('Send SOS now',
                style: TextStyle(color: Color(0xFFF87171))),
          ),
          FilledButton(
            onPressed: () => _close(false),
            style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF16A34A)),
            child: const Text("I'm okay"),
          ),
        ],
      ),
    );
  }
}
