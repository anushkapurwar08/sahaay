import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'firebase_options.dart';
import 'screens/main_shell.dart';
import 'screens/responder_Screen.dart';
import 'services/alert_service.dart';
import 'services/fall_watch_service.dart';
import 'services/notification_service.dart';

@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  // Anonymous auth so Firestore rules can evaluate request.auth.
  if (FirebaseAuth.instance.currentUser == null) {
    try {
      await FirebaseAuth.instance.signInAnonymously();
    } catch (e) {
      debugPrint('[Sahaay] Anonymous sign-in failed: $e');
    }
  }

  FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);

  // Init local notifications (single source of truth)
  await NotificationService().init();
  FallWatchService().init();

  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.dark,
  ));

  runApp(const SahaayApp());
}

class SahaayApp extends StatefulWidget {
  const SahaayApp({super.key});
  @override
  State<SahaayApp> createState() => _SahaayAppState();
}

class _SahaayAppState extends State<SahaayApp> {
  final _navigatorKey = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    _initFcm();
  }

  Future<void> _initFcm() async {
    final messaging = FirebaseMessaging.instance;
    await messaging.requestPermission(alert: true, badge: true, sound: true);
    final token = await messaging.getToken();
    if (token != null) _saveFcmToken(token);
    messaging.onTokenRefresh.listen(_saveFcmToken);

    // Foreground FCM: SOS alert from another user
    FirebaseMessaging.onMessage.listen((msg) {
      if (msg.data['type'] == 'SOS_ALERT') {
        NotificationService().showSosAlert(
          userName: msg.data['user_name'] as String?,
        );
      }
    });

    // Tapped notification while app was in background
    FirebaseMessaging.onMessageOpenedApp
        .listen((msg) => _handleTap(msg.data));

    // Tapped notification that launched the app from terminated
    final initial = await messaging.getInitialMessage();
    if (initial != null) _handleTap(initial.data);
  }

  void _saveFcmToken(String token) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .set({'fcm_token': token}, SetOptions(merge: true));
  }

  Future<void> _openAlert(String alertId) async {
    final alert = await AlertService().getOpenAlert(alertId);
    if (alert == null) return; // already over
    _navigatorKey.currentState?.push(
        MaterialPageRoute(builder: (_) => ResponderScreen(alert: alert)));
  }

  void _handleTap(Map<String, dynamic> data) {
    if (data['type'] == 'SOS_ALERT') {
      final alertId = data['alert_id'] as String?;
      if (alertId != null) _openAlert(alertId);
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Sahaay',
      navigatorKey: _navigatorKey,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        fontFamily: 'System',
        colorScheme: const ColorScheme.light(
          primary: Color(0xFFDC2626),
          surface: Colors.white,
          onPrimary: Colors.white,
          onSurface: Color(0xFF0F172A),
        ),
        scaffoldBackgroundColor: const Color(0xFFF8FAFC),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFFF8FAFC),
          foregroundColor: Color(0xFF0F172A),
          elevation: 0,
          surfaceTintColor: Colors.transparent,
          systemOverlayStyle: SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: Brightness.dark,
          ),
        ),
      ),
      home: StreamBuilder<User?>(
        stream: FirebaseAuth.instance.authStateChanges(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Scaffold(
              backgroundColor: Color(0xFFF8FAFC),
              body: Center(
                child: CircularProgressIndicator(color: Color(0xFFDC2626)),
              ),
            );
          }
          return const MainShell();
        },
      ),
    );
  }
}
