import 'dart:typed_data';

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
      queryParameters: const {'limit': 200},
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

  /// Read every minute, so a failure must not replace the open page.
  Future<AdminQueue> loadQueue() async {
    final response = await _dioClient.raw.get<Map<String, dynamic>>(
      '/api/admin/action-queue',
      options: VoltareDioClient.inlineErrors(),
    );
    return AdminQueue.fromJson(response.data ?? const {});
  }

  Future<List<Map<String, dynamic>>> loadOfficers(String collegeUid) async {
    final response = await _dioClient.raw.get<Map<String, dynamic>>(
      '/api/admin/colleges/${Uri.encodeComponent(collegeUid)}/officers',
      options: VoltareDioClient.inlineErrors(),
    );
    return (response.data?['items'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();
  }

  Future<void> approveOfficer(String collegeUid, String officerUid) async {
    await _dioClient.raw.put<Map<String, dynamic>>(
      '/api/admin/colleges/${Uri.encodeComponent(collegeUid)}/officers',
      data: {'officer': officerUid},
    );
  }

  Future<Uint8List> exportUsers({
    required String role,
    String query = '',
    String? status,
  }) async {
    final response = await _dioClient.raw.get<List<int>>(
      '/api/admin/users/export',
      queryParameters: {
        'role': role,
        if (query.trim().isNotEmpty) 'query': query.trim(),
        if (status != null) 'status': status,
      },
      options: VoltareDioClient.inlineErrors()
        ..responseType = ResponseType.bytes,
    );
    return Uint8List.fromList(response.data ?? const []);
  }

  String _accountType(String uid) =>
      '/api/admin/users/${Uri.encodeComponent(uid)}/account-type';

  Future<Map<String, dynamic>> previewAccountType(String uid, String to) async {
    final response = await _dioClient.raw.get<Map<String, dynamic>>(
      _accountType(uid),
      queryParameters: {'to': to},
      options: VoltareDioClient.inlineErrors(),
    );
    return response.data ?? const {};
  }

  Future<void> changeAccountType(
    String uid, {
    required String to,
    required String reason,
    String? institutionName,
    bool confirmApplications = false,
  }) async {
    await _dioClient.raw.post<Map<String, dynamic>>(
      _accountType(uid),
      data: {
        'to': to,
        'reason': reason,
        if (institutionName != null) 'institutionName': institutionName,
        if (confirmApplications) 'confirmApplications': true,
      },
      options: VoltareDioClient.inlineErrors(),
    );
  }

  Future<void> dismissAccountTypeRequest(String uid) async {
    await _dioClient.raw.delete<void>(
      '/api/admin/account-type-requests/${Uri.encodeComponent(uid)}',
      options: VoltareDioClient.inlineErrors(),
    );
  }

  String _deletion(String uid) =>
      '/api/admin/account-deletions/${Uri.encodeComponent(uid)}';

  Future<AdminDeletions> loadDeletions({String email = ''}) async {
    final response = await _dioClient.raw.get<Map<String, dynamic>>(
      '/api/admin/account-deletions',
      queryParameters: {if (email.trim().isNotEmpty) 'email': email.trim()},
      options: VoltareDioClient.inlineErrors(),
    );
    return AdminDeletions.fromJson(response.data ?? const {});
  }

  Future<AdminDeletion> loadDeletion(String uid) async {
    final response = await _dioClient.raw.get<Map<String, dynamic>>(
      _deletion(uid),
      options: VoltareDioClient.inlineErrors(),
    );
    return AdminDeletion.fromJson(response.data ?? const {});
  }

  /// [step] is `erase`, `hold`, `withdraw` or `complete`.
  Future<void> deletionStep(
    String uid,
    String step,
    Map<String, Object?> data,
  ) async {
    await _dioClient.raw.post<Map<String, dynamic>>(
      '${_deletion(uid)}/$step',
      data: data,
      options: VoltareDioClient.inlineErrors(),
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
