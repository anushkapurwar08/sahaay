# Sahaay

A women's safety app that finds help nearby. One SOS alerts available people within 500 metres, instead of only a contact who may be far away.

I started it after needing urgent help on a public road, with no quick way to reach anyone around me.

## What it does
- **SOS:** sends an alert to available helpers within 500 m
- **Fall detection:** uses the phone's accelerometer to notice a fall, then asks "Did you fall?" and sends the SOS if there is no answer in 15 seconds. On Android it can keep watching after the app is closed, if you allow it
- **Helpers:** see the alert and can accept it, and the person who asked is told that someone is coming
- **Chat:** both sides can message each other
- **Map:** shows nearby police stations and hospitals, with a safety heatmap you can switch on
- **Community:** post, and report incidents
- **Auto-expiry:** old alerts are closed by a check that runs every 5 minutes

## How it works
The app is built in Flutter. When someone sends an SOS, a Firebase Cloud Function searches by geohash for helpers in range, checks the exact distance, and sends push notifications, so helpers can be reached even when their app is closed. It uses each phone's last location from the past 24 hours.

Fall detection looks for three things in a row: free fall, a hard impact, then lying still at a different angle. The thresholds have not been tuned on real falls yet.

To keep watching when the app is closed, Android runs a service with a small permanent notification. The app explains this and asks first. It uses more battery, and after a phone restart it starts again when the app is next opened. iPhones do not allow it, so there it works only while the app is open. The logic is in `client/lib/services/fall_detector.dart`.

| Part | Built with |
|---|---|
| App | Flutter, Google Maps |
| Fall detection | Accelerometer (`sensors_plus`), Android foreground service (`flutter_foreground_task`) |
| Sign-in and data | Firebase Auth, Cloud Firestore |
| Alerts | Cloud Functions (TypeScript), Firebase Cloud Messaging |

## Project structure
- `client/` the Flutter app
- `functions/` the Cloud Functions and their tests
- `firestore.rules` the database security rules

## Run it
```bash
cd client
flutter pub get
flutter run
```
You need your own Firebase project and Google Maps key.

Push alerts need the server part, which runs on Firebase's paid Blaze plan:
```bash
firebase deploy --only functions,firestore
```

## Status
A working prototype. The push alerts are built and tested but not switched on in the live project, so for now an SOS reaches people who have the app open. Fall detection has not been tested on a real phone yet.
