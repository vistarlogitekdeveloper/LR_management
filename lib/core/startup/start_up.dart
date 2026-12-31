import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../features/auth/providers/auth_provider.dart';
import '../observability/error_reporter.dart';
import '../router/app_router.dart';

/// Holds back the first picture until it is the right one: the person's own
/// screen, in the app's letters. Call it just before `runApp`.
///
/// Meanwhile the browser keeps showing the logo in `web/index.html`. Without
/// this the logo made way for an empty page with a spinner while `/auth/me`
/// was on its way, and then for text that changed its letters.
///
/// After [limit] the app opens as it is: on the waiting page, or with the
/// letters still to come. A phone has no logo to keep showing, so there only
/// the letters count ([waitForSession]).
Future<void> openWhenReady(
  WidgetsBinding binding,
  ProviderContainer container, {
  bool waitForSession = kIsWeb,
  Duration limit = const Duration(seconds: 5),
}) async {
  binding.deferFirstFrame();
  try {
    await _firstScreen(
      binding,
      container,
      waitForSession: waitForSession,
    ).timeout(limit);
  } on TimeoutException {
    // Slow, not broken: the waiting page says so better than a logo does.
  } catch (error, stack) {
    // A font that cannot be read is no reason to stay shut.
    report(error, stack, feature: 'start-up', level: LogLevel.warn);
  } finally {
    binding.allowFirstFrame();
  }
}

Future<void> _firstScreen(
  WidgetsBinding binding,
  ProviderContainer container, {
  required bool waitForSession,
}) async {
  if (waitForSession) {
    await _sessionKnown(container);
    // The router leaves its waiting page a few frames after that.
    final router = container.read(routerProvider).routerDelegate;
    while (router.currentConfiguration.uri.path == '/splash') {
      await binding.endOfFrame;
    }
  }
  // Building the screen is what asks for its fonts.
  await binding.endOfFrame;
  await GoogleFonts.pendingFonts();
}

/// Done once the saved session is confirmed, refused or absent. Reading the
/// provider is also what starts the question, before anything is built.
Future<void> _sessionKnown(ProviderContainer container) async {
  if (!container.read(authProvider).initializing) return;
  final known = Completer<void>();
  final listening = container.listen(authProvider, (_, next) {
    if (!next.initializing && !known.isCompleted) known.complete();
  });
  try {
    await known.future;
  } finally {
    listening.close();
  }
}
