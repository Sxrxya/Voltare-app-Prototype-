import 'dart:async';
import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart'
    show
        FlutterError,
        FlutterErrorDetails,
        ErrorDescription,
        debugPrint,
        kDebugMode,
        kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/config/app_config.dart';
import '../firebase_options.dart';

const AndroidNotificationChannel voltareNotificationChannel =
    AndroidNotificationChannel(
  'voltare_notifications',
  'Voltare Notifications',
  description: 'Important updates and announcements from Voltare.',
  importance: Importance.high,
);

enum FcmPermissionStatus {
  authorized,
  provisional,
  denied,
  notDetermined,
  unavailable,
}

class FcmNotificationTap {
  const FcmNotificationTap(this.data);

  final Map<String, String> data;
}

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Firebase.apps.isEmpty) {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  }

  if (message.notification != null) return;

  final data = _stringData(message.data);
  final title = message.data['title']?.toString();
  final body = message.data['body']?.toString();
  if ((title == null || title.isEmpty) && (body == null || body.isEmpty)) {
    return;
  }

  final notifications = FlutterLocalNotificationsPlugin();
  await notifications.initialize(
    const InitializationSettings(
      android: AndroidInitializationSettings('ic_stat_voltare'),
    ),
  );
  final androidNotifications =
      notifications.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
  await androidNotifications?.createNotificationChannel(
    voltareNotificationChannel,
  );
  await notifications.show(
    _notificationId(message),
    title,
    body,
    const NotificationDetails(
      android: AndroidNotificationDetails(
        'voltare_notifications',
        'Voltare Notifications',
        channelDescription: 'Important updates and announcements from Voltare.',
        importance: Importance.high,
        priority: Priority.high,
        icon: 'ic_stat_voltare',
      ),
    ),
    payload: jsonEncode(data),
  );
}

class FcmNotificationService {
  FcmNotificationService._();

  static final FcmNotificationService instance = FcmNotificationService._();

  static const _permissionPromptedKey = 'fcm_android_permission_prompted';

  FirebaseMessaging get _messaging => FirebaseMessaging.instance;
  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();
  final StreamController<String> _tokenRefreshController =
      StreamController<String>.broadcast();
  final StreamController<FcmNotificationTap> _notificationTapController =
      StreamController<FcmNotificationTap>.broadcast();
  final List<FcmNotificationTap> _pendingTaps = [];

  Future<void>? _initialization;
  String? _deviceToken;

  Stream<String> get onTokenRefresh => _tokenRefreshController.stream;
  Stream<FcmNotificationTap> get notificationTaps =>
      _notificationTapController.stream;
  String? get currentDeviceToken => _deviceToken;

  Future<void> initialize() {
    return _initialization ??= _initialize();
  }

  Future<void> _initialize() async {
    if (Firebase.apps.isEmpty) {
      throw StateError('Firebase must be initialized before FCM.');
    }

    if (kIsWeb) {
      await _initializeWeb();
      return;
    }

    FirebaseMessaging.onBackgroundMessage(
      firebaseMessagingBackgroundHandler,
    );

    final initialized = await _localNotifications.initialize(
      const InitializationSettings(
        android: AndroidInitializationSettings('ic_stat_voltare'),
      ),
      onDidReceiveNotificationResponse: _handleLocalNotificationTap,
    );
    if (initialized != true) {
      throw StateError('Android local notifications failed to initialize.');
    }

    final androidNotifications =
        _localNotifications.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
    await androidNotifications?.createNotificationChannel(
      voltareNotificationChannel,
    );

    FirebaseMessaging.onMessage.listen(
      (message) => unawaited(_showForegroundNotification(message)),
      onError: _reportStreamError,
    );
    FirebaseMessaging.onMessageOpenedApp.listen(
      _handleRemoteNotificationTap,
      onError: _reportStreamError,
    );
    _messaging.onTokenRefresh.listen(
      (token) {
        _deviceToken = token;
        _tokenRefreshController.add(token);
        if (kDebugMode) {
          debugPrint('FCM registration token refreshed: $token');
        }
      },
      onError: _reportStreamError,
    );

    final launchDetails =
        await _localNotifications.getNotificationAppLaunchDetails();
    if (launchDetails?.didNotificationLaunchApp == true) {
      _handleLocalNotificationTap(
        launchDetails!.notificationResponse ??
            const NotificationResponse(
              id: 0,
              notificationResponseType:
                  NotificationResponseType.selectedNotification,
            ),
      );
    }

    final initialMessage = await _messaging.getInitialMessage();
    if (initialMessage != null) {
      _handleRemoteNotificationTap(initialMessage);
    }

    final permissionStatus = await requestPermissionIfNeeded();
    if (permissionStatus == FcmPermissionStatus.denied && kDebugMode) {
      debugPrint('Notification permission is denied on this device.');
    }

    _deviceToken = await _messaging.getToken();
    if (_deviceToken != null && kDebugMode) {
      debugPrint('FCM registration token: $_deviceToken');
    }
  }

