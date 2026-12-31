import 'dart:math';

import 'package:dio/dio.dart';

import '../telemetry/telemetry.dart';
import 'api_config.dart';
import 'api_exception.dart';
import 'token_storage.dart';

/// Put `extra: {kNoRetryExtra: true}` on a request to opt it out of the
/// transient retry in [ApiClient].
///
/// The retry treats a connection error as "never reached the server", which is
/// true for a DNS or connect-timeout failure but NOT for a socket dropped
/// mid-flight. For a non-idempotent write — issuing an invoice, say — the
/// request may already have been applied, and the retry then returns the
/// server's rejection of the duplicate, reporting a success as a failure.
const String kNoRetryExtra = 'lrm_no_retry';

final _jitter = Random();

/// Wait before transient retry [attempt] (1-based): ~1s, then ~3s, plus up to
/// 25% jitter so the desks at one site do not retry in step.
///
/// It was 400 ms then 800 ms, shorter than a site Wi-Fi blip: in October 2026
/// the event tracker still logged ~150 lr_app connectionErrors on reads
/// (`/tracking/lr/:id/route`, `/part-descriptions`, `/lrs/next-number`) whose
/// three tries had all failed within ~1.2 s.
Duration transientRetryDelay(int attempt, {Random? random}) {
  final ms = 1000 * pow(3, attempt - 1);
  final r = (random ?? _jitter).nextDouble();
  return Duration(milliseconds: (ms * (1 + r * 0.25)).round());
}

class ApiClient {
  ApiClient(this._tokens)
    : _dio = Dio(
        BaseOptions(
          baseUrl: ApiConfig.baseUrl,
          connectTimeout: ApiConfig.connectTimeout,
          receiveTimeout: ApiConfig.receiveTimeout,
          contentType: Headers.jsonContentType,
          responseType: ResponseType.json,
          // Never serve stale data from the browser HTTP cache — this is a
          // live operational app, so every read must hit the server. The
          // server answers `no-store`; these ask for a fresh answer from one
          // that does not yet. Not with a changing address (`_ts=<now>`): the
          // browser remembers its permission check per address, so that cost
          // an extra OPTIONS trip on every read.
          headers: const {'Cache-Control': 'no-cache', 'Pragma': 'no-cache'},
        ),
      ) {
    _dio.interceptors.add(_buildAuthInterceptor());
    // Usage analytics: named actions and failed calls. Changes nothing about
    // the request or its handling (core/telemetry/telemetry.dart). Added after
    // the auth interceptor, so it sees what that one passes on: a request
    // replayed after a token refresh is counted once, on its replay; a 401 or
    // a failure the transient retry recovered from is not an error. The bare
    // Dio clients below (token refresh, transient retry) are not covered.
    _dio.interceptors.add(TelemetryInterceptor());
  }

  final Dio _dio;
  final TokenStorage _tokens;

  bool _refreshing = false;
  final List<_PendingRequest> _queue = [];

  Dio get dio => _dio;

  InterceptorsWrapper _buildAuthInterceptor() {
    return InterceptorsWrapper(
      onRequest: (options, handler) async {
        final token = await _tokens.readAccess();
        if (token != null && token.isNotEmpty) {
          options.headers['Authorization'] = 'Bearer $token';
        }
        handler.next(options);
      },
      onError: (e, handler) async {
        final isAuthFailure = e.response?.statusCode == 401;
        final alreadyRetried = e.requestOptions.extra['__retried'] == true;
        if (!isAuthFailure || alreadyRetried) {
          // Transient upstream errors (e.g. the DB briefly unreachable) on
          // idempotent GETs are retried a couple of times before surfacing.
          if (await _maybeRetryTransient(e, handler)) return;
          handler.next(_withMappedError(e));
          return;
        }

        final refresh = await _tokens.readRefresh();
        final access = await _tokens.readAccess();
        if (refresh == null || refresh.isEmpty) {
          await _tokens.clear();
          handler.next(_withMappedError(e));
          return;
        }

        final request = _PendingRequest(e.requestOptions, handler);
        if (_refreshing) {
          _queue.add(request);
          return;
        }

        // The session was renewed since this request left, most likely by
        // another tab: carry on with that pair. Should it be refused as well,
        // it is renewed on the way back here.
        if (access != null &&
            access.isNotEmpty &&
            e.requestOptions.headers['Authorization'] != 'Bearer $access') {
          await _replay(request, access, renewed: false);
          return;
        }

        _refreshing = true;
        try {
          final newAccess = await _renew(refresh);
          _refreshing = false;
          final waiting = [request, ..._queue];
          _queue.clear();
          for (final pending in waiting) {
            await _replay(pending, newAccess);
          }
        } catch (_) {
          _refreshing = false;
          final waiting = [..._queue];
          _queue.clear();
          for (final pending in waiting) {
            pending.handler.next(_withMappedError(e));
          }
          handler.next(_withMappedError(e));
        }
      },
    );
  }

