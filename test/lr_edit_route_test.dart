// After a reload the edit form opens before the master lists are there. Vehicle,
// driver and transporter came from the LR itself then; the route stayed empty
// and had to be picked again before the LR could be saved.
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
import 'package:lr_management/features/masters/providers/master_providers.dart';
import 'package:lr_management/shared/models/lr_models.dart';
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

/// Answers the route list only once [routes] is completed.
class _Server implements HttpClientAdapter {
  final routes = Completer<List<Object?>>();
  Map<String, dynamic>? saved;

  Map<String, dynamic> lr = {
    'id': 'l1',
    'number': 'LR/PUN/26-27/00001',
    'lr_date': '2027-01-02',
    'version': 3,
    'customer_name': 'ACME',
    'consignor': {'id': 'c1', 'name': 'SENDER'},
    'consignee': {'id': 'c2', 'name': 'RECEIVER'},
    'vehicle': {'id': 'v1', 'registration_no': 'MH12AB1234'},
    'transporter': {'id': 't1', 'name': 'CARRIER'},
    'driver_id': 'd1',
    'driver': {'id': 'd1', 'name': 'RAJU', 'mobile': '9876543210'},
    'route_id': 'r1',
    'from_city': 'PUNE',
    'to_city': 'HOSUR',
    // GET /lrs/:id sends the whole route, its rates only to who may see them.
    'route': {
      'id': 'r1',
      'from_city': 'PUNE',
      'to_city': 'HOSUR',
      'base_rate': '900.00',
      'customer_rate': '1500.00',
    },
    'freight': 1000,
    'vistar_margin': 500,
    'sent_for_payment': false,
    'pay_type_id': 'tbb',
    'payType': {'code': 'TBB', 'label': 'To Be Billed'},
    'delivery_type_id': 'door',
    'deliveryType': {'code': 'DOOR', 'label': 'Door'},
    'status': {'code': 'BOOKED', 'label': 'Booked'},
  };

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions o,
    Stream<List<int>>? _,
    Future<void>? _,
  ) async {
    ResponseBody json(Object? data) => ResponseBody.fromString(
      jsonEncode({'success': true, 'data': data, 'meta': {}}),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
    if (o.path == '/routes') return json(await routes.future);
    if (o.path == '/lrs/l1' && o.method == 'PATCH') {
      saved = Map<String, dynamic>.from(o.data as Map);
    }
    return json(o.path == '/lrs/l1' ? lr : []);
  }
}

LookupValue _v(String category, String id, String label) =>
    LookupValue(id: id, category: category, code: label, label: label);

Future<ProviderContainer> _open(WidgetTester tester, _Server server) async {
  SharedPreferences.setMockInitialValues({});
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
          username: 'admin',
          role: UserRole.superAdmin,
          name: 'Admin',
          permissions: [
            'LR_VIEW',
            'LR_EDIT',
            'VIEW_VISTAR_MARGIN',
            'VIEW_TRANSPORTER_RATE',
            'VIEW_CUSTOMER_RATE',
          ],
        ),
      ),
      lookupsProvider.overrideWith(
        (ref) async => {
          'PAY_TYPE': [_v('PAY_TYPE', 'tbb', 'To Be Billed')],
          'DELIVERY_TYPE': [_v('DELIVERY_TYPE', 'door', 'Door')],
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
          initialLocation: '/edit',
          routes: [
            GoRoute(
              path: '/edit',
              builder: (_, _) =>
                  const Scaffold(body: CreateLrScreen(editId: 'l1')),
            ),
            GoRoute(
              path: '/lrs/:id',
              builder: (_, _) => const Scaffold(body: Text('LR page')),
            ),
          ],
        ),
      ),
    ),
  );
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  return container;
}

void main() {
  testWidgets('the LR brings its route, before the list is there', (
    tester,
  ) async {
    final server = _Server();
    final container = await _open(tester, server);
    expect(container.read(routesProvider), isEmpty, reason: 'still loading');
    expect(find.text('PUNE → HOSUR'), findsOneWidget);
    expect(find.text('Select route'), findsNothing);
    // With its rate: 1500 for the customer less 1000 freight.
    expect(find.text('₹500'), findsWidgets);

    await tester.tap(find.text('Save Changes'));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(server.saved, isNotNull, reason: 'nothing left to fill in');
    expect(
      {
        for (final k in ['route_id', 'from_city', 'to_city', 'vistar_margin'])
          k: server.saved![k],
      },
      {
        'route_id': 'r1',
        'from_city': 'PUNE',
        'to_city': 'HOSUR',
        'vistar_margin': 500.0,
      },
    );
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('an LR without a route still asks for one', (tester) async {
    final server = _Server();
    server.lr = {...server.lr, 'route_id': null, 'route': null};
    await _open(tester, server);
    expect(find.text('Select route'), findsOneWidget);
    await tester.tap(find.text('Save Changes'));
    await tester.pump(const Duration(seconds: 1));
    expect(server.saved, isNull);
    await tester.pump(const Duration(seconds: 10));
  });

  test('the route is read from the LR only when it is there in full', () {
    final lr = _Server().lr;
    final r = LorryReceipt.fromJson(lr).routeMaster!;
    expect([r.id, r.name, r.customerRate], ['r1', 'PUNE → HOSUR', 1500]);
    // The LR list sends the towns only.
    expect(LorryReceipt.fromJson({...lr}..remove('route')).routeMaster, isNull);
    expect(
      LorryReceipt.fromJson({
        ...lr,
        'route': {'from_city': 'PUNE', 'to_city': 'HOSUR'},
      }).routeMaster,
      isNull,
    );
  });
}
