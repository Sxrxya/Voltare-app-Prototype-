import 'package:dio/dio.dart';

import '../models/admin_models.dart';
import '../models/voltare_models.dart';
import 'dio_client.dart';

class AdminService {
  AdminService(this._dioClient);

  final VoltareDioClient _dioClient;

  Future<AdminOverview> loadOverview() async {
    final response =
        await _dioClient.raw.get<Map<String, dynamic>>('/api/admin/overview');
    final data = response.data;
    if (data == null) {
      throw AppSessionException('Admin overview response was empty.');
    }
    return AdminOverview.fromJson(data);
  }

  Future<List<AdminManagedUser>> loadUsers({
    required String role,
    String query = '',
    String? status,
  }) async {
    final response = await _dioClient.raw.get<Map<String, dynamic>>(
      '/api/admin/users',
      queryParameters: {
        'role': role,
        if (query.trim().isNotEmpty) 'query': query.trim(),
        if (status != null) 'status': status,
      },
    );
    return _parseUsers(response.data);
  }

  Future<List<AdminManagedUser>> loadColleges() async {
    final response = await _dioClient.raw.get<Map<String, dynamic>>(
      '/api/admin/colleges',
    );
    return _parseUsers(response.data);
  }

  Future<List<AdminActivity>> loadActivity() async {
    final response = await _dioClient.raw.get<Map<String, dynamic>>(
      '/api/admin/activity',
    );
    return (response.data?['items'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .map(AdminActivity.fromJson)
        .toList();
  }

  Future<List<JobRecord>> loadJobs() async {
    final response = await _dioClient.raw.get<Map<String, dynamic>>(
      '/api/jobs',
      queryParameters: const {'limit': 200},
    );
    return (response.data?['items'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .map(JobRecord.fromJson)
        .toList();
  }

  Future<void> setAccountStatus(String uid, String status) async {
    await _dioClient.raw.patch<Map<String, dynamic>>(
      '/api/admin/users/${Uri.encodeComponent(uid)}/status',
      data: {'status': status},
    );
  }

  Future<void> setCollegeApproval(String uid, String status,{String? reason}) async {
    await _dioClient.raw.patch<Map<String, dynamic>>(
      '/api/admin/colleges/${Uri.encodeComponent(uid)}/approval',
      data: {'status': status,if(reason!=null)'reason':reason},
    );
  }

  Future<void> deleteUser(String uid) async {
    await _dioClient.raw.delete<void>(
      '/api/admin/users/${Uri.encodeComponent(uid)}',
    );
  }

  List<AdminManagedUser> _parseUsers(Map<String, dynamic>? data) {
    return (data?['items'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .map(AdminManagedUser.fromJson)
        .toList();
  }
}

String adminApiError(Object error) {
  if (error is DioException) {
    final responseData = error.response?.data;
    if (responseData is Map<String, dynamic>) {
      final message = responseData['message'];
      if (message is String && message.isNotEmpty) return message;
    }
    if (error.response == null) {
      return 'Unable to reach the Voltare backend. Check the API URL and connection.';
    }
  }
  return error.toString();
}
