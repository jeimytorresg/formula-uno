import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../domain/models.dart';

/// No hay red (sin conexión, timeout, servidor inaccesible).
class NetworkFailure implements Exception {
  const NetworkFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

/// El servidor respondió, pero con un error o con un formato inesperado.
class ApiFailure implements Exception {
  const ApiFailure(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

/// Contrato que necesita la sincronización. Se abstrae para poder probar
/// la lógica sin red.
abstract class RaceApi {
  Future<List<BatchResult>> postBatch(List<Lap> laps);

  Future<LeaderboardResponse> fetchLeaderboard(
    String trackId, {
    String? updatedAfter,
  });
}

class HttpRaceApi implements RaceApi {
  HttpRaceApi(
    this.baseUrl,
    this._client, {
    this.timeout = const Duration(seconds: 10),
  });

  final String baseUrl;
  final http.Client _client;
  final Duration timeout;

  @override
  Future<List<BatchResult>> postBatch(List<Lap> laps) async {
    final response = await _send(
      () => _client.post(
        Uri.parse('$baseUrl/sync/batch'),
        headers: {'content-type': 'application/json'},
        body: jsonEncode({'laps': laps.map((l) => l.toApiJson()).toList()}),
      ),
    );
    final json = _decode(response);
    return (json['results'] as List<dynamic>)
        .map((r) => BatchResult.fromJson(r as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<LeaderboardResponse> fetchLeaderboard(
    String trackId, {
    String? updatedAfter,
  }) async {
    final uri = Uri.parse('$baseUrl/leaderboard').replace(
      queryParameters: {'track_id': trackId, 'updated_after': ?updatedAfter},
    );
    final response = await _send(() => _client.get(uri));
    return LeaderboardResponse.fromJson(_decode(response));
  }

  Future<http.Response> _send(Future<http.Response> Function() request) async {
    try {
      return await request().timeout(timeout);
    } on TimeoutException {
      throw const NetworkFailure('El servidor tardó demasiado en responder.');
    } on http.ClientException catch (e) {
      throw NetworkFailure(
        'No se pudo conectar con el servidor (${e.message}).',
      );
    }
  }

  Map<String, dynamic> _decode(http.Response response) {
    Map<String, dynamic>? body;
    try {
      body =
          jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    } on FormatException {
      body = null;
    } on TypeError {
      body = null;
    }
    if (response.statusCode != 200 || body == null) {
      final error = body?['error'];
      final message = error is Map ? error['message'] : null;
      throw ApiFailure(
        'Error del servidor (${response.statusCode})'
        '${message != null ? ': $message' : ''}',
        statusCode: response.statusCode,
      );
    }
    return body;
  }
}
