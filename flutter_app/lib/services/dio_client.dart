import 'package:flutter/foundation.dart';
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
            // Allow slower mobile networks time to establish the HTTPS connection.
            connectTimeout: const Duration(seconds: 30),
            sendTimeout: const Duration(seconds: 75),
            receiveTimeout: const Duration(seconds: 75),
            headers: const {'Content-Type': 'application/json'},
          ),
        ) {
    _dio.interceptors
        .add(InterceptorsWrapper(onRequest: (options, handler) async {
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
    }, onError: (error, handler) {
      if (error.requestOptions.extra[_inlineErrors] == true) {
        handler.next(error);
        return;
      }
      final statusCode = error.response?.statusCode;
      if (statusCode == 404) {
        requestError.value = 'The page or resource could not be found.';
      } else if (statusCode != null && statusCode >= 500) {
        requestError.value =
            'The service is temporarily unavailable. Please try again.';
      } else if (error.type == DioExceptionType.connectionError ||
          error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.receiveTimeout) {
        requestError.value =
            'There is no connection to the service. Check your internet and try again.';
      }
      handler.next(error);
    }));
  }

  static const _inlineErrors = 'voltareInlineErrors';

  /// Options for requests whose screen shows its own error and Retry. Without
  /// them a failure sets [requestError], which replaces the whole app and
  /// discards the state of the screen underneath.
  static Options inlineErrors({Duration? receiveTimeout}) => Options(
        extra: const {_inlineErrors: true},
        receiveTimeout: receiveTimeout,
      );

  final Dio _dio;
  String? _bearerToken;
  final ValueNotifier<String?> requestError = ValueNotifier(null);

  Dio get raw => _dio;

  Future<bool> checkConnection() async {
    try {
      await _dio.get<void>('/health');
      return true;
    } on DioException {
      return false;
    }
  }

  void clearRequestError() {
    requestError.value = null;
  }

  void dispose() {
    requestError.dispose();
    _dio.close();
  }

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
