import 'package:dio/dio.dart';

import '../core/config/app_config.dart';
import 'adapters/service_interfaces.dart';
import 'dio_client.dart';

class VoltareFcmTokenRegistrationClient implements FcmTokenRegistrationClient {
  VoltareFcmTokenRegistrationClient(this._dioClient);

  final VoltareDioClient _dioClient;

  @override
  Future<void> registerDeviceToken({
    required String token,
    required String platform,
  }) async {
    final trimmed = token.trim();
    if (AppConfig.demoMode || !AppConfig.hasBackendUrl || trimmed.isEmpty) {
      return;
    }
    await _dioClient.raw.put<Map<String, dynamic>>(
      '/api/device-tokens',
      data: {
        'token': trimmed,
        'platform': platform,
      },
    );
  }

  @override
  Future<void> removeDeviceToken({required String token}) async {
    final trimmed = token.trim();
    if (AppConfig.demoMode || !AppConfig.hasBackendUrl || trimmed.isEmpty) {
      return;
    }
    await _dioClient.raw.delete<void>(
      '/api/device-tokens',
      data: {'token': trimmed},
      options: Options(contentType: Headers.jsonContentType),
    );
  }
}
