import 'dart:convert';

/// Public client configuration for Supabase Auth and database access.
///
/// Supply values at build time with `--dart-define=SUPABASE_URL=...` and
/// `--dart-define=SUPABASE_PUBLISHABLE_KEY=...`. These values are public
/// client credentials. Google client IDs are also public identifiers. Never
/// place a Google client secret or Supabase secret/service-role key here.
class SupabaseConfig {
  const SupabaseConfig({
    required this.url,
    required this.publishableKey,
    this.authRedirectUrl = '',
    this.googleWebClientId = '',
    this.googleIosClientId = '',
  });

  factory SupabaseConfig.fromEnvironment() => const SupabaseConfig(
    url: String.fromEnvironment('SUPABASE_URL'),
    publishableKey: String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY'),
    authRedirectUrl: String.fromEnvironment('SUPABASE_AUTH_REDIRECT_URL'),
    googleWebClientId: String.fromEnvironment('GOOGLE_WEB_CLIENT_ID'),
    googleIosClientId: String.fromEnvironment('GOOGLE_IOS_CLIENT_ID'),
  );

  final String url;
  final String publishableKey;
  final String authRedirectUrl;
  final String googleWebClientId;
  final String googleIosClientId;

  static const defaultAuthCallbackUrl =
      'com.kleggy.bibletrack://login-callback';
  String get authCallbackUrl => authRedirectUrl.trim().isEmpty
      ? defaultAuthCallbackUrl
      : authRedirectUrl.trim();

  bool get isMissing => url.trim().isEmpty && publishableKey.trim().isEmpty;

  String? get validationError {
    if (isMissing) return null;
    if (url.trim().isEmpty || publishableKey.trim().isEmpty) {
      return 'Both Supabase client configuration values are required.';
    }

    final uri = Uri.tryParse(url.trim());
    if (uri == null ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.query.isNotEmpty ||
        uri.fragment.isNotEmpty ||
        !(uri.scheme == 'https' ||
            (uri.scheme == 'http' && _isLoopback(uri.host)))) {
      return 'SUPABASE_URL must be an HTTPS URL (HTTP is allowed only for a local loopback host).';
    }

    if (!_isPublishableKey(publishableKey.trim())) {
      return 'SUPABASE_PUBLISHABLE_KEY does not look like a publishable or legacy anon key.';
    }
    if (authRedirectUrl.trim().isNotEmpty) {
      final redirect = Uri.tryParse(authRedirectUrl.trim());
      if (redirect == null ||
          !redirect.hasAuthority ||
          redirect.host.isEmpty ||
          redirect.query.isNotEmpty ||
          redirect.fragment.isNotEmpty ||
          redirect.scheme == 'javascript') {
        return 'SUPABASE_AUTH_REDIRECT_URL must be a valid callback URL without query or fragment data.';
      }
    }
    return null;
  }

  bool get isValid => !isMissing && validationError == null;

  static bool _isLoopback(String host) =>
      host == 'localhost' || host == '127.0.0.1' || host == '::1';

  static bool _isPublishableKey(String value) {
    if (value.startsWith('sb_secret_') || value.startsWith('service_role')) {
      return false;
    }
    if (value.startsWith('sb_publishable_')) {
      return value.length > 'sb_publishable_'.length;
    }

    // Supabase's legacy anon key is a JWT with the `anon` role. Reject a
    // legacy service-role JWT so it cannot accidentally enter a client build.
    final parts = value.split('.');
    if (parts.length != 3 || !parts.first.startsWith('eyJ')) return false;
    try {
      final payload = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
      );
      return payload is Map && payload['role'] == 'anon';
    } on FormatException {
      return false;
    }
  }
}
