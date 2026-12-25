import 'package:flutter/material.dart';
import '../services/fall_watch_service.dart';

/// Lets the user pick when fall detection runs. Closes with the chosen mode.
class FallSettingsSheet extends StatelessWidget {
  final FallMode current;
  final bool canRunWhenClosed;
  const FallSettingsSheet({
    super.key,
    required this.current,
    required this.canRunWhenClosed,
  });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(24, 20, 24, 8),
          child: Text('Fall detection',
              style: TextStyle(
                  color: Color(0xFF0F172A),
                  fontSize: 18,
                  fontWeight: FontWeight.w700)),
        ),
        if (canRunWhenClosed)
          _option(context, FallMode.always, 'All the time',
              'Also when Sahaay is closed. Uses more battery.'),
        _option(context, FallMode.whileOpen, 'Only while Sahaay is open',
            'Stops when you leave the app.'),
        _option(context, FallMode.off, 'Off', 'The SOS button still works.'),
        const SizedBox(height: 12),
      ]),
    );
  }

  Widget _option(
      BuildContext context, FallMode mode, String title, String detail) {
    final selected = mode == current;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 24),
      leading: Icon(
          selected
              ? Icons.radio_button_checked_rounded
              : Icons.radio_button_off_rounded,
          color: selected ? const Color(0xFF16A34A) : Colors.black38),
      title: Text(title),
      subtitle: Text(detail),
      onTap: () => Navigator.of(context).pop(mode),
    );
  }
}

/// Explains what always-on detection needs, before Android's own prompts.
class FallPermissionDialog extends StatelessWidget {
  const FallPermissionDialog({super.key});

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Watch for falls when Sahaay is closed?'),
      content: const Text(
        'If you fall, Sahaay asks if you are okay. With no answer in '
        '15 seconds, it sends an SOS with your location to people nearby.\n\n'
        'Your phone will ask you to allow location, notifications and '
        'background battery use. A small notification stays on while Sahaay '
        'is watching. You can turn this off any time.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Not now'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Turn on'),
        ),
      ],
    );
  }
}
