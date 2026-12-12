import 'dart:async';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../config/supabase_config.dart';
import '../utils/web_utils.dart' as web_utils;
import '../providers/user_profile_state_provider.dart';
import 'push_notification_service.dart';

import '../../router/app_router.dart';

import '../../features/postLogin/users/user_barrel.dart';
import 'rbac_service.dart';
import 'error_handler.dart';

class AuthService {
  final SupabaseClient _client;
  final RbacService _rbacService;
  final Ref _ref;
  final PushNotificationService _pushNotificationService;
  StreamSubscription<List<Map<String, dynamic>>>? _profileSubscription;
  bool _googleSignInInitialized = false;

  AuthService(
    this._client,
    this._rbacService,
    this._ref,
    this._pushNotificationService,
  );

  /// Sign in with Google:
  /// - Web / PWA: uses Supabase OAuth redirect (works reliably in standalone PWAs)
  /// - Mobile (Android/iOS): uses native Google Sign-In + Supabase signInWithIdToken
  Future<void> signInWithGoogle() async {
    try {
      if (kIsWeb) {
        await _client.auth.signInWithOAuth(
          OAuthProvider.google,
          redirectTo: _webRedirectUri(),
        );
        return;
      }

      if (!_googleSignInInitialized) {
        await GoogleSignIn.instance.initialize(
          serverClientId: SupabaseConfig.googleWebClientId,
        );
        _googleSignInInitialized = true;
      }

      final googleUser = await GoogleSignIn.instance.authenticate();
      final idToken = googleUser.authentication.idToken;
      if (idToken == null) {
        throw const AuthException('No ID Token found from Google Sign-In.');
      }

      final authorization = await googleUser.authorizationClient
          .authorizationForScopes(const ['email', 'profile']);

      await _client.auth.signInWithIdToken(
        provider: OAuthProvider.google,
        idToken: idToken,
        accessToken: authorization?.accessToken,
      );
    } catch (e, stackTrace) {
      ErrorHandler.handle(
        e,
        stackTrace,
        context: 'Google Sign-In',
        showToUser: true,
      );
      rethrow;
    }
  }

  String _webRedirectUri() {
    final uri = Uri.parse(web_utils.getHref());
    final path = uri.path.endsWith('/')
        ? uri.path
        : uri.path.substring(0, uri.path.lastIndexOf('/') + 1);
    return Uri(
      scheme: uri.scheme,
      host: uri.host,
      port: uri.port,
      path: path,
    ).toString();
  }

  /// Listen for auth state changes and keep profile in sync
  void initializeAuthListener() {
    _client.auth.onAuthStateChange.listen((authState) async {
      switch (authState.event) {
        case AuthChangeEvent.signedIn:
          if (kIsWeb) {
            try {
              final uri = Uri.parse(web_utils.getHref());
              if (uri.hasQuery) {
                final queryParameters =
                    Map<String, String>.from(uri.queryParameters)
                      ..remove('code')
                      ..remove('state')
                      ..remove('error')
                      ..remove('error_description');
                final cleanUri = Uri(
                  scheme: uri.scheme,
                  host: uri.host,
                  port: uri.port,
                  path: uri.path,
                  queryParameters: queryParameters.isEmpty
                      ? null
                      : queryParameters,
                  fragment: uri.fragment,
                );
                web_utils.replaceState(null, '', cleanUri.toString());
                debugPrint('AuthService: Cleaned OAuth callback URL');
              }
            } catch (e) {
              debugPrint('AuthService: Could not clean OAuth callback URL: $e');
            }
          }
          await loadAndStoreUserProfile();
          if (_client.auth.currentUser == null) return;
          await syncPushNotificationToken();
          initializeUserProfileStream();
          _ref.read(routerProvider).refresh();
          break;
        case AuthChangeEvent.signedOut:
          _pushNotificationService.clearActiveUser();
          disposeProfileStream();
          _ref.read(userProfileStateProvider.notifier).clearProfile();
          _ref.read(routerProvider).go('/'); // Navigate to welcome page
          break;
        case AuthChangeEvent.tokenRefreshed:
        case AuthChangeEvent.userUpdated:
          // Keep profile fresh when token or user info changes
          await loadAndStoreUserProfile();
          break;
        default:
          break;
      }
    });
  }

  /// Load user profile from Supabase and store globally, then initialize RBAC
  Future<void> loadAndStoreUserProfile() async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) throw Exception('User not logged in');

    final userData = await _client
        .from(ModelUserFields.table)
        .select('*')
        .eq(ModelUserFields.userId, userId)
        .single();

    final profile = ModelUser.fromMap(userData);

    if (profile.isActive != true) {
      await signOut();
      return;
    }

    // Initialize RBAC for the logged-in user BEFORE marking profile as ready
    await _rbacService.initializeRbac(userId);

    _ref.read(userProfileStateProvider.notifier).setProfile(profile);
  }

  Future<void> syncPushNotificationToken() async {
    final user = _client.auth.currentUser;
    if (user == null) return;

    try {
      await _pushNotificationService.registerDeviceToken(
        userId: user.id,
        roleName: _rbacService.roleName,
      );
    } catch (e, stackTrace) {
      ErrorHandler.handle(
        e,
        stackTrace,
        context: 'Registering purchase-order push notification token',
        showToUser: false,
        logLevel: ErrorLogLevel.error,
      );
    }
  }

  /// Subscribe to realtime updates for the current user's profile
  void initializeUserProfileStream() {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) return;

    // Cancel any existing subscription
    _profileSubscription?.cancel();

    _profileSubscription = _client
        .from(ModelUserFields.table)
        .stream(primaryKey: [ModelUserFields.userId])
        .eq(ModelUserFields.userId, userId)
        .listen((snapshot) async {
          if (snapshot.isNotEmpty) {
            final updatedProfile = ModelUser.fromMap(snapshot.first);
            if (updatedProfile.isActive != true) {
              await signOut();
              return;
            }
            _ref
                .read(userProfileStateProvider.notifier)
                .setProfile(updatedProfile);
          }
        });
  }

  /// Cancel profile stream subscription
  void disposeProfileStream() {
    _profileSubscription?.cancel();
    _profileSubscription = null;
  }

  /// Sign out the current user
  Future<void> signOut() async {
    _rbacService.clearCache();
    final userId = _client.auth.currentUser?.id;
    if (userId != null) {
      try {
        await _pushNotificationService.unregisterDeviceToken(userId);
      } catch (e, stackTrace) {
        ErrorHandler.handle(
          e,
          stackTrace,
          context: 'Removing purchase-order push token on sign-out',
          showToUser: false,
          logLevel: ErrorLogLevel.error,
        );
      }
    }
    _pushNotificationService.clearActiveUser();
    if (!kIsWeb && _googleSignInInitialized) {
      try {
        await GoogleSignIn.instance.signOut();
      } catch (e) {
        debugPrint('AuthService: GoogleSignIn signOut warning: $e');
      }
    }
    await _client.auth.signOut();
    disposeProfileStream();
    _ref.read(userProfileStateProvider.notifier).clearProfile();
  }

  /// Get the current Supabase user
  User? get currentUser => _client.auth.currentUser;
}
