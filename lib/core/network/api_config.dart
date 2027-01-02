/// A release build has to be told its server. Without
/// `--dart-define=API_BASE_URL=...` it does not compile; before, it quietly
/// used production. Debug runs and tests keep the default below.
class ReleaseNeedsAddress {
  const ReleaseNeedsAddress()
    : assert(
        !const bool.fromEnvironment('dart.vm.product') ||
            const String.fromEnvironment('API_BASE_URL') != '',
        'No server address. Build with cloudflare-build.sh, or add '
        '--dart-define=API_BASE_URL=https://<host>/api/v1/lr-management',
      );
}

const releaseNeedsAddress = ReleaseNeedsAddress();

class ApiConfig {
  ApiConfig._();

  // Override per environment:
  //   flutter run --dart-define=API_BASE_URL=http://localhost:5000/api/v1/lr-management
  static const String _given = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://api.vistarlogitek.com/api/v1/lr-management',
  );

  /// The server. A path alone ("/api/v1/lr-management") means the address this
  /// website itself came from; functions/api passes the call on.
  static final String baseUrl = addressFrom(_given, Uri.base);

  static String addressFrom(String given, Uri page) =>
      given.startsWith('/') ? page.resolve(given).toString() : given;

  // Backend login requires {tenant_code, username, password}. The login screen
  // doesn't have a tenant picker yet — until it does, fall back to this default
  // so the existing 2-field UI keeps working:
  //   flutter run --dart-define=DEFAULT_TENANT_CODE=VLL
  static const String defaultTenantCode = String.fromEnvironment(
    'DEFAULT_TENANT_CODE',
    defaultValue: 'VISTAR',
  );

  static const Duration connectTimeout = Duration(seconds: 15);
  static const Duration receiveTimeout = Duration(seconds: 30);
}
