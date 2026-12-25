import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:voltare_app/services/dio_client.dart';

typedef FakeReply = (int, Object?);

/// Answers requests from memory and records them; nothing leaves the test.
class FakeApi implements HttpClientAdapter {
  FakeApi(this.reply);
  FakeReply Function(RequestOptions request) reply;
  final calls = <RequestOptions>[];

  Iterable<RequestOptions> sent(String method, String path) =>
      calls.where((c) => c.method == method && c.path == path);

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? body, Future<void>? cancel) async {
    calls.add(options);
    final (status, data) = reply(options);
    return ResponseBody.fromString(jsonEncode(data), status, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }

  @override
  void close({bool force = false}) {}

  VoltareDioClient client() {
    final client = VoltareDioClient();
    client.raw
      ..interceptors.clear()
      ..httpClientAdapter = this;
    return client;
  }
}
