import 'package:dio/dio.dart';
import '../core/config/app_config.dart';

class VoltareDioClient {
  VoltareDioClient()
      : _dio = Dio(
          BaseOptions(
            baseUrl: AppConfig.hasBackendUrl
                ? AppConfig.apiBaseUrl.replaceAll(RegExp(r'/$'), '')
                : 'http://localhost:3000',
            connectTimeout: const Duration(seconds: 10),
            receiveTimeout: const Duration(seconds: 15),
            headers: const {'Content-Type': 'application/json'},
          ),
        );

  final Dio _dio;
  String? _bearerToken;

  Dio get raw => _dio;

  void setToken(String? token) {
    _bearerToken = token;
    if (token == null || token.isEmpty) {
      _dio.options.headers.remove('Authorization');
    } else {
      _dio.options.headers['Authorization'] = 'Bearer $token';
    }
  }

  String? get token => _bearerToken;
}
