import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import '../models/visit.dart';

/// Thrown when an upload fails. [retryable] is false for errors that will
/// never succeed on retry (e.g. the server rejected the data).
class SyncException implements Exception {
  SyncException(this.message, {this.retryable = true});
  final String message;
  final bool retryable;

  @override
  String toString() => message;
}

/// The remote side of sync. Uploads must be idempotent on [Visit.id]:
/// sending the same visit twice must not create two records.
abstract class VisitApi {
  Future<void> upload(Visit visit);
}

/// A local stub that behaves like a flaky field network.
///
/// * [online] false: every call fails fast, like airplane mode.
/// * [failureRate]: chance an online call still fails (weak signal).
/// * [latency]: how long a call takes.
///
/// It remembers which ids it has received, so you can see that retries
/// never create duplicates.
class FakeVisitApi implements VisitApi {
  FakeVisitApi({
    this.online = true,
    this.failureRate = 0.3,
    this.latency = const Duration(milliseconds: 600),
    Random? random,
  }) : _random = random ?? Random();

  bool online;
  double failureRate;
  Duration latency;
  final Random _random;

  final Set<String> received = {};
  int calls = 0;

  @override
  Future<void> upload(Visit visit) async {
    calls++;
    if (!online) {
      throw SyncException('No connection');
    }
    await Future<void>.delayed(latency);
    if (_random.nextDouble() < failureRate) {
      throw SyncException('Request timed out');
    }
    received.add(visit.id); // a Set: re-sending the same id is a no-op
  }
}

/// A real HTTP implementation, for when there is a backend.
/// POSTs JSON to [endpoint] with an `Idempotency-Key` header.
class HttpVisitApi implements VisitApi {
  HttpVisitApi(
    this.endpoint, {
    http.Client? client,
    this.timeout = const Duration(seconds: 15),
  }) : _client = client ?? http.Client();

  final Uri endpoint;
  final Duration timeout;
  final http.Client _client;

  @override
  Future<void> upload(Visit visit) async {
    final http.Response res;
    try {
      res = await _client
          .post(
            endpoint,
            headers: {
              'Content-Type': 'application/json',
              'Idempotency-Key': visit.id,
            },
            body: jsonEncode(visit.toPayload()),
          )
          .timeout(timeout);
    } on TimeoutException {
      throw SyncException('Request timed out');
    } catch (e) {
      throw SyncException('Network error: $e');
    }
    if (res.statusCode >= 200 && res.statusCode < 300) return;
    // 409 = server already has this id: treat as success.
    if (res.statusCode == 409) return;
    // 4xx other than 408/429 means the request itself is bad.
    final retryable =
        res.statusCode >= 500 || res.statusCode == 408 || res.statusCode == 429;
    throw SyncException(
      'Server returned ${res.statusCode}',
      retryable: retryable,
    );
  }
}
