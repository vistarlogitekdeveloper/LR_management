import 'package:flutter_test/flutter_test.dart';
import 'package:lr_management/features/lr/data/lr_draft_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final at = DateTime(2026, 12, 22, 10, 30);
  LrDraft draft() => LrDraft(
    savedAt: at,
    form: {
      'customer_name': 'Endurance',
      'invoices': [
        {'invoice_no': 'INV-1', 'parts': <Object>[]},
      ],
    },
    lrDate: DateTime(2026, 12, 21),
  );

  test('saves, loads and clears a draft', () async {
    const store = LrDraftStore('u1');
    await store.save(draft());
    final d = await store.load(now: at.add(const Duration(hours: 1)));
    expect(d!.form['customer_name'], 'Endurance');
    expect((d.form['invoices'] as List).single['invoice_no'], 'INV-1');
    expect(d.lrDate, DateTime(2026, 12, 21));
    await store.clear();
    expect(await store.load(now: at), isNull);
  });

  test('each user has their own draft', () async {
    await const LrDraftStore('u1').save(draft());
    expect(await const LrDraftStore('u2').load(now: at), isNull);
  });

  test('a draft older than a week is dropped', () async {
    const store = LrDraftStore('u1');
    await store.save(draft());
    expect(await store.load(now: at.add(const Duration(days: 8))), isNull);
    expect(await store.load(now: at), isNull); // removed, not just hidden
  });

  test('a corrupt draft is ignored', () async {
    SharedPreferences.setMockInitialValues({
      'lr_create_draft_v1:u1': '{not json',
    });
    expect(await const LrDraftStore('u1').load(now: at), isNull);
  });
}
