import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import '../core/config/app_config.dart';
import 'secure_session_storage.dart';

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
        ) {
    _dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) async {
      try {
        if (_bearerToken != null && Firebase.apps.isNotEmpty) {
          final token = await FirebaseAuth.instance.currentUser?.getIdToken();
          if (token == null || _bearerToken == null) {
            options.headers.remove('Authorization');
          } else {
            options.headers['Authorization'] = 'Bearer $token';
          }
        }
        final sessionId = await SecureSessionStorage.instance.readSessionId();
        if (sessionId != null && sessionId.isNotEmpty) {
          options.headers['X-Voltare-Session-Id'] = sessionId;
        } else {
          options.headers.remove('X-Voltare-Session-Id');
        }
        handler.next(options);
      } catch (error) {
        handler.reject(DioException(requestOptions: options, error: error));
      }
    }));
  }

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
