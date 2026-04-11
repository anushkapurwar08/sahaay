/// Global calm vs SOS-alert presentation mode.
enum AppMode {
  calm,
  alert,
}

/// Deterministic SOS UI states — no fake responder counts or ETAs.
enum SosState {
  idle,
  sending,
  searching,
  active,
}
