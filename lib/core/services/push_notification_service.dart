import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class PushNotificationService {
  PushNotificationService(this._client);

  static const _channelId = 'purchase_orders';
  static const _channelName = 'Purchase Orders';

  final SupabaseClient _client;
  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  FirebaseMessaging? _messaging;
  StreamSubscription<RemoteMessage>? _foregroundSubscription;
  StreamSubscription<RemoteMessage>? _openedSubscription;
  StreamSubscription<String>? _tokenRefreshSubscription;
  void Function(String poId)? _onNotificationTap;
  void Function(String poId)? _onNotificationReceived;
  String? _activeUserId;
  String? _activeRoleName;
  String? _registeredToken;
  bool _allowTokenStorage = false;
  bool _initialized = false;

  FirebaseMessaging get _firebaseMessaging =>
      _messaging ??= FirebaseMessaging.instance;

  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  bool get _isAvailable => _isAndroid && Firebase.apps.isNotEmpty;

  Future<void> initialize({
    required void Function(String poId) onNotificationTap,
    void Function(String poId)? onNotificationReceived,
  }) async {
    if (!_isAvailable || _initialized) return;

    _onNotificationTap = onNotificationTap;
    _onNotificationReceived = onNotificationReceived;
    await _localNotifications.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
      onDidReceiveNotificationResponse: (response) {
        _openPurchaseOrder(response.payload);
      },
    );

    const channel = AndroidNotificationChannel(
      _channelId,
      _channelName,
      description: 'Updates when purchase orders are ready to review.',
      importance: Importance.high,
    );
    await _localNotifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(channel);

    _foregroundSubscription = FirebaseMessaging.onMessage.listen((message) {
      final poId = message.data['po_id']?.toString();
      if (poId != null && poId.isNotEmpty) {
        _onNotificationReceived?.call(poId);
      }
      unawaited(
        _showForegroundNotification(message).catchError((
          Object error,
          StackTrace stackTrace,
        ) {
          debugPrint('Could not display purchase-order notification: $error');
        }),
      );
    });
    _openedSubscription = FirebaseMessaging.onMessageOpenedApp.listen(
      (message) => _openPurchaseOrder(message.data['po_id']?.toString()),
    );
    // ignore: deprecated_member_use
    _tokenRefreshSubscription = _firebaseMessaging.onTokenRefresh.listen(
      _handleTokenRefresh,
      onError: (Object error, StackTrace stackTrace) {
        debugPrint('FCM token refresh failed: $error');
      },
    );

    _initialized = true;
  }

  Future<void> handleInitialNotificationTap() async {
    if (!_isAvailable || !_initialized) return;

    final localLaunchDetails = await _localNotifications
        .getNotificationAppLaunchDetails();
    if (localLaunchDetails?.didNotificationLaunchApp == true) {
      _openPurchaseOrder(localLaunchDetails?.notificationResponse?.payload);
      return;
    }

    final initialMessage = await _firebaseMessaging.getInitialMessage();
    if (initialMessage != null) {
      _openPurchaseOrder(initialMessage.data['po_id']?.toString());
    }
  }

  Future<void> registerDeviceToken({
    required String userId,
    required String? roleName,
  }) async {
    if (!_isAvailable || !_initialized) return;

    _activeUserId = userId;
    _activeRoleName = roleName;

    if (!_canReceivePurchaseOrderNotifications(roleName)) {
      _allowTokenStorage = false;
      final existingToken = _registeredToken;
      if (existingToken != null) {
        await _deleteToken(userId, existingToken);
      }
      return;
    }

    final settings = await _firebaseMessaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );
    _allowTokenStorage = _hasNotificationPermission(
      settings.authorizationStatus,
    );
    final token = await _getFcmToken();
    if (token == null) {
      debugPrint('Firebase Messaging did not return an FCM token.');
      return;
    }

    if (!_allowTokenStorage) {
      await _deleteToken(userId, token);
      debugPrint(
        'Notification permission was not granted; token not registered.',
      );
      return;
    }

    _registeredToken = token;
    await _storeToken(userId, token);
  }

  Future<void> unregisterDeviceToken(String userId) async {
    if (!_isAvailable || !_initialized) return;

    try {
      _allowTokenStorage = false;
      final token = _registeredToken ?? await _getFcmToken();
      if (token != null) {
        await _deleteToken(userId, token);
      }
    } finally {
      clearActiveUser();
    }
  }

  void clearActiveUser() {
    _activeUserId = null;
    _activeRoleName = null;
    _allowTokenStorage = false;
  }

  Future<void> dispose() async {
    await _foregroundSubscription?.cancel();
    await _openedSubscription?.cancel();
    await _tokenRefreshSubscription?.cancel();
  }

  Future<void> dismissPurchaseOrderNotifications(String poId) async {
    if (!_isAvailable || !_initialized) return;

    await _localNotifications.cancel(
      id: _notificationIdForPoId(poId),
      tag: poId,
    );
    await _localNotifications.cancel(id: 0, tag: poId);
  }

  Future<String?> _getFcmToken() async {
    // The Edge Function sends to FCM registration tokens, not Firebase
    // Installation IDs returned by the newer register/onRegistered API.
    // ignore: deprecated_member_use
    return _firebaseMessaging.getToken();
  }

  void _handleTokenRefresh(String token) {
    _registeredToken = token;
    unawaited(_storeRefreshedToken(token));
  }

  Future<void> _storeRefreshedToken(String token) async {
    final userId = _activeUserId;
    if (!_allowTokenStorage ||
        userId == null ||
        !_canReceivePurchaseOrderNotifications(_activeRoleName)) {
      return;
    }

    try {
      await _storeToken(userId, token);
    } catch (error) {
      debugPrint('Could not save refreshed FCM token: $error');
    }
  }

  Future<void> _storeToken(String userId, String token) async {
    await _client.from('user_device_tokens').upsert({
      'fcm_token': token,
      'user_id': userId,
      'platform': 'android',
      'last_seen_at': DateTime.now().toUtc().toIso8601String(),
    }, onConflict: 'fcm_token');
    debugPrint('FCM device token registered for the signed-in user.');
  }

  Future<void> _deleteToken(String userId, String token) async {
    await _client
        .from('user_device_tokens')
        .delete()
        .eq('user_id', userId)
        .eq('fcm_token', token);
  }

  Future<void> _showForegroundNotification(RemoteMessage message) async {
    final poId = message.data['po_id']?.toString();
    await _localNotifications.show(
      id: poId == null
          ? (message.messageId?.hashCode ??
                    DateTime.now().millisecondsSinceEpoch) &
                0x7fffffff
          : _notificationIdForPoId(poId),
      title: message.notification?.title ?? 'New purchase order',
      body:
          message.notification?.body ??
          'A new purchase order is ready to review.',
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          _channelName,
          channelDescription:
              'Updates when purchase orders are ready to review.',
          importance: Importance.high,
          priority: Priority.high,
          tag: poId,
        ),
      ),
      payload: poId,
    );
  }

  int _notificationIdForPoId(String poId) {
    var hash = 0x811c9dc5;
    for (final codeUnit in poId.codeUnits) {
      hash = ((hash ^ codeUnit) * 0x01000193) & 0x7fffffff;
    }
    return hash == 0 ? 1 : hash;
  }

  void _openPurchaseOrder(String? poId) {
    if (poId == null || poId.isEmpty) return;
    _onNotificationTap?.call(poId);
  }

  bool _canReceivePurchaseOrderNotifications(String? roleName) {
    final normalizedRole = roleName?.toLowerCase();
    return normalizedRole == 'admin' || normalizedRole == 'salesperson';
  }

  bool _hasNotificationPermission(AuthorizationStatus status) =>
      status == AuthorizationStatus.authorized ||
      status == AuthorizationStatus.provisional;
}
