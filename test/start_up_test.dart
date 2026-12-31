import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lr_management/core/network/api_client.dart';
import 'package:lr_management/core/network/api_providers.dart';
import 'package:lr_management/core/network/token_storage.dart';
import 'package:lr_management/core/router/app_router.dart';
import 'package:lr_management/core/startup/start_up.dart';
import 'package:lr_management/core/theme/app_theme.dart';
import 'package:lr_management/features/auth/screens/login_screen.dart';
import 'package:lr_management/main.dart';

/// Tokens in memory, so tests never touch platform channels.
class _Tokens extends TokenStorage {
  _Tokens(this.access) : super(const FlutterSecureStorage());
  final String? access;
  @override
  Future<String?> readAccess() async => access;
  @override
  Future<String?> readRefresh() async => null;
  @override
  Future<void> write({required String access, required String refresh}) async {}
  @override
  Future<void> clear() async {}
}

/// Confirms the session once [answer] completes; everything else is empty.
class _Server implements HttpClientAdapter {
  final answer = Completer<void>();

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.path == '/auth/me') await answer.future;
    final body = options.path == '/auth/me'
        ? {
            'data': {
              'user': {
                'id': 'u1',
                'username': 'made-up',
                'name': 'Made-up Person',
                'role': 'super_admin',
              },
            },
          }
        : {'data': <Object>[]};
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// How the app opens: the logo stays until the right screen is there, in the
/// right letters, and nobody waits for ever.
void main() {
  late _Server server;

  setUp(() => SharedPreferences.setMockInitialValues({}));

  ProviderContainer container({String? token}) {
    // Here, not in setUp: its answer has to run on the test's own clock.
    server = _Server();
    final tokens = _Tokens(token);
    final client = ApiClient(tokens);
    client.dio.httpClientAdapter = server;
    final c = ProviderContainer(
      overrides: [
        tokenStorageProvider.overrideWithValue(tokens),
        apiClientProvider.overrideWithValue(client),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  Future<void> open(WidgetTester tester, ProviderContainer c) =>
      tester.pumpWidget(
        UncontrolledProviderScope(container: c, child: const VistarApp()),
      );

  Future<void> frames(WidgetTester tester, [int count = 6]) async {
    for (var i = 0; i < count; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  String place(ProviderContainer c) =>
      c.read(routerProvider).routerDelegate.currentConfiguration.uri.path;

  testWidgets('nobody signed in: straight to the login page', (tester) async {
    final c = container();
    unawaited(openWhenReady(tester.binding, c));
    await open(tester, c);
    await frames(tester);
    expect(tester.binding.sendFramesToEngine, isTrue);
    expect(find.byType(LoginScreen), findsOneWidget);
  });

  testWidgets('signed in: nothing is drawn before their own screen', (
    tester,
  ) async {
    final c = container(token: 'made-up-token');
    unawaited(openWhenReady(tester.binding, c, waitForSession: true));
    await open(tester, c);
    await frames(tester);
    expect(place(c), '/splash');
    expect(tester.binding.sendFramesToEngine, isFalse);

    server.answer.complete();
    while (!tester.binding.sendFramesToEngine) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(place(c), '/dashboard');
    // Let the dashboard's own requests and their time limits run out.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 31));
  });

  testWidgets('a server that does not answer: opens on the waiting page', (
    tester,
  ) async {
    final c = container(token: 'made-up-token');
    unawaited(openWhenReady(tester.binding, c, waitForSession: true));
    await open(tester, c);
    await tester.pump(const Duration(seconds: 4));
    expect(tester.binding.sendFramesToEngine, isFalse);
    await tester.pump(const Duration(seconds: 2));
    expect(tester.binding.sendFramesToEngine, isTrue);
    expect(place(c), '/splash');
  });

  testWidgets('a phone, which has no logo to show, does not wait for it', (
    tester,
  ) async {
    final c = container(token: 'made-up-token');
    unawaited(openWhenReady(tester.binding, c, waitForSession: false));
    await open(tester, c);
    await frames(tester);
    expect(tester.binding.sendFramesToEngine, isTrue);
  });

  test('the font of every screen comes with the app', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    GoogleFonts.config.allowRuntimeFetching = false;
    addTearDown(() => GoogleFonts.config.allowRuntimeFetching = true);
    AppTheme.light();
    await GoogleFonts.pendingFonts(); // throws for one that is not bundled
  });

  test('the web page shows the logo itself, before it loads anything', () {
    final page = File('web/index.html').readAsStringSync();
    final logo = page.indexOf('data:image/webp;base64,');
    expect(logo, greaterThan(0));
    expect(logo, lessThan(page.indexOf('_flutter.loader.load')));
    expect(page, contains('flutter-first-frame')); // and takes it away again
  });
}
