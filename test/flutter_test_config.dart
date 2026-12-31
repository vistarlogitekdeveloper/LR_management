import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:lr_management/core/theme/app_theme.dart';

/// Loads the bundled font once, before the tests of a file.
///
/// Otherwise the first widget test asks for it and ends before it is there,
/// which counts as an animation left running. It also means a layout test
/// measures the letters people see.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  AppTheme.light();
  await GoogleFonts.pendingFonts();
  await testMain();
}
