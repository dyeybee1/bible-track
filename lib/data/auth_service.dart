import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'supabase_config.dart';

enum SignInResult { success, cancelled, failed }

enum AuthAvailability {
  uninitialized,
  unconfigured,
  invalidConfiguration,
  ready,
  unavailable,
}

@immutable
class AuthIdentity {
  const AuthIdentity({required this.uid, this.email, this.displayName});

  final String uid;
  final String? email;
  final String? displayName;
}

abstract interface class AuthGateway {
  AuthIdentity? get currentUser;
  Stream<AuthIdentity?> get authChanges;
  Future<bool> startGoogleOAuth({
    required String redirectTo,
    required bool selectAccount,
  });
  Future<void> signInWithGoogleTokens({
    required String idToken,
    required String accessToken,
  });
  Future<void> signOut();
}

@immutable
class NativeGoogleTokens {
  const NativeGoogleTokens({required this.idToken, required this.accessToken});
  final String idToken;
  final String accessToken;
}

abstract interface class NativeGoogleSignIn {
  Future<void> initialize({
    required String webClientId,
    required String iosClientId,
  });
  Future<NativeGoogleTokens?> authenticate({required bool selectAccount});
}

typedef AuthGatewayFactory =
    Future<AuthGateway> Function(SupabaseConfig config);

/// Supabase Auth adapter. Supabase Flutter owns persisted sessions and refresh;
/// this service never stores tokens in Hive or logs authentication responses.
class AuthService {
  AuthService({
    required this.config,
    AuthGatewayFactory? gatewayFactory,
    bool? isWeb,
    bool? isNativeMobile,
    Uri Function()? currentUri,
    NativeGoogleSignIn? nativeGoogle,
  }) : _gatewayFactory = gatewayFactory ?? _initializeGateway,
       _isWeb = isWeb ?? kIsWeb,
       _isNativeMobile =
           isNativeMobile ??
           (!(isWeb ?? kIsWeb) &&
               !kIsWeb &&
               (defaultTargetPlatform == TargetPlatform.android ||
                   defaultTargetPlatform == TargetPlatform.iOS)),
       _currentUri = currentUri ?? (() => Uri.base),
       _nativeGoogle = nativeGoogle ?? GoogleSignInNative();

  final SupabaseConfig config;
  final AuthGatewayFactory _gatewayFactory;
  final bool _isWeb;
  final bool _isNativeMobile;
  final Uri Function() _currentUri;
  final NativeGoogleSignIn _nativeGoogle;

  AuthGateway? _gateway;
  Future<void>? _initialization;
  bool _signInPending = false;
  AuthAvailability _availability = AuthAvailability.uninitialized;

  AuthAvailability get availability => _availability;
  bool get isConfigured => _availability == AuthAvailability.ready;
  AuthIdentity? get currentUser => _gateway?.currentUser;
  Stream<AuthIdentity?> get authChanges =>
      _gateway?.authChanges ?? const Stream<AuthIdentity?>.empty();

  Future<void> init() {
    if (_initialization == null ||
        _availability == AuthAvailability.unavailable) {
      _initialization = _initialize();
    }
    return _initialization!;
  }

  Future<void> _initialize() async {
    if (config.isMissing) {
      _availability = AuthAvailability.unconfigured;
      return;
    }
    if (!config.isValid) {
      _availability = AuthAvailability.invalidConfiguration;
      return;
    }
    try {
      _gateway = await _gatewayFactory(
        config,
      ).timeout(const Duration(seconds: 10));
      _availability = AuthAvailability.ready;
    } catch (_) {
      _availability = AuthAvailability.unavailable;
    }
  }

