// Two open tabs of one browser share the stored session, and each holds its own
// copy of the tokens. One tab renewing must not sign the other out.
import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lr_management/core/network/api_client.dart';
import 'package:lr_management/core/network/token_storage.dart';

/// The browser's storage.
typedef _Browser = Map<String, String>;

/// One tab's view of it: what it read last, until [reload].
class _Tab implements SharedPreferences {
  _Tab(this.browser) : _seen = Map.of(browser);
  final _Browser browser;
  Map<String, String> _seen;

  @override
  Future<void> reload() async => _seen = Map.of(browser);
  @override
  String? getString(String key) => _seen[key];
  @override
  Future<bool> setString(String key, String value) async {
    _seen[key] = browser[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    _seen.remove(key);
    browser.remove(key);
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Accepts the newest access token of each user and renews a refresh token
/// once, like the server before January 2027 (no 60 seconds' grace).
class _Server implements HttpClientAdapter {
  int _n = 0;
  final _live = <String, String>{}; // refresh token -> user
  final _valid = <String>{}; // access tokens
  int renewals = 0;
  int renewalStatus = 200;

  /// Completes a renewal's answer when set, so another can overtake it.
  Completer<void>? hold;

  (String, String) signIn(String user) {
    final n = ++_n;
    final access =
        'h.${base64Url.encode(utf8.encode('{"id":"$user","n":$n}')).replaceAll('=', '')}.s';
    final refresh = '$user-refresh-$n';
    _valid.add(access);
    _live[refresh] = user;
    return (access, refresh);
  }

  void expire() => _valid.clear();

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? _,
    Future<void>? _,
  ) async {
    if (options.path == '/auth/refresh') {
      renewals++;
      if (renewalStatus != 200) return _json({'error': 'no'}, renewalStatus);
      final user = _live.remove((options.data as Map)['refresh_token']);
      if (user == null) return _json({'error': 'revoked'}, 401);
      final (access, refresh) = signIn(user);
      await hold?.future;
      return _json({
        'data': {'access_token': access, 'refresh_token': refresh},
      });
    }
    final sent = '${options.headers['Authorization']}'.replaceAll(
      'Bearer ',
      '',
    );
    if (!_valid.contains(sent)) return _json({'error': 'expired'}, 401);
    final claims = utf8.decode(
      base64Url.decode(base64Url.normalize(sent.split('.')[1])),
    );
    return _json({
      'data': {'user': (jsonDecode(claims) as Map)['id']},
    });
  }

  ResponseBody _json(Map<String, dynamic> body, [int status = 200]) =>
      ResponseBody.fromString(
        jsonEncode(body),
        status,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
}

const _access = 'auth.access_token';
const _refresh = 'auth.refresh_token';

void main() {
  late _Browser browser;
  late _Server server;

  setUp(() {
    browser = {};
    server = _Server();
  });

  /// Opens a tab, which shows the session stored at that moment.
  Future<(ApiClient, TokenStorage)> open() async {
    final tab = _Tab(browser);
    final tokens = TokenStorage(
      const FlutterSecureStorage(),
      true,
      () async => tab,
    );
    await tokens.readAccess();
    final api = ApiClient(tokens);
    api.dio.httpClientAdapter = server;
    return (api, tokens);
  }

  void store((String, String) pair) {
    browser[_access] = pair.$1;
    browser[_refresh] = pair.$2;
  }

  Future<String> whoAmI(ApiClient api) async =>
      '${((await api.dio.get('/me')).data as Map)['data']['user']}';

  test('the second tab uses the pair the first has stored', () async {
    store(server.signIn('asha'));
    final (a, _) = await open();
    final (b, _) = await open();
    server.expire();
    expect(await whoAmI(a), 'asha');
    expect(await whoAmI(b), 'asha');
    expect(server.renewals, 1);
    expect(browser[_refresh], isNotNull);
  });

  test('a stored pair that has expired as well is renewed', () async {
    store(server.signIn('asha'));
    final (a, _) = await open();
    final (b, _) = await open();
    server.expire();
    await whoAmI(a);
    server.expire(); // the first tab was closed long ago
    expect(await whoAmI(b), 'asha');
    expect(server.renewals, 2);
  });

  test('refused because the other tab was a moment faster: goes on with that '
      'pair', () async {
    store(server.signIn('asha'));
    final (a, _) = await open();
    final (b, _) = await open();
    server.expire();
    final hold = server.hold = Completer<void>();
    final first = whoAmI(a);
    await pumpEventQueue(); // renewed on the server, the answer is on its way
    final second = whoAmI(b);
    await pumpEventQueue();
    hold.complete();
    expect(await first, 'asha');
    expect(await second, 'asha');
    expect(server.renewals, 2);
    expect(browser[_refresh], isNotNull);
  });

  test('a session that has really ended is removed', () async {
    store(server.signIn('asha'));
    final (a, _) = await open();
    server.expire();
    server._live.clear();
    await expectLater(whoAmI(a), throwsA(isA<DioException>()));
    expect(browser, isEmpty);
  });

  test(
    '"too many requests" or a server that is away does not end it',
    () async {
      for (final status in [429, 404]) {
        store(server.signIn('asha'));
        final (a, _) = await open();
        server.expire();
        server.renewalStatus = status;
        await expectLater(whoAmI(a), throwsA(isA<DioException>()));
        expect(browser[_refresh], isNotNull, reason: '$status');
        server.renewalStatus = 200;
        expect(await whoAmI(a), 'asha', reason: 'after $status');
      }
    },
  );

  test('somebody else signed in in another tab: this tab never acts as them, '
      'and leaves them signed in', () async {
    store(server.signIn('asha'));
    final (a, tokens) = await open();
    server.expire();
    store(server.signIn('ravi'));
    for (var i = 0; i < 2; i++) {
      await expectLater(whoAmI(a), throwsA(isA<DioException>()));
    }
    await tokens.clear(); // asha signs out here
    expect(browser[_access], isNotNull);
    expect(await tokens.readAccess(), isNull);
    // Signing in here takes over, as it always did.
    final (access, refresh) = server.signIn('asha');
    await tokens.write(access: access, refresh: refresh);
    expect(await whoAmI(a), 'asha');
  });

  test('signed out in another tab: nothing is left to renew with', () async {
    store(server.signIn('asha'));
    final (a, _) = await open();
    final (_, other) = await open();
    await other.clear();
    server.expire();
    await expectLater(whoAmI(a), throwsA(isA<DioException>()));
    expect(server.renewals, 0);
  });
}
