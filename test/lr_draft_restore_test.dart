// The draft of a new LR names its parties, vehicle, driver, transporter and
// route by id only. Restored before the master lists were there, all of them
// stayed empty, and four seconds later the emptied form was saved over the
// draft. And touching the form was enough to have the offered draft deleted.
import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lr_management/core/network/api_client.dart';
import 'package:lr_management/core/network/api_providers.dart';
import 'package:lr_management/core/network/token_storage.dart';
import 'package:lr_management/core/theme/app_theme.dart';
import 'package:lr_management/features/auth/providers/auth_provider.dart';
import 'package:lr_management/features/lookups/data/lookup_value.dart';
import 'package:lr_management/features/lookups/providers/lookups_provider.dart';
import 'package:lr_management/features/lr/screens/create_lr_screen.dart';
import 'package:lr_management/shared/models/user.dart';

class _MemTokens implements TokenStorage {
  @override
  Future<void> clear() async {}
  @override
  Future<String?> readAccess() async => 'test';
  @override
  Future<String?> readRefresh() async => 'test';
  @override
  Future<void> write({required String access, required String refresh}) async {}
}

/// Holds the master lists back until [lists] is completed: with true they
/// come, with false the server fails.
class _Server implements HttpClientAdapter {
  var lists = Completer<bool>();
  final rows = <String, List<Map<String, dynamic>>>{
    'parties': [
      {'id': 'c1', 'name': 'SENDER', 'is_consignor': true},
      {'id': 'c2', 'name': 'RECEIVER', 'is_consignee': true},
    ],
    'vehicles': [
      {'id': 'v1', 'registration_no': 'MH12AB1234'},
    ],
    'drivers': [
      {'id': 'd1', 'name': 'RAJU', 'mobile': '9876543210'},
    ],
    'transporters': [
      {'id': 't1', 'name': 'CARRIER'},
    ],
    'routes': [
      {'id': 'r1', 'from_city': 'PUNE', 'to_city': 'HOSUR'},
    ],
  };
  List<Map<String, dynamic>> templates = [];

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions o,
    Stream<List<int>>? _,
    Future<void>? _,
  ) async {
    ResponseBody json(Object? data, [int status = 200]) =>
        ResponseBody.fromString(
          jsonEncode({'success': status == 200, 'data': data, 'meta': {}}),
          status,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
    final list = o.path.split('/').last;
    if (rows.containsKey(list)) {
      return await lists.future ? json(rows[list]) : json(null, 400);
    }
    return json(o.path.contains('templates') ? templates : []);
  }
}

const _ids = {
  'consignor_id': 'c1',
  'consignee_id': 'c2',
  'vehicle_id': 'v1',
  'driver_id': 'd1',
  'transporter_id': 't1',
  'route_id': 'r1',
};
const _shown = [
  'SENDER',
  'RECEIVER',
  'MH12AB1234',
  'RAJU · 9876543210',
  'CARRIER',
  'PUNE → HOSUR',
];
const _key = 'lr_create_draft_v1:u1';

LookupValue _v(String category, String id, String label) =>
    LookupValue(id: id, category: category, code: label, label: label);

Future<void> _open(
  WidgetTester tester,
  _Server server, {
  bool draft = true,
  Map<String, Object?> more = const {},
}) async {
  SharedPreferences.setMockInitialValues({
    if (draft)
      _key: jsonEncode({
        'saved_at': DateTime.now().toIso8601String(),
        'form': {..._ids, 'customer_name': 'ACME', 'freight': '1234', ...more},
      }),
  });
  tester.view.physicalSize = const Size(1400, 6000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final api = ApiClient(_MemTokens())..dio.httpClientAdapter = server;
  final container = ProviderContainer(
    overrides: [
      apiClientProvider.overrideWithValue(api),
      currentUserProvider.overrideWith(
        (ref) => const AppUser(
          id: 'u1',
          username: 'op',
          role: UserRole.operator,
          name: 'Operator',
          permissions: [
            'LR_VIEW',
            'LR_CREATE',
            'VIEW_TRANSPORTER_RATE',
            'LR_MANUAL_NUMBER',
          ],
        ),
      ),
      lookupsProvider.overrideWith(
        (ref) async => {
          'PAY_TYPE': [_v('PAY_TYPE', 'tbb', 'To Be Billed')],
        },
      ),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        theme: AppTheme.light(),
        routerConfig: GoRouter(
          initialLocation: '/new',
          routes: [
            GoRoute(
              path: '/new',
              builder: (_, _) => const Scaffold(body: CreateLrScreen()),
            ),
          ],
        ),
      ),
    ),
  );
  await _wait(tester);
}

