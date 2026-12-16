import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_update/in_app_update.dart';
import 'package:lr_management/core/update/in_app_update_controller.dart';
import 'package:lr_management/core/update/in_app_update_gate.dart';

AppUpdateInfo _info({
  UpdateAvailability availability = UpdateAvailability.updateNotAvailable,
  bool flexibleAllowed = false,
  InstallStatus status = InstallStatus.unknown,
}) => AppUpdateInfo(
  updateAvailability: availability,
  immediateUpdateAllowed: false,
  immediateAllowedPreconditions: null,
  flexibleUpdateAllowed: flexibleAllowed,
  flexibleAllowedPreconditions: null,
  availableVersionCode: 4,
  installStatus: status,
  packageName: 'com.vistarlogitek.vtms',
  clientVersionStalenessDays: null,
  updatePriority: 0,
);

class _FakeApi implements PlayUpdateApi {
  _FakeApi(this.info, {this.result = AppUpdateResult.success});

  AppUpdateInfo info;
  AppUpdateResult result;
  Object? checkError;
  int checks = 0;
  int flexibleStarts = 0;
  int completes = 0;
  final statusController = StreamController<InstallStatus>.broadcast();

  @override
  Future<AppUpdateInfo> checkForUpdate() async {
    checks++;
    if (checkError != null) throw checkError!;
    return info;
  }

  @override
  Future<AppUpdateResult> startFlexibleUpdate() async {
    flexibleStarts++;
    return result;
  }

  @override
  Future<void> completeFlexibleUpdate() async => completes++;

  @override
  Stream<InstallStatus> get installStatus => statusController.stream;
}

void main() {
  group('InAppUpdateController', () {
    test(
      'does nothing where Play updates are unsupported (web, debug)',
      () async {
        final api = _FakeApi(
          _info(
            availability: UpdateAvailability.updateAvailable,
            flexibleAllowed: true,
          ),
        );
        var ready = 0;
        final c = InAppUpdateController(
          api: api,
          isSupported: () => false,
          onReadyToInstall: () => ready++,
        );
        await c.checkOnLaunch();
        expect(api.checks, 0);
        expect(api.flexibleStarts, 0);
        expect(ready, 0);
      },
    );

    test('no update available: no dialog', () async {
      final api = _FakeApi(_info());
      final c = InAppUpdateController(
        api: api,
        isSupported: () => true,
        onReadyToInstall: () {},
      );
      await c.checkOnLaunch();
      expect(api.checks, 1);
      expect(api.flexibleStarts, 0);
    });

    test('update available but flexible not allowed: no dialog', () async {
      final api = _FakeApi(
        _info(availability: UpdateAvailability.updateAvailable),
      );
      final c = InAppUpdateController(
        api: api,
        isSupported: () => true,
        onReadyToInstall: () {},
      );
      await c.checkOnLaunch();
      expect(api.flexibleStarts, 0);
    });

    test('update available: shows Play dialog once, and offers restart when '
        'the download finishes', () async {
      final api = _FakeApi(
        _info(
          availability: UpdateAvailability.updateAvailable,
          flexibleAllowed: true,
        ),
      );
      var ready = 0;
      final c = InAppUpdateController(
        api: api,
        isSupported: () => true,
        onReadyToInstall: () => ready++,
      );
      await c.checkOnLaunch();
      await c.checkOnLaunch(); // second call in the same session is a no-op
      expect(api.flexibleStarts, 1);
      expect(ready, 0);

      api.statusController.add(InstallStatus.downloading);
      api.statusController.add(InstallStatus.downloaded);
      api.statusController.add(InstallStatus.downloaded);
      await Future<void>.delayed(Duration.zero);
      expect(ready, 1, reason: 'restart offered exactly once');

      await c.installNow();
      expect(api.completes, 1);
      await c.dispose();
    });

    test('user declines: never offers restart', () async {
      final api = _FakeApi(
        _info(
          availability: UpdateAvailability.updateAvailable,
          flexibleAllowed: true,
        ),
        result: AppUpdateResult.userDeniedUpdate,
      );
      var ready = 0;
      final c = InAppUpdateController(
        api: api,
        isSupported: () => true,
        onReadyToInstall: () => ready++,
      );
      await c.checkOnLaunch();
      api.statusController.add(InstallStatus.downloaded);
      await Future<void>.delayed(Duration.zero);
      expect(ready, 0);
    });

    test(
      'download finished earlier: offers restart straight away, no dialog',
      () async {
        final api = _FakeApi(_info(status: InstallStatus.downloaded));
        var ready = 0;
        final c = InAppUpdateController(
          api: api,
          isSupported: () => true,
          onReadyToInstall: () => ready++,
        );
        await c.checkOnLaunch();
        expect(ready, 1);
        expect(api.flexibleStarts, 0);
      },
    );

    test('resume after a background download offers restart', () async {
      final api = _FakeApi(_info());
      var ready = 0;
      final c = InAppUpdateController(
        api: api,
        isSupported: () => true,
        onReadyToInstall: () => ready++,
      );
      await c.checkOnLaunch();
      api.info = _info(status: InstallStatus.downloaded);
      await c.checkOnResume();
      await c.checkOnResume();
      expect(ready, 1);
    });

    test('Play errors (e.g. sideloaded install) are swallowed', () async {
      final api = _FakeApi(_info())
        ..checkError = Exception('Install Error(-10)');
      final c = InAppUpdateController(
        api: api,
        isSupported: () => true,
        onReadyToInstall: () {},
      );
      await expectLater(c.checkOnLaunch(), completes);
      await expectLater(c.checkOnResume(), completes);
    });
  });

  testWidgets('gate shows a RESTART snack bar that installs the update', (
    tester,
  ) async {
    final api = _FakeApi(_info(status: InstallStatus.downloaded));
    final key = GlobalKey<ScaffoldMessengerState>();
    await tester.pumpWidget(
      MaterialApp(
        scaffoldMessengerKey: key,
        builder: (context, child) => InAppUpdateGate(
          messengerKey: key,
          controllerFactory: (onReady) => InAppUpdateController(
            api: api,
            isSupported: () => true,
            onReadyToInstall: onReady,
          ),
          child: child!,
        ),
        home: const Scaffold(body: Text('home')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('A new version of VTMS is ready.'), findsOneWidget);
    await tester.tap(find.text('RESTART'));
    await tester.pump();
    expect(api.completes, 1);
  });
}
