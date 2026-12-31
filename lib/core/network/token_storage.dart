import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persists the auth tokens so the user stays signed in across refreshes and
/// app restarts.
///
/// Storage backend by platform:
///   - **web**: `shared_preferences` (browser localStorage). `flutter_secure_
///     storage` on web encrypts with SubtleCrypto and frequently fails to
///     decrypt across reloads, which silently logged the user out on every
///     refresh — localStorage persists reliably.
///   - **native (Android/iOS/desktop)**: `flutter_secure_storage`
///     (Keystore/Keychain) so the refresh token is encrypted at rest.
///
/// On the web every open tab shares what is stored. A tab goes on with a pair
/// that another tab stored for the SAME user, and never with somebody else's:
/// its screens still show the first person's name and rights.
class TokenStorage {
  TokenStorage(
    this._secure, [
    this._web = kIsWeb,
    this._preferences = SharedPreferences.getInstance,
  ]);

  final FlutterSecureStorage _secure;
  final bool _web;
  final Future<SharedPreferences> Function() _preferences;

  /// Whose session this tab has: the one stored when it first looked, then the
  /// last one signed in here. Null once signed out here.
  String? _user;
  bool _knowsUser = false;

  static const _accessKey = 'auth.access_token';
  static const _refreshKey = 'auth.refresh_token';

  Future<String?> readAccess() => _read(_accessKey);

  /// Also takes in what another tab has stored since, so [readAccess] then
  /// gives the newest access token.
  Future<String?> readRefresh() => _read(_refreshKey, again: true);

  Future<String?> _read(String key, {bool again = false}) async {
    try {
      if (_web) {
        final prefs = await _preferences();
        // The plugin answers from its own copy, made when the page opened.
        if (again) await prefs.reload();
        return _isOurs(prefs) ? prefs.getString(key) : null;
      }
      return await _secure.read(key: key);
    } catch (_) {
      // A transient read failure must never crash the app or hang a request —
      // treat it as "no token". We deliberately do NOT wipe here, so a one-off
      // glitch can't sign the user out.
      return null;
    }
  }

  bool _isOurs(SharedPreferences prefs) {
    final stored = _userOf(prefs.getString(_accessKey));
    if (!_knowsUser) {
      _user = stored;
      _knowsUser = true;
    }
    return stored == _user;
  }

  /// The user id in an access token (a JWT). A token without one gives itself:
  /// it can only belong to the session it came with.
  static String? _userOf(String? access) {
    if (access == null) return null;
    try {
      final claims = utf8.decode(
        base64Url.decode(base64Url.normalize(access.split('.')[1])),
      );
      return '${(jsonDecode(claims) as Map)['id'] ?? access}';
    } catch (_) {
      return access; // not a JWT
    }
  }

  Future<void> write({required String access, required String refresh}) async {
    try {
      if (_web) {
        final prefs = await _preferences();
        _user = _userOf(access);
        _knowsUser = true;
        await prefs.setString(_accessKey, access);
        await prefs.setString(_refreshKey, refresh);
        return;
      }
      await _secure.write(key: _accessKey, value: access);
      await _secure.write(key: _refreshKey, value: refresh);
    } catch (_) {
      // Persisting failed (storage unavailable). The in-memory session still
      // works for this run; a reload will then require re-login.
    }
  }

  Future<void> clear() async {
    try {
      if (_web) {
        final prefs = await _preferences();
        await prefs.reload();
        final ours = _isOurs(prefs);
        _user = null;
        if (!ours) return; // somebody else has signed in in another tab
        await prefs.remove(_accessKey);
        await prefs.remove(_refreshKey);
        return;
      }
      await _secure.deleteAll();
    } catch (_) {
      // best effort
    }
  }
}