/// Long enough for the form to keep its draft (every 4 s) when [long].
Future<void> _wait(WidgetTester t, {bool long = false}) async {
  for (var i = 0; i < (long ? 100 : 8); i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

/// What is saved on the device now: the draft's form, or null.
Future<Map<String, dynamic>?> _stored() async {
  final raw = (await SharedPreferences.getInstance()).getString(_key);
  return raw == null
      ? null
      : (jsonDecode(raw) as Map)['form'] as Map<String, dynamic>;
}

void _expectComplete() {
  for (final text in _shown) {
    expect(find.text(text), findsOneWidget, reason: text);
  }
  expect(find.widgetWithText(TextFormField, '1234'), findsOneWidget);
}

/// What a draft did not keep until January 2027.
const _later = {
  'detention_charges': '350',
  'delivery_points': 2,
  'second_consignee_id': 'c1',
  'special_vehicle': true,
  'shipping_no': '4711',
  'vehicle_in': '2027-01-02T08:15:00.000',
  'vehicle_out': '2027-01-02T10:45:00.000',
  'manual_number': 'LR/Manual/PUN/7',
};

void main() {
  testWidgets('restored before the lists are there, the draft is complete', (
    tester,
  ) async {
    final server = _Server();
    await _open(tester, server);
    await tester.tap(find.text('Restore it'));
    await _wait(tester, long: true);
    // Still waiting, and nothing is lost meanwhile.
    expect(find.text('Restoring…'), findsOneWidget);
    expect(await _stored(), containsPair('vehicle_id', 'v1'));

    server.lists.complete(true);
    await _wait(tester);
    _expectComplete();
    expect(find.text('Restoring…'), findsNothing);
    await _wait(tester, long: true);
    final stored = (await _stored())!;
    expect({for (final k in _ids.keys) k: stored[k]}, _ids);
  });

  testWidgets('touching the form does not delete a draft still on offer', (
    tester,
  ) async {
    final server = _Server()..lists.complete(true);
    await _open(tester, server);
    await tester.tap(find.text('LR Templates'));
    await _wait(tester, long: true);
    expect(find.text('Restore it'), findsOneWidget);
    expect(await _stored(), containsPair('vehicle_id', 'v1'));

    await tester.tap(find.text('Discard'));
    await _wait(tester);
    expect(await _stored(), isNull, reason: 'thrown away on purpose');
  });

  testWidgets('lists that do not come: the draft stays on offer, whole', (
    tester,
  ) async {
    final server = _Server()..lists.complete(false);
    await _open(tester, server);
    await tester.tap(find.text('Restore it'));
    await _wait(tester);
    expect(find.textContaining('could not be loaded'), findsOneWidget);
    expect(find.text('Restore it'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, '1234'), findsNothing);
    await _wait(tester, long: true);
    expect(await _stored(), containsPair('vehicle_id', 'v1'));

    server.lists = Completer()..complete(true);
    await tester.tap(find.text('Restore it'));
    await _wait(tester);
    _expectComplete();
    await _wait(tester, long: true);
  });

  testWidgets('what was removed from a list meanwhile is named', (
    tester,
  ) async {
    final server = _Server()..lists.complete(true);
    server.rows['vehicles'] = [
      {'id': 'v2', 'registration_no': 'MH12ZZ9999'},
    ];
    server.rows['routes'] = [];
    await _open(tester, server);
    await tester.tap(find.text('Restore it'));
    await _wait(tester);
    expect(
      find.textContaining('No longer in the lists: vehicle, route'),
      findsOneWidget,
    );
    expect(find.text('CARRIER'), findsOneWidget);
    expect(find.text('Select vehicle'), findsOneWidget);
    await _wait(tester, long: true);
  });

  testWidgets('discarded while it waits, it does not come back', (
    tester,
  ) async {
    final server = _Server();
    await _open(tester, server);
    await tester.tap(find.text('Restore it'));
    await _wait(tester);
    await tester.tap(find.text('Discard'));
    await _wait(tester);
    server.lists.complete(true);
    await _wait(tester, long: true);
    expect(find.text('MH12AB1234'), findsNothing);
    expect(await _stored(), isNull);
  });

  testWidgets('every field of the form comes back, and is kept again', (
    tester,
  ) async {
    final server = _Server()..lists.complete(true);
    await _open(tester, server, more: _later);
    await tester.tap(find.text('Restore it'));
    await _wait(tester, long: true);
    final stored = (await _stored())!;
    expect({for (final k in _later.keys) k: stored[k]}, _later);
    expect({for (final k in _ids.keys) k: stored[k]}, _ids);
    // On screen as well: the manual number, and the sender as second receiver.
    expect(find.widgetWithText(TextField, 'PUN/7'), findsOneWidget);
    expect(find.text('SENDER'), findsNWidgets(2));
  });

  testWidgets('a draft of an older version leaves the later fields alone', (
    tester,
  ) async {
    await _open(tester, _Server()..lists.complete(true));
    await tester.tap(find.text('Restore it'));
    await _wait(tester, long: true);
    final stored = (await _stored())!;
    expect(
      [
        for (final k in ['detention_charges', 'delivery_points']) stored[k],
      ],
      ['0', 1],
    );
    expect(stored['manual_number'], isNull);
  });

  testWidgets('a template waits for the lists as well', (tester) async {
    final server = _Server()
      ..templates = [
        {
          'id': 'm1',
          'title': 'PUNE TRIP',
          'payload': {..._ids, ..._later},
        },
      ];
    await _open(tester, server, draft: false);
    await tester.tap(find.text('Select a template to pre-fill'));
    await _wait(tester);
    await tester.tap(find.text('PUNE TRIP').last);
    await _wait(tester);
    expect(find.text('MH12AB1234'), findsNothing);
    server.lists.complete(true);
    await _wait(tester);
    for (final text in _shown) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    // Times, numbers and the second stop were those of another trip.
    await _wait(tester, long: true);
    final stored = (await _stored())!;
    expect(
      {for (final k in _later.keys) k: stored[k]},
      {
        for (final k in _later.keys) k: null,
        'detention_charges': '0',
        'delivery_points': 1,
        'special_vehicle': false,
        'shipping_no': '',
      },
    );
  });
}
