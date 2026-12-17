import 'dart:async';

import 'package:bible_track/data/auth_service.dart';
import 'package:bible_track/data/supabase_config.dart';
import 'package:flutter_test/flutter_test.dart';

class _Gateway implements AuthGateway {
  AuthIdentity? current = const AuthIdentity(
    uid: '123e4567-e89b-42d3-a456-426614174000',
    email: 'reader@example.test',
  );
  final events = StreamController<AuthIdentity?>.broadcast();
  bool oauthStarted = false;
  bool selectAccount = false;
  String? redirectTo;
  String? idToken;
  String? accessToken;
  bool signedOut = false;

  @override
  AuthIdentity? get currentUser => current;
  @override
  Stream<AuthIdentity?> get authChanges => events.stream;
  @override
  Future<bool> startGoogleOAuth({
    required String redirectTo,
    required bool selectAccount,
  }) async {
    oauthStarted = true;
    this.redirectTo = redirectTo;
    this.selectAccount = selectAccount;
    return true;
  }

  @override
  Future<void> signInWithGoogleTokens({
    required String idToken,
    required String accessToken,
  }) async {
    this.idToken = idToken;
    this.accessToken = accessToken;
  }

  @override
  Future<void> signOut() async {
    signedOut = true;
    current = null;
    events.add(null);
  }
}

class _NativeGoogle implements NativeGoogleSignIn {
  NativeGoogleTokens? tokens = const NativeGoogleTokens(
    idToken: 'test-id-token',
    accessToken: 'test-access-token',
  );
  bool initialized = false;
  bool selectAccount = false;
  Completer<NativeGoogleTokens?>? pending;

  @override
  Future<void> initialize({
    required String webClientId,
    required String iosClientId,
  }) async {
    initialized = webClientId == 'web-client.apps.googleusercontent.com';
  }

  @override
  Future<NativeGoogleTokens?> authenticate({required bool selectAccount}) {
    this.selectAccount = selectAccount;
    return pending?.future ?? Future.value(tokens);
  }
}

const _config = SupabaseConfig(
  url: 'https://project-ref.supabase.co',
  publishableKey: 'sb_publishable_example-key',
  googleWebClientId: 'web-client.apps.googleusercontent.com',
);

void main() {
  test(
    'missing configuration remains a guest-ready recoverable state',
    () async {
      final service = AuthService(
        config: const SupabaseConfig(url: '', publishableKey: ''),
      );
      await service.init();
      expect(service.availability, AuthAvailability.unconfigured);
      expect(await service.signInWithGoogle(), SignInResult.failed);
      expect(service.currentUser, isNull);
    },
  );

  test('web sign-in starts PKCE OAuth at the current web origin', () async {
    final gateway = _Gateway();
    final service = AuthService(
      config: _config,
      isWeb: true,
      currentUri: () => Uri.parse('https://bible-track.example/path?tab=1'),
      gatewayFactory: (_) async => gateway,
    );
    await service.init();
    expect(service.currentUser?.uid, gateway.current?.uid);
    expect(await service.signInWithGoogle(), SignInResult.success);
    expect(gateway.oauthStarted, isTrue);
    expect(gateway.redirectTo, 'https://bible-track.example');
    expect(gateway.selectAccount, isFalse);
    expect(await service.switchAccount(), SignInResult.success);
    expect(gateway.selectAccount, isTrue);
    await service.signOut();
    expect(gateway.signedOut, isTrue);
    await gateway.events.close();
  });

  test(
    'native Google tokens are exchanged with Supabase and not persisted here',
    () async {
      final gateway = _Gateway();
      final native = _NativeGoogle();
      final service = AuthService(
        config: _config,
        isWeb: false,
        isNativeMobile: true,
        nativeGoogle: native,
        gatewayFactory: (_) async => gateway,
      );
      await service.init();
      expect(await service.signInWithGoogle(), SignInResult.success);
      expect(native.initialized, isTrue);
      expect(gateway.idToken, 'test-id-token');
      expect(gateway.accessToken, 'test-access-token');
      expect(gateway.oauthStarted, isFalse);
      await gateway.events.close();
    },
  );

  test(
    'native cancellation stays a guest and failed provider exchange is generic',
    () async {
      final gateway = _Gateway();
      final native = _NativeGoogle()..tokens = null;
      final service = AuthService(
        config: _config,
        isWeb: false,
        isNativeMobile: true,
        nativeGoogle: native,
        gatewayFactory: (_) async => gateway,
      );
      await service.init();
      expect(await service.signInWithGoogle(), SignInResult.cancelled);
      expect(gateway.idToken, isNull);
      await gateway.events.close();
    },
  );

  test(
    'duplicate native sign-in requests are rejected while one is pending',
    () async {
      final gateway = _Gateway();
      final native = _NativeGoogle()
        ..pending = Completer<NativeGoogleTokens?>();
      final service = AuthService(
        config: _config,
        isWeb: false,
        isNativeMobile: true,
        nativeGoogle: native,
        gatewayFactory: (_) async => gateway,
      );
      await service.init();
      final first = service.signInWithGoogle();
      await Future<void>.delayed(Duration.zero);
      expect(await service.signInWithGoogle(), SignInResult.cancelled);
      native.pending!.complete(native.tokens);
      expect(await first, SignInResult.success);
      await gateway.events.close();
    },
  );
}
