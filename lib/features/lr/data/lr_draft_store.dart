import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// A Create LR form saved on this device while it was being filled, so a
/// closed tab, a crash or a dead battery doesn't lose the work.
class LrDraft {
  final DateTime savedAt;

  /// The form snapshot (same shape as an LR template's payload).
  final Map<String, dynamic> form;

  /// The LR date the user picked, if any.
  final DateTime? lrDate;

  const LrDraft({required this.savedAt, required this.form, this.lrDate});

  Map<String, dynamic> toJson() => {
    'saved_at': savedAt.toIso8601String(),
    'form': form,
    'lr_date': lrDate?.toIso8601String(),
  };

  static LrDraft? fromJson(Object? j) {
    if (j is! Map) return null;
    final at = DateTime.tryParse('${j['saved_at']}');
    final form = j['form'];
    if (at == null || form is! Map) return null;
    return LrDraft(
      savedAt: at,
      form: Map<String, dynamic>.from(form),
      lrDate: j['lr_date'] == null
          ? null
          : DateTime.tryParse('${j['lr_date']}'),
    );
  }
}

/// One draft per signed-in user on this device. Drafts older than [maxAge]
/// are dropped instead of offered.
class LrDraftStore {
  static const maxAge = Duration(days: 7);
  final String userId;
  const LrDraftStore(this.userId);

  String get _key => 'lr_create_draft_v1:$userId';

  Future<LrDraft?> load({DateTime? now}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw == null) return null;
      final d = LrDraft.fromJson(jsonDecode(raw));
      if (d == null || (now ?? DateTime.now()).difference(d.savedAt) > maxAge) {
        await prefs.remove(_key);
        return null;
      }
      return d;
    } catch (_) {
      return null; // storage unavailable or a corrupt draft: nothing to offer
    }
  }

  Future<void> save(LrDraft d) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _key,
        jsonEncode(d.toJson(), toEncodable: (o) => o.toString()),
      );
    } catch (_) {}
  }

  Future<void> clear() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_key);
    } catch (_) {}
  }
}
