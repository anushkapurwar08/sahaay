import 'package:url_launcher/url_launcher.dart';
import 'alert_service.dart';

class SosService {
  static final SosService _instance = SosService._internal();
  factory SosService() => _instance;
  SosService._internal();

  DateTime? _lastSosTrigger;
  static const _debounceDuration = Duration(seconds: 30);

  // ─── Trigger SOS ─────────────────────────────────────────────────────────

  Future<SosTriggerResult> triggerSos() async {
    // Debounce check
    if (_lastSosTrigger != null &&
        DateTime.now().difference(_lastSosTrigger!) < _debounceDuration) {
      return SosTriggerResult.debounced;
    }

    _lastSosTrigger = DateTime.now();

    try {
      final alertId = await AlertService().createAlert();
      dial112();
      return SosTriggerResult.success(alertId);
    } catch (e) {
      // Nothing was sent: still offer 112, and allow another try at once.
      _lastSosTrigger = null;
      dial112();
      return SosTriggerResult.error(e.toString());
    }
  }

  // ─── Cancel SOS ──────────────────────────────────────────────────────────

  Future<void> cancelSos(String alertId) async {
    await AlertService().cancelAlert(alertId);
  }

  // ─── Navigate to victim ───────────────────────────────────────────────────

  Future<void> navigateTo(double lat, double lng) async {
    final uri = Uri.parse(
      'https://www.google.com/maps/dir/?api=1&destination=$lat,$lng&travelmode=driving',
    );
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  // ─── Dial 112 ────────────────────────────────────────────────────────────

  /// Opens the dialler with 112 filled in. The user presses call.
  Future<void> dial112() async {
    final uri = Uri(scheme: 'tel', path: '112');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    }
  }
}

// ─── Result type ─────────────────────────────────────────────────────────────

class SosTriggerResult {
  final bool ok;
  final String? sosId;
  final String? errorMessage;
  final bool wasDebounced;
  final bool notAuthenticated;

  const SosTriggerResult._({
    required this.ok,
    this.sosId,
    this.errorMessage,
    this.wasDebounced = false,
    this.notAuthenticated = false,
  });

  static SosTriggerResult success(String id) =>
      SosTriggerResult._(ok: true, sosId: id);

  static const SosTriggerResult debounced =
      SosTriggerResult._(ok: false, wasDebounced: true);

  static const SosTriggerResult notAuthenticatedResult =
      SosTriggerResult._(ok: false, notAuthenticated: true);

  static SosTriggerResult error(String msg) =>
      SosTriggerResult._(ok: false, errorMessage: msg);
}