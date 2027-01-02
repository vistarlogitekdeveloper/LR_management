// An LR may carry several e-way bills (28 Dec 2026). Real chain
// form -> LrNotifier -> LrRepository, faking only the HTTP transport.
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
import 'package:lr_management/core/utils/ewb_number.dart';
import 'package:lr_management/core/utils/formatters.dart';
import 'package:lr_management/features/auth/providers/auth_provider.dart';
import 'package:lr_management/features/lookups/data/lookup_value.dart';
import 'package:lr_management/features/lookups/providers/lookups_provider.dart';
import 'package:lr_management/features/lr/data/lr_repository.dart';
import 'package:lr_management/features/lr/providers/lr_providers.dart';
import 'package:lr_management/features/lr/screens/create_lr_screen.dart';
import 'package:lr_management/features/lr/widgets/lr_slip_pdf.dart';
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

const _a = '331000000001';
const _b = '331000000002';
const _c = '331000000003';

/// One LR with e-way bills; saves what the app sends.
class _Server implements HttpClientAdapter {
  List<Map<String, dynamic>> bills = [
    {'id': 'e1', 'number': _a, 'load_type_id': 'full'},
    {'id': 'e2', 'number': _b, 'load_type_id': null},
  ];
  final writes = <String>[];
  List<Map<String, dynamic>> templates = [];
  Object? sentBills;
  bool taken = false;
  int version = 3;

  Map<String, dynamic> get lr => {
    'id': 'l1',
    'number': 'LR/PUN/26-27/00001',
    'lr_date': '2026-12-28',
    'version': version,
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
    'freight': 1000,
    'sent_for_payment': false,
    'pay_type_id': 'tbb',
    'payType': {'code': 'TBB', 'label': 'To Be Billed'},
    'delivery_type_id': 'door',
    'deliveryType': {'code': 'DOOR', 'label': 'Door'},
    'status': {'code': 'BOOKED', 'label': 'Booked'},
    'ewayBills': bills,
    'ewayBill': bills.firstOrNull,
  };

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
          jsonEncode(
            status == 200 ? {'success': true, 'data': data, 'meta': {}} : data,
          ),
          status,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
    if (o.method != 'GET') writes.add('${o.method} ${o.path}');
    if (o.path == '/lrs/l1/eway-bills') {
      if (taken) {
        return json({
          'success': false,
          'error': 'E-way bill $_c is already on LR LR/X.',
          'code': 'EWB_NUMBER_TAKEN',
        }, 409);
      }
      sentBills = (o.data as Map)['bills'];
      return json([]);
    }
    if (o.path == '/lrs/l1' && o.method == 'PATCH') version++;
    if (o.path == '/lrs/l1' || o.path == '/lrs') return json(lr);
    if (o.path.contains('templates')) return json(templates);
    if (o.path == '/routes') {
      return json([
        {'id': 'r1', 'from_city': 'PUNE', 'to_city': 'HOSUR'},
      ]);
    }
    return json([]);
  }
}

LookupValue _v(String category, String id, String label) =>
    LookupValue(id: id, category: category, code: label, label: label);

