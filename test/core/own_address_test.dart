import 'package:flutter_test/flutter_test.dart';
import 'package:lr_management/core/network/api_config.dart';

void main() {
  const path = '/api/v1/lr-management';
  final page = Uri.parse('https://x.lr-management.pages.dev/lrs/5?tab=2#top');

  test('a path means the address the page itself came from', () {
    expect(
      ApiConfig.addressFrom(path, page),
      'https://x.lr-management.pages.dev$path',
    );
  });

  test('a full address stays as it is', () {
    const full = 'https://uat-api.vistarlogitek.com$path';
    expect(ApiConfig.addressFrom(full, page), full);
  });
}
