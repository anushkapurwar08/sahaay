/// Words shared between the app and the always-on fall service.
class FallMessage {
  // App → service
  static const appOpen = 'app_open';
  static const appClosed = 'app_closed';

  // Service → app
  static const serviceReady = 'service_ready';
  static const fell = 'fell';
  static const sosSent = 'sos_sent';
}

/// Where the service leaves the id of an SOS it sent, for the app to pick up.
const fallSosKey = 'fall_sos_id';

const fallWatchTitle = 'Sahaay is watching for falls';
const fallWatchText = 'Tap to open Sahaay';
