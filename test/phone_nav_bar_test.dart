import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:lr_management/features/auth/providers/auth_provider.dart';
import 'package:lr_management/features/shell/widgets/phone_nav_bar.dart';
import 'package:lr_management/shared/models/user.dart';

AppUser _user(List<String> perms, {UserRole role = UserRole.operator}) =>
    AppUser(username: 't', role: role, name: 'T', permissions: perms);

void main() {
  test('the bar only offers pages the user may open', () {
    List<String> ids(AppUser u) => [
      for (final i in phoneBarItems((i) => i.canAccess(u))) i.id,
    ];
    expect(ids(_user(['LR_CREATE'])), [
      'dashboard',
      'lrs',
      'create',
      'tracking',
    ]);
    // No LR_CREATE: no Create button.
    expect(ids(_user([])), ['dashboard', 'lrs', 'tracking']);
    // Accounts never see the LR pages.
    expect(ids(_user([], role: UserRole.accounts)), ['dashboard', 'tracking']);
  });

  Future<GoRouter> pump(WidgetTester tester, String at) async {
    final router = GoRouter(
      initialLocation: at,
      routes: [
        for (final p in [
          '/dashboard',
          '/lrs',
          '/lrs/new',
          '/tracking',
          '/parties',
        ])
          GoRoute(
            path: p,
            builder: (context, state) => Scaffold(
              drawer: const Drawer(child: Text('Full menu')),
              body: Text('page $p'),
              bottomNavigationBar: PhoneNavBar(location: state.uri.toString()),
            ),
          ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWithValue(_user(['LR_CREATE'])),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }

  int selected(WidgetTester tester) =>
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex!;

  testWidgets('highlights the open page and goes where tapped', (tester) async {
    await pump(tester, '/lrs/new');
    expect(selected(tester), 2); // Create, not LRs as well
    await tester.tap(find.text('Tracking'));
    await tester.pumpAndSettle();
    expect(find.text('page /tracking'), findsOneWidget);
    expect(selected(tester), 3);
  });

  testWidgets('a page not on the bar selects More, which opens the menu', (
    tester,
  ) async {
    await pump(tester, '/parties');
    expect(selected(tester), 4);
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    expect(find.text('Full menu'), findsOneWidget);
  });
}
