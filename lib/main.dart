import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_web_plugins/url_strategy.dart';

import 'core/constants/app_strings.dart';
import 'core/observability/error_reporter.dart';
import 'core/router/app_router.dart';
import 'core/startup/start_up.dart';
import 'core/telemetry/telemetry.dart';
import 'core/theme/app_theme.dart';
import 'core/update/in_app_update_gate.dart';

/// Built once rather than on every [VistarApp.build]: AppTheme.light() assembles
/// a full ThemeData (and a GoogleFonts lookup) each time it is called.
final _theme = AppTheme.light();

/// App-wide messenger so the in-app update "Restart" prompt can show a snack
/// bar from above the router, whichever screen is open.
final _messengerKey = GlobalKey<ScaffoldMessengerState>();

void main() {
  // bootstrap() installs the four global error handlers §11 requires and then
  // calls runApp inside a guarded zone — so a throw during the very first frame
  // is reported instead of vanishing.
  bootstrap(
    () {
      usePathUrlStrategy();
      // Made here rather than by a ProviderScope, so that the saved session is
      // being checked while the first screen is built. Lives as long as the app.
      final container = ProviderContainer();
      final binding = WidgetsFlutterBinding.ensureInitialized();
      unawaited(openWhenReady(binding, container));
      return UncontrolledProviderScope(
        container: container,
        child: const VistarApp(),
      );
    },
    // Usage analytics: off unless the build carries ET_APP_ID + ET_WRITE_KEY
    // (core/telemetry/telemetry.dart), and then waits at most 2 s and never
    // throws. Off, nothing runs before runApp, exactly as before.
    beforeRunApp: Telemetry.enabled ? Telemetry.init : null,
  );
}

class VistarApp extends ConsumerWidget {
  const VistarApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    return MaterialApp.router(
      title: '${AppStrings.appName} (${AppStrings.appShortName})',
      debugShowCheckedModeBanner: false,
      theme: _theme,
      routerConfig: router,
      scaffoldMessengerKey: _messengerKey,
      // Google Play flexible update prompt (Android release builds only).
      builder: (context, child) => InAppUpdateGate(
        messengerKey: _messengerKey,
        child: child ?? const SizedBox.shrink(),
      ),
    );
  }
}
