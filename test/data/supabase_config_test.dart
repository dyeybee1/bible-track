import 'package:bible_track/data/supabase_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('configuration may be omitted without affecting the app', () {
    const config = SupabaseConfig(url: '', publishableKey: '');
    expect(config.isMissing, isTrue);
    expect(config.isValid, isFalse);
    expect(config.validationError, isNull);
  });

  test('accepts HTTPS publishable keys and local loopback URLs', () {
    const remote = SupabaseConfig(
      url: 'https://project-ref.supabase.co',
      publishableKey: 'sb_publishable_example-key',
    );
    const local = SupabaseConfig(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'sb_publishable_local-key',
    );
    expect(remote.isValid, isTrue);
    expect(local.isValid, isTrue);
  });

  test(
    'rejects incomplete, malformed, and non-loopback HTTP configuration',
    () {
      const incomplete = SupabaseConfig(
        url: 'https://project-ref.supabase.co',
        publishableKey: '',
      );
      const malformed = SupabaseConfig(
        url: 'not a URL',
        publishableKey: 'sb_publishable_key',
      );
      const remoteHttp = SupabaseConfig(
        url: 'http://battle.example.com',
        publishableKey: 'sb_publishable_key',
      );
      expect(incomplete.validationError, isNotNull);
      expect(malformed.validationError, isNotNull);
      expect(remoteHttp.validationError, isNotNull);
    },
  );

  test('rejects Supabase secret and service-role keys in client config', () {
    const secret = SupabaseConfig(
      url: 'https://project-ref.supabase.co',
      publishableKey: 'sb_secret_do-not-ship',
    );
    const serviceRoleJwt = SupabaseConfig(
      url: 'https://project-ref.supabase.co',
      publishableKey:
          'eyJhbGciOiJIUzI1NiJ9.eyJyb2xlIjoic2VydmljZV9yb2xlIn0.signature',
    );
    expect(secret.validationError, isNotNull);
    expect(serviceRoleJwt.validationError, isNotNull);
  });
}
