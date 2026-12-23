import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'package:food_rescue_mobile/services/connectivity_service.dart';

/// Controllable connectivity used by outbox and offline UI tests.
class FakeConnectivityService implements ConnectivityService {
  FakeConnectivityService({bool online = true}) : _online = online;

  bool _online;
  final StreamController<bool> _controller =
      StreamController<bool>.broadcast(sync: true);

  bool get online => _online;

  @override
  Future<bool> hasConnection() async => _online;

  @override
  Stream<bool> get onConnectivityChanged => _controller.stream;

  void setOnline(bool online) {
    _online = online;
    if (!_controller.isClosed) {
      _controller.add(online);
    }
  }

  Future<void> dispose() => _controller.close();
}

/// Strip the `/api/v1` prefix from a request path for route matching.
String routeOf(http.Request request) {
  return request.url.path.replaceFirst('/api/v1', '');
}

http.Response jsonResponse(Object body, {int status = 200}) {
  return http.Response(
    jsonEncode(body),
    status,
    headers: {'content-type': 'application/json'},
  );
}

/// Standard error envelope used by the backend.
http.Response errorResponse({
  required int status,
  required String code,
  String message = 'Request failed',
  Object? data,
}) {
  return jsonResponse(
    {
      'status': status,
      'message': message,
      'data': data,
      'error': {
        'code': code,
        'description': message,
      },
    },
    status: status,
  );
}

/// Write a small fake image file that multipart uploads can read.
Future<String> writeFakeImage(Directory root, String name) async {
  final directory = Directory('${root.path}${Platform.pathSeparator}picked');
  await directory.create(recursive: true);
  final file = File('${directory.path}${Platform.pathSeparator}$name');
  await file.writeAsString('fake-image-bytes-$name');
  return file.path;
}
