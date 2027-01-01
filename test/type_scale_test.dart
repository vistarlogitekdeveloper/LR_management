import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lr_management/core/theme/app_type.dart';

void main() {
  test('the app has four font sizes', () {
    expect(
      [AppType.small, AppType.body, AppType.title, AppType.display],
      [12, 14, 18, 24],
    );
  });

  test('screens use those sizes, not numbers of their own', () {
    // Printed documents and spreadsheets have their own fixed layouts.
    final skip = RegExp(r'_pdf\.dart$|_workbook\.dart$|lr_copy_view|export_');
    final own = RegExp(r'fontSize:\s*[0-9]');
    final found = [
      for (final f in Directory('lib').listSync(recursive: true))
        if (f is File && f.path.endsWith('.dart') && !skip.hasMatch(f.path))
          if (own.hasMatch(f.readAsStringSync())) f.path,
    ];
    expect(found, isEmpty);
  });
}