  Future<SignInResult> signInWithGoogle({bool selectAccount = false}) async {
    if (_signInPending) return SignInResult.cancelled;
    _signInPending = true;
    try {
      await init();
      final gateway = _gateway;
      if (gateway == null) return SignInResult.failed;
      if (_isNativeMobile) {
        final webClientId = config.googleWebClientId.trim();
        final iosClientId = config.googleIosClientId.trim();
        if (webClientId.isEmpty || (_isIOS && iosClientId.isEmpty)) {
          return SignInResult.failed;
        }
        await _nativeGoogle.initialize(
          webClientId: webClientId,
          iosClientId: iosClientId,
        );
        final tokens = await _nativeGoogle.authenticate(
          selectAccount: selectAccount,
        );
        if (tokens == null) return SignInResult.cancelled;
        await gateway.signInWithGoogleTokens(
          idToken: tokens.idToken,
          accessToken: tokens.accessToken,
        );
        return SignInResult.success;
      }
      final current = _currentUri();
      final uri = _isWeb
          ? Uri(scheme: current.scheme, host: current.host, port: current.port)
          : Uri.parse(config.authCallbackUrl);
      final launched = await gateway
          .startGoogleOAuth(
            redirectTo: uri.toString(),
            selectAccount: selectAccount,
          )
          .timeout(const Duration(seconds: 20));
      return launched ? SignInResult.success : SignInResult.failed;
    } catch (_) {
      return SignInResult.failed;
    } finally {
      _signInPending = false;
    }
  }

  bool get _isIOS => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  Future<SignInResult> switchAccount() => signInWithGoogle(selectAccount: true);

  Future<void> signOut() async {
    await init();
    await _gateway?.signOut();
  }

  static Future<AuthGateway> _initializeGateway(SupabaseConfig config) async {
    final supabase = await Supabase.initialize(
      url: config.url.trim(),
      publishableKey: config.publishableKey.trim(),
      authOptions: const FlutterAuthClientOptions(
        persistSession: true,
        authFlowType: AuthFlowType.pkce,
      ),
      debug: false,
    );
    return SupabaseAuthGateway(supabase.client);
  }
}

class SupabaseAuthGateway implements AuthGateway {
  const SupabaseAuthGateway(this.client);

  final SupabaseClient client;

  @override
  AuthIdentity? get currentUser => _identity(client.auth.currentUser);

  @override
  Stream<AuthIdentity?> get authChanges => client.auth.onAuthStateChange.map(
    (event) => _identity(event.session?.user),
  );

  @override
  Future<bool> startGoogleOAuth({
    required String redirectTo,
    required bool selectAccount,
  }) => client.auth.signInWithOAuth(
    OAuthProvider.google,
    redirectTo: redirectTo,
    authScreenLaunchMode: kIsWeb
        ? LaunchMode.platformDefault
        : LaunchMode.externalApplication,
    queryParams: selectAccount ? const {'prompt': 'select_account'} : null,
  );

  @override
  Future<void> signInWithGoogleTokens({
    required String idToken,
    required String accessToken,
  }) => client.auth.signInWithIdToken(
    provider: OAuthProvider.google,
    idToken: idToken,
    accessToken: accessToken,
  );

  @override
  Future<void> signOut() => client.auth.signOut();

  static AuthIdentity? _identity(User? user) {
    if (user == null) return null;
    final metadata = user.userMetadata;
    final name = metadata?['full_name'] ?? metadata?['name'];
    return AuthIdentity(
      uid: user.id,
      email: user.email,
      displayName: name is String ? name : null,
    );
  }
}

class GoogleSignInNative implements NativeGoogleSignIn {
  GoogleSignInNative({GoogleSignIn? googleSignIn})
    : _googleSignIn = googleSignIn ?? GoogleSignIn.instance;

  final GoogleSignIn _googleSignIn;
  bool _initialized = false;

  @override
  Future<void> initialize({
    required String webClientId,
    required String iosClientId,
  }) async {
    if (_initialized) return;
    await _googleSignIn.initialize(
      serverClientId: webClientId,
      clientId: _isIOS ? iosClientId : null,
    );
    _initialized = true;
  }

  @override
  Future<NativeGoogleTokens?> authenticate({
    required bool selectAccount,
  }) async {
    try {
      if (selectAccount) await _googleSignIn.signOut();
      final user = await _googleSignIn.authenticate();
      const scopes = ['email', 'profile'];
      final authorization =
          await user.authorizationClient.authorizationForScopes(scopes) ??
          await user.authorizationClient.authorizeScopes(scopes);
      final idToken = user.authentication.idToken;
      if (idToken == null || idToken.isEmpty) {
        throw const FormatException('Google did not return an ID token.');
      }
      return NativeGoogleTokens(
        idToken: idToken,
        accessToken: authorization.accessToken,
      );
    } on GoogleSignInException catch (error) {
      if (error.code == GoogleSignInExceptionCode.canceled) return null;
      rethrow;
    }
  }

  bool get _isIOS => defaultTargetPlatform == TargetPlatform.iOS;
}