  Future<void> _initializeWeb() async {
    if (!AppConfig.hasFirebaseWebVapidKey) return;

    FirebaseMessaging.onMessageOpenedApp.listen(
      _handleRemoteNotificationTap,
      onError: _reportStreamError,
    );
    _messaging.onTokenRefresh.listen(
      (token) {
        _deviceToken = token;
        _tokenRefreshController.add(token);
      },
      onError: _reportStreamError,
    );

    final initialMessage = await _messaging.getInitialMessage();
    if (initialMessage != null) {
      _handleRemoteNotificationTap(initialMessage);
    }

    final permissionStatus = await requestPermissionIfNeeded();
    if (permissionStatus == FcmPermissionStatus.authorized ||
        permissionStatus == FcmPermissionStatus.provisional) {
      _deviceToken = await _messaging.getToken(
        vapidKey: AppConfig.firebaseWebVapidKey,
      );
    }
  }

  Future<String?> getDeviceToken() async {
    await initialize();
    if (_deviceToken != null) return _deviceToken;
    if (kIsWeb) {
      if (!AppConfig.hasFirebaseWebVapidKey) return null;
      _deviceToken = await _messaging.getToken(
        vapidKey: AppConfig.firebaseWebVapidKey,
      );
      return _deviceToken;
    }
    return _deviceToken ?? await _messaging.getToken();
  }

  Future<FcmPermissionStatus> getPermissionStatus() async {
    if (Firebase.apps.isEmpty) return FcmPermissionStatus.unavailable;
    final settings = await _messaging.getNotificationSettings();
    return _mapPermissionStatus(settings.authorizationStatus);
  }

  Future<FcmPermissionStatus> requestPermissionIfNeeded() async {
    if (Firebase.apps.isEmpty) return FcmPermissionStatus.unavailable;

    var settings = await _messaging.getNotificationSettings();
    if (settings.authorizationStatus == AuthorizationStatus.authorized ||
        settings.authorizationStatus == AuthorizationStatus.provisional) {
      return _mapPermissionStatus(settings.authorizationStatus);
    }

    final preferences = await SharedPreferences.getInstance();
    if (preferences.getBool(_permissionPromptedKey) == true) {
      return _mapPermissionStatus(settings.authorizationStatus);
    }

    await preferences.setBool(_permissionPromptedKey, true);
    settings = await _messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );
    return _mapPermissionStatus(settings.authorizationStatus);
  }

  List<FcmNotificationTap> takePendingTaps() {
    final taps = List<FcmNotificationTap>.unmodifiable(_pendingTaps);
    _pendingTaps.clear();
    return taps;
  }

  Future<void> _showForegroundNotification(RemoteMessage message) async {
    final title =
        message.notification?.title ?? message.data['title']?.toString();
    final body = message.notification?.body ?? message.data['body']?.toString();
    if ((title == null || title.isEmpty) && (body == null || body.isEmpty)) {
      return;
    }

    try {
      await _localNotifications.show(
        _notificationId(message),
        title,
        body,
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'voltare_notifications',
            'Voltare Notifications',
            channelDescription:
                'Important updates and announcements from Voltare.',
            importance: Importance.high,
            priority: Priority.high,
            icon: 'ic_stat_voltare',
          ),
        ),
        payload: jsonEncode(_stringData(message.data)),
      );
    } on PlatformException catch (error, stackTrace) {
      _reportError(error, stackTrace, 'Showing a foreground FCM notification.');
    }
  }

  void _handleRemoteNotificationTap(RemoteMessage message) {
    _publishTap(_stringData(message.data));
  }

  void _handleLocalNotificationTap(NotificationResponse response) {
    final payload = response.payload;
    if (payload == null || payload.isEmpty) return;

    try {
      final decoded = jsonDecode(payload);
      if (decoded is Map<String, dynamic>) {
        _publishTap(_stringData(decoded));
      }
    } on FormatException catch (error, stackTrace) {
      _reportError(error, stackTrace, 'Parsing a local notification payload.');
    }
  }

  void _publishTap(Map<String, String> data) {
    if (data.isEmpty) return;
    final tap = FcmNotificationTap(Map.unmodifiable(data));
    if (_notificationTapController.hasListener) {
      _notificationTapController.add(tap);
    } else {
      _pendingTaps.add(tap);
    }
  }

  void _reportStreamError(Object error, StackTrace stackTrace) {
    _reportError(error, stackTrace, 'Receiving an FCM stream event.');
  }

  void _reportError(Object error, StackTrace stackTrace, String context) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stackTrace,
        library: 'VOLTARE FCM',
        context: ErrorDescription(context),
      ),
    );
  }

  FcmPermissionStatus _mapPermissionStatus(AuthorizationStatus status) {
    return switch (status) {
      AuthorizationStatus.authorized => FcmPermissionStatus.authorized,
      AuthorizationStatus.provisional => FcmPermissionStatus.provisional,
      AuthorizationStatus.denied => FcmPermissionStatus.denied,
      AuthorizationStatus.notDetermined => FcmPermissionStatus.notDetermined,
    };
  }
}

Map<String, String> _stringData(Map<String, dynamic> data) => {
      for (final entry in data.entries) entry.key: entry.value.toString(),
    };

int _notificationId(RemoteMessage message) =>
    message.messageId?.hashCode.abs() ?? DateTime.now().millisecondsSinceEpoch;