  /// Retries idempotent GETs on transient upstream failures (5xx) using a bare
  /// Dio so it doesn't recurse through this interceptor. Returns true when it
  /// resolved the request. The original request's headers (incl. auth) are
  /// preserved on `RequestOptions`.
  Future<bool> _maybeRetryTransient(
    DioException e,
    ErrorInterceptorHandler handler,
  ) async {
    final opts = e.requestOptions;
    final status = e.response?.statusCode ?? 0;
    final transient5xx =
        status == 500 || status == 502 || status == 503 || status == 504;
    // A pre-connection failure (DNS lookup / connect timeout) means the request
    // never reached the server, so retrying is safe for ANY method — this is
    // the common flaky-mobile-network case (e.g. "Failed host lookup").
    final preConnect =
        e.type == DioExceptionType.connectionError ||
        e.type == DioExceptionType.connectionTimeout;
    final isGet = opts.method.toUpperCase() == 'GET';
    final retryGet5xx = isGet && transient5xx;
    // A read that timed out waiting for the body is safe to ask for again.
    final retryGetTimeout = isGet && e.type == DioExceptionType.receiveTimeout;
    if (!preConnect && !retryGet5xx && !retryGetTimeout) return false;
    // A call site may opt out (see [kNoRetryExtra]). connectionError also covers
    // a socket dropped MID-request, which may well have reached the server, so
    // for a non-idempotent write the retry can hit an action that already
    // succeeded and report it back as a failure.
    if (opts.extra[kNoRetryExtra] == true) return false;

    final bare = Dio(
      BaseOptions(
        baseUrl: ApiConfig.baseUrl,
        connectTimeout: ApiConfig.connectTimeout,
        receiveTimeout: ApiConfig.receiveTimeout,
      ),
    );
    for (var attempt = 1; attempt <= 2; attempt++) {
      await Future.delayed(transientRetryDelay(attempt));
      if (opts.cancelToken?.isCancelled ?? false) return false;
      try {
        final resp = await bare.fetch(opts);
        handler.resolve(resp);
        return true;
      } on DioException {
        // try again, then fall through to surface the original error
      }
    }
    return false;
  }

  /// A new access token for the session, by renewing it with [refresh].
  ///
  /// Only the server saying that the session is over (401 or 403) clears what
  /// is saved. Anything else keeps it, so the next request or launch can
  /// recover instead of forcing a needless sign-in: a server that is away or
  /// just being deployed (5xx, timeout, or a 404 from the proxy in front of
  /// it), or one that is asked too often (429).
  Future<String> _renew(String refresh) async {
    try {
      return await _refreshTokens(refresh);
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      if (status != 401 && status != 403) rethrow;
      final access = await _renewedElsewhere(refresh);
      if (access != null) return access;
      await _tokens.clear();
      rethrow;
    }
  }

  /// The access token another tab stored in place of [refresh], or null when
  /// none did. Two tabs may renew with the same token at the same moment: the
  /// slower one is refused, and the new pair may take a moment to be stored.
  Future<String?> _renewedElsewhere(String refresh) async {
    for (final wait in const [Duration.zero, Duration(seconds: 1)]) {
      await Future<void>.delayed(wait);
      final stored = await _tokens.readRefresh();
      if (stored == null) return null;
      if (stored != refresh) return _tokens.readAccess();
    }
    return null;
  }