Future<void> _open(
  WidgetTester tester,
  _Server server, {
  double width = 1400,
  String? editId = 'l1',
  Map<String, Object> stored = const {},
  AppUser? user,
}) async {
  SharedPreferences.setMockInitialValues(stored);
  tester.view.physicalSize = Size(width, 6000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final api = ApiClient(_MemTokens())..dio.httpClientAdapter = server;
  final container = ProviderContainer(
    overrides: [
      apiClientProvider.overrideWithValue(api),
      currentUserProvider.overrideWith((ref) => user),
      lookupsProvider.overrideWith(
        (ref) async => {
          'PAY_TYPE': [_v('PAY_TYPE', 'tbb', 'To Be Billed')],
          'DELIVERY_TYPE': [_v('DELIVERY_TYPE', 'door', 'Door')],
          'EWB_LOAD_TYPE': [
            _v('EWB_LOAD_TYPE', 'full', 'Full Load'),
            _v('EWB_LOAD_TYPE', 'part', 'Part Load'),
          ],
        },
      ),
    ],
  );
  addTearDown(container.dispose);
  // The app's route gate loads the masters before the form opens.
  await tester.runAsync(container.read(routesProvider.notifier).refresh);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        routerConfig: GoRouter(
          initialLocation: '/edit',
          routes: [
            GoRoute(
              path: '/edit',
              builder: (_, _) => Scaffold(body: CreateLrScreen(editId: editId)),
            ),
            GoRoute(
              path: '/lrs/:id',
              builder: (_, _) => Scaffold(
                body: Consumer(
                  builder: (_, ref, _) => Text(
                    'LR page v${ref.watch(lrDetailProvider('l1')).valueOrNull?.version}',
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  // As the LR page does while the form it opened is on top of it.
  container.listen(lrDetailProvider('l1'), (_, _) {});
  await tester.pumpAndSettle();
}

Finder get _numbers => find.byWidgetPredicate(
  (w) =>
      w is TextField &&
      w.maxLength == ewbMaxLength &&
      w.decoration?.hintText == 'Optional',
);

/// The "Valid Upto" fields, as shown.
List<String> _dates(WidgetTester t) => [
  for (final f in find.byKey(const ValueKey('ewb-valid-upto')).evaluate())
    t
        .widget<Text>(
          find
              .descendant(
                of: find.byElementPredicate((e) => e == f),
                matching: find.byType(Text),
              )
              .first,
        )
        .data!,
];

/// Opens the calendar of bill [i] and takes the day it opens on, or [day] of
/// the month shown.
Future<void> _pickDate(WidgetTester t, int i, {int? day}) async {
  await t.tap(find.byKey(const ValueKey('ewb-valid-upto')).at(i));
  await t.pumpAndSettle();
  if (day != null) {
    await t.tap(
      find.descendant(
        of: find.byType(CalendarDatePicker),
        matching: find.text('$day'),
      ),
    );
    await t.pumpAndSettle();
  }
  await t.tap(find.text('OK'));
  await t.pumpAndSettle();
}

DateTime _day(int offset) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day + offset);
}

String _ymd(DateTime d) => d.toIso8601String().substring(0, 10);

List<String> _shown(WidgetTester t) => [
  for (final f in t.widgetList<TextField>(_numbers)) f.controller!.text,
];

void main() {
  testWidgets('edit: every bill is shown; add, remove, save the set', (
    tester,
  ) async {
    final server = _Server();
    await _open(tester, server);
    expect(_shown(tester), [_a, _b]);
    expect(find.text('E-Way Bills (2)'), findsOneWidget);

    await tester.tap(find.text('Add E-Way Bill'));
    await tester.pumpAndSettle();
    expect(_shown(tester), [_a, _b, '']);

    // The same number twice is stopped here.
    await tester.enterText(_numbers.at(2), _a);
    await tester.tap(find.text('Save Changes'));
    await tester.pumpAndSettle();
    expect(find.text('This number is entered twice'), findsNWidgets(2));
    expect(server.writes, isEmpty);

    await tester.enterText(_numbers.at(2), _c);
    await tester.tap(find.byTooltip('Remove e-way bill').at(1));
    await tester.pumpAndSettle();
    expect(_shown(tester), [_a, _c]);

    await tester.tap(find.text('Save Changes'));
    await tester.pumpAndSettle();
    expect(server.writes, ['PATCH /lrs/l1', 'PUT /lrs/l1/eway-bills']);
    expect(server.sentBills, [
      {'number': _a, 'load_type_id': 'full'},
      {'number': _c, 'load_type_id': null},
    ]);
    expect(find.text('LR page v4'), findsOneWidget);
  });

  testWidgets('a 14-digit number (from 1 Jan 2027) is saved, 13 is not', (
    tester,
  ) async {
    final server = _Server();
    await _open(tester, server);
    await tester.enterText(_numbers.at(1), '3310000000021');
    await tester.tap(find.text('Save Changes'));
    await tester.pumpAndSettle();
    expect(find.text('EWB must be 12 or 14 digits'), findsOneWidget);
    expect(server.writes, isEmpty);
    await tester.enterText(_numbers.at(1), '33100000000214');
    await tester.tap(find.text('Save Changes'));
    await tester.pumpAndSettle();
    expect((server.sentBills as List).last['number'], '33100000000214');
  });

  test('e-way bill numbers: 12 or 14 digits', () {
    expect(ewbNumberError('331000000001'), isNull);
    expect(ewbNumberError('33100000000123'), isNull);
    for (final v in ['', '33100000000', '3310000000012', '331000000001234']) {
      expect(ewbNumberError(v), 'EWB must be 12 or 14 digits');
    }
    expect(ewbNumberError('33100000000A'), 'Digits only');
  });

  testWidgets('edit: unchanged bills are not sent', (tester) async {
    final server = _Server();
    await _open(tester, server);
    await tester.tap(find.text('Save Changes'));
    await tester.pumpAndSettle();
    expect(server.writes, ['PATCH /lrs/l1']);
  });

  testWidgets('edit: removing the only bill saves an empty set', (
    tester,
  ) async {
    final server = _Server()..bills = [_Server().bills.first];
    await _open(tester, server);
    expect(find.byTooltip('Remove e-way bill'), findsNothing);
    await tester.enterText(_numbers, '');
    await tester.tap(find.text('Save Changes'));
    await tester.pumpAndSettle();
    expect(server.sentBills, isEmpty);
  });

  testWidgets('a number on another LR: the form stays and says which', (
    tester,
  ) async {
    final server = _Server()..taken = true;
    await _open(tester, server);
    await tester.enterText(_numbers.at(1), _c);
    await tester.tap(find.text('Save Changes'));
    await tester.pumpAndSettle();
    expect(find.textContaining('is already on LR LR/X'), findsOneWidget);
    expect(
      find.textContaining('Correct the e-way bill number'),
      findsOneWidget,
    );
    expect(find.textContaining('press Save again'), findsNothing);
    expect(_shown(tester), [_a, _c]);
    server.taken = false;
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save Changes'));
    await tester.pumpAndSettle();
    expect(find.textContaining('LR page v'), findsOneWidget);
  });

  testWidgets('phone width: rows fit, with their remove buttons', (
    tester,
  ) async {
    await _open(tester, _Server(), width: 412);
    expect(_shown(tester), [_a, _b]);
    expect(find.byTooltip('Remove e-way bill'), findsNWidgets(2));
  });

  test('a new LR: the bills are saved right after it', () async {
    final server = _Server();
    final api = ApiClient(_MemTokens())..dio.httpClientAdapter = server;
    final repo = LrRepository(api, const {});
    await repo.create(
      {},
      ewbs: const [
        EwbInput(number: _a),
        EwbInput(number: _b),
      ],
    );
    expect(server.writes, ['POST /lrs', 'PUT /lrs/l1/eway-bills']);
    expect(server.sentBills, hasLength(2));
    server.writes.clear();
    await repo.create({});
    expect(server.writes, ['POST /lrs']);
  });

  test('a server that sends one bill still reads', () {
    final json = _Server().lr..remove('ewayBills');
    expect(LorryReceipt.fromJson(json).ewbs.single.number, _a);
    json['ewayBill'] = null;
    expect(LorryReceipt.fromJson(json).ewbs, isEmpty);
  });

  group('the real expiry date of a bill', () {
    testWidgets('is shown when saved; only a date picked here is sent', (
      tester,
    ) async {
      final server = _Server();
      server.bills[0]['expiry_at'] = _ymd(_day(9));
      await _open(tester, server);
      expect(_dates(tester), [formatDate(_day(9)), 'Optional']);
      expect(find.text('If left empty, 15 days are assumed'), findsOneWidget);

      await _pickDate(tester, 1); // opens on today
      expect(_dates(tester), [formatDate(_day(9)), formatDate(_day(0))]);
      expect(find.text('If left empty, 15 days are assumed'), findsNothing);
      await tester.tap(find.text('Save Changes'));
      await tester.pumpAndSettle();
      // A plain date: the server counts in UTC, so a time could move the day.
      expect(server.sentBills, [
        {'number': _a, 'load_type_id': 'full'},
        {'number': _b, 'load_type_id': null, 'expiry_at': _ymd(_day(0))},
      ]);
    });

    testWidgets('an assumed date of a saved bill can be corrected backwards', (
      tester,
    ) async {
      final server = _Server();
      // The 15th of last month, so that the 10th is a day of the same month.
      final now = DateTime.now();
      server.bills[0]['expiry_at'] = _ymd(
        DateTime(now.year, now.month - 1, 15),
      );
      await _open(tester, server);
      await _pickDate(tester, 0, day: 10);
      await tester.tap(find.text('Save Changes'));
      await tester.pumpAndSettle();
      expect((server.sentBills as List).first, {
        'number': _a,
        'load_type_id': 'full',
        'expiry_at': _ymd(DateTime(now.year, now.month - 1, 10)),
      });
    });

    testWidgets('belongs to its number: another bill does not inherit it', (
      tester,
    ) async {
      final server = _Server();
      server.bills[0]['expiry_at'] = _ymd(_day(-20));
      await _open(tester, server);
      await tester.enterText(_numbers.first, _c);
      await tester.pumpAndSettle();
      expect(_dates(tester).first, 'Optional');
      await tester.tap(find.text('Save Changes'));
      await tester.pumpAndSettle();
      // With the old date the server would answer that the new bill has expired.
      expect((server.sentBills as List).first, {
        'number': _c,
        'load_type_id': 'full',
      });
    });

    testWidgets('can be taken back before saving', (tester) async {
      final server = _Server();
      server.bills[0]['expiry_at'] = _ymd(_day(9));
      await _open(tester, server);
      await _pickDate(tester, 0, day: null);
      await _pickDate(tester, 1);
      await tester.tap(find.byTooltip('Remove the date').last);
      await tester.pumpAndSettle();
      expect(_dates(tester), [formatDate(_day(9)), 'Optional']);
      await tester.tap(find.text('Save Changes'));
      await tester.pumpAndSettle();
      expect(server.writes, ['PATCH /lrs/l1'], reason: 'nothing changed');
    });

    const user = AppUser(
      id: 'u1',
      username: 'op',
      role: UserRole.operator,
      name: 'Operator',
      permissions: ['LR_VIEW', 'LR_CREATE', 'LR_EDIT'],
    );
    Map<String, dynamic> snapshot(DateTime validUpto) => {
      'eway_bills': [
        {'number': _c, 'load_type_id': 'full', 'valid_upto': _ymd(validUpto)},
      ],
    };
    Map<String, Object> draft(DateTime validUpto) => {
      'lr_create_draft_v1:u1': jsonEncode({
        'saved_at': DateTime.now().toIso8601String(),
        'form': snapshot(validUpto),
      }),
    };

    testWidgets('comes back with a draft', (tester) async {
      await _open(
        tester,
        _Server(),
        editId: null,
        user: user,
        stored: draft(_day(3)),
      );
      expect(_dates(tester), ['Optional']);
      await tester.tap(find.text('Restore it'));
      await tester.pumpAndSettle();
      expect(_shown(tester), [_c]);
      expect(_dates(tester), [formatDate(_day(3))]);
    });

    testWidgets('a new bill whose day has passed is stopped here', (
      tester,
    ) async {
      final server = _Server();
      await _open(
        tester,
        server,
        editId: null,
        user: user,
        stored: draft(_day(-1)),
      );
      await tester.tap(find.text('Restore it'));
      await tester.pumpAndSettle();
      Form.of(
        tester.element(find.byKey(const ValueKey('ewb-valid-upto'))),
      ).validate();
      await tester.pumpAndSettle();
      expect(find.text('This bill has expired'), findsOneWidget);
      // Today is its last day: still valid.
      await _pickDate(tester, 0);
      expect(_dates(tester), [formatDate(_day(0))]);
      expect(find.text('This bill has expired'), findsNothing);
      expect(server.writes, isEmpty);
    });

    testWidgets('is not taken from a template: that was another bill', (
      tester,
    ) async {
      final server = _Server()
        ..templates = [
          {'id': 't1', 'title': 'PUNE HOSUR', 'payload': snapshot(_day(3))},
        ];
      await _open(tester, server, editId: null, user: user);
      await tester.tap(find.text('Select a template to pre-fill'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('PUNE HOSUR').last);
      await tester.pumpAndSettle();
      expect(_shown(tester), [_c]);
      expect(_dates(tester), ['Optional']);
    });

    testWidgets('a date without a number is not lost unnoticed', (
      tester,
    ) async {
      final server = _Server()..bills = [];
      await _open(tester, server);
      await _pickDate(tester, 0);
      await tester.tap(find.text('Save Changes'));
      await tester.pumpAndSettle();
      expect(find.text('Enter the number'), findsOneWidget);
      expect(server.writes, isEmpty);
    });

    test('of a new LR is sent as a plain date', () async {
      final server = _Server();
      final api = ApiClient(_MemTokens())..dio.httpClientAdapter = server;
      await LrRepository(api, const {}).create(
        {},
        ewbs: [
          EwbInput(number: _a, validUpto: DateTime(2027, 1, 5)),
          const EwbInput(number: _b),
        ],
      );
      expect(server.sentBills, [
        {'number': _a, 'load_type_id': null, 'expiry_at': '2027-01-05'},
        {'number': _b, 'load_type_id': null},
      ]);
    });

    test('counts as a change only when it differs', () {
      final saved = [EwayBill(number: _a, expiry: DateTime(2027, 1, 5))];
      bool same(DateTime? d) =>
          EwbInput.same([EwbInput(number: _a, validUpto: d)], saved);
      expect(same(null), isTrue);
      expect(same(DateTime(2027, 1, 5)), isTrue);
      expect(same(DateTime(2027, 1, 6)), isFalse);
    });
  });

  test('same set, whatever the order', () {
    const saved = [
      EwayBill(number: _a, loadTypeId: 'full'),
      EwayBill(number: _b),
    ];
    const a = EwbInput(number: _a, loadTypeId: 'full');
    const b = EwbInput(number: _b);
    expect(EwbInput.same([b, a], saved), isTrue);
    expect(EwbInput.same([a], saved), isFalse);
    expect(EwbInput.same([const EwbInput(number: _a), b], saved), isFalse);
    expect(EwbInput.same([a, const EwbInput(number: _c)], saved), isFalse);
  });

  test('the slip prints with one, three and thirty bills', () async {
    for (final n in [1, 3, 30]) {
      final server = _Server()
        ..bills = [
          for (var i = 0; i < n; i++) {'number': '${331000000000 + i}'},
        ];
      final bytes = await buildLrSlipPdf(
        lr: LorryReceipt.fromJson(server.lr),
        company: const LrSlipCompany(
          name: 'VISTAR',
          tagline: 'Logistics',
          address: 'Pune',
          gstin: '27AAECV9694A1ZZ',
        ),
      );
      expect(bytes.length, greaterThan(1000));
    }
  });
}