  Future<String> _refreshTokens(String refreshToken) async {
    // Bare Dio to avoid recursing through this interceptor. Generous timeouts +
    // a few retries so a cold-starting backend (Render free tier spins down
    // after inactivity) doesn't fail the refresh and nuke the session on
    // reopen. The refresh token is only rotated on a SUCCESSFUL response, so
    // retrying after a transient failure is safe (the token wasn't consumed).
    final raw = Dio(
      BaseOptions(
        baseUrl: ApiConfig.baseUrl,
        connectTimeout: ApiConfig.connectTimeout,
        receiveTimeout: ApiConfig.receiveTimeout,
      ),
    )..httpClientAdapter = _dio.httpClientAdapter;
    DioException? lastErr;
    for (var attempt = 1; attempt <= 3; attempt++) {
      try {
        final res = await raw.post(
          '/auth/refresh',
          data: {'refresh_token': refreshToken},
        );
        final data = (res.data['data'] as Map).cast<String, dynamic>();
        final access = data['access_token'] as String;
        final refresh = (data['refresh_token'] as String?) ?? refreshToken;
        await _tokens.write(access: access, refresh: refresh);
        return access;
      } on DioException catch (e) {
        // A 4xx will not be better the next time — stop and surface it.
        final status = e.response?.statusCode ?? 0;
        if (status >= 400 && status < 500) rethrow;
        // Transient (5xx / timeout / connection) — wait for the backend to wake.
        lastErr = e;
        if (attempt < 3) {
          await Future.delayed(Duration(milliseconds: 700 * attempt));
        }
      }
    }
    throw lastErr!;
  }

  /// Sends a refused request again with [newAccess]. When that token was just
  /// [renewed], a second refusal is final.
  Future<void> _replay(
    _PendingRequest pending,
    String newAccess, {
    bool renewed = true,
  }) async {
    final opts = pending.options;
    opts.extra['__retried'] = renewed;
    opts.headers['Authorization'] = 'Bearer $newAccess';
    try {
      final resp = await _dio.fetch(opts);
      pending.handler.resolve(resp);
    } on DioException catch (err) {
      pending.handler.next(_withMappedError(err));
    }
  }

  // Turns Dio's raw transport errors (e.g. "Failed host lookup: '…'") into a
  // short, human message. Server errors with a JSON body override this below.
  String _friendlyNetworkMessage(DioException e) {
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return 'The server is taking too long to respond. Please check your '
            'internet connection and try again.';
      case DioExceptionType.connectionError:
        return "Can't reach the server. Please check your internet connection "
            'and try again.';
      case DioExceptionType.badCertificate:
        return 'Secure connection to the server failed. Please try again.';
      case DioExceptionType.cancel:
        return 'The request was cancelled.';
      case DioExceptionType.badResponse:
      case DioExceptionType.unknown:
        final raw = e.message ?? '';
        if (raw.contains('Failed host lookup') ||
            raw.contains('SocketException') ||
            raw.contains('XMLHttpRequest') ||
            raw.contains('Connection refused')) {
          return "Can't reach the server. Please check your internet "
              'connection and try again.';
        }
        return 'Something went wrong. Please try again.';
    }
  }

  DioException _withMappedError(DioException e) {
    final status = e.response?.statusCode ?? 0;
    final body = e.response?.data;
    String code = 'NETWORK_ERROR';
    String message = _friendlyNetworkMessage(e);
    String? traceId;
    dynamic details;
    if (body is Map) {
      code = body['code']?.toString() ?? code;
      // Envelope responses use `error`; the global error handler uses `message`.
      message =
          body['error']?.toString() ?? body['message']?.toString() ?? message;
      traceId = body['traceId']?.toString();
      // VALIDATION_ERROR ships Joi's details[]; VERSION_CONFLICT ships
      // current_version; HAS_REFERENCES ships references{}. Keep the whole
      // body so callers can read whichever they need.
      details = body;
    }
    return e.copyWith(
      error: ApiException(
        status: status,
        code: code,
        message: message,
        traceId: traceId,
        details: details,
      ),
    );
  }
}

class _PendingRequest {
  _PendingRequest(this.options, this.handler);
  final RequestOptions options;
  final ErrorInterceptorHandler handler;
}
