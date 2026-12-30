import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../models/admin_models.dart';
import '../models/administrator.dart';
import '../models/hr_analytics.dart';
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

  Future<Map<String, dynamic>> _read(String path, [Map<String, Object?> query = const {}]) async =>
      (await _dioClient.raw.get<Map<String, dynamic>>(path, queryParameters: query)).data!;

  Future<HrOverview> loadHrOverview(HrFilter filter, {bool refresh = false}) async =>
      HrOverview(await _read('/api/admin/hr/overview', {...filter.query, if (refresh) 'refresh': 'true'}));

  Future<HrApplicationPage> loadHrApplications(String screener, HrFilter filter, {bool screened = false, String query = '',
          String sort = 'number', bool ascending = false, int offset = 0, bool refresh = false}) async =>
      HrApplicationPage(await _read('/api/admin/hr/applications', {
        ...filter.query, 'screener': screener, 'work': screened ? 'screened' : 'assigned', 'sort': sort, 'order': ascending ? 'asc' : 'desc',
        'offset': offset, if (query.isNotEmpty) 'query': query, if (refresh) 'refresh': 'true',
      }));

  Future<Map<String, dynamic>> loadVciReports({required String status, String reason = '', bool suggested = false, String query = '',
          int offset = 0, bool refresh = false}) =>
      _read('/api/admin/vci/reports', {'status': status, 'offset': offset, if (reason.isNotEmpty) 'reason': reason, if (suggested) 'suggested': 'true',
        if (query.isNotEmpty) 'query': query, if (refresh) 'refresh': 'true'});

  Future<Map<String, dynamic>> loadVciReport(String id) => _read('/api/admin/vci/reports/${Uri.encodeComponent(id)}');

  Future<Map<String, dynamic>> checkVciReports() async =>
      (await _dioClient.raw.post<Map<String, dynamic>>('/api/admin/vci/reports/check')).data!;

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

  static const _administrators = '/api/admin/administrators';

  Future<AdministratorList> loadAdministrators() async {
    final data = (await _dioClient.raw.get<Map<String, dynamic>>(
          _administrators,
          options: VoltareDioClient.inlineErrors(),
        ))
            .data ??
        const {};
    List<Map<String, dynamic>> rows(String key) =>
        (data[key] as List? ?? const []).whereType<Map<String, dynamic>>().toList();
    return (
      items: rows('items').map(Administrator.fromJson).toList(),
      modules: {for (final row in rows('modules')) '${row['key']}': '${row['label']}'},
    );
  }

  Future<void> createAdministrator(Map<String, Object?> details) =>
      _dioClient.raw.post<void>(_administrators,
          data: details, options: VoltareDioClient.inlineErrors());

  Future<void> updateAdministrator(String uid, Map<String, Object?> details) =>
      _dioClient.raw.patch<void>('$_administrators/${Uri.encodeComponent(uid)}',
          data: details, options: VoltareDioClient.inlineErrors());

  Future<void> resetAdministratorPassword(String uid, String temporary) =>
      _dioClient.raw.post<void>(
          '$_administrators/${Uri.encodeComponent(uid)}/password',
          data: {'temporaryPassword': temporary},
          options: VoltareDioClient.inlineErrors());

  Future<void> setAdministratorStatus(String uid, {required bool active}) =>
      _dioClient.raw.patch<void>(
          '$_administrators/${Uri.encodeComponent(uid)}/status',
          data: {'status': active ? 'active' : 'inactive'},
          options: VoltareDioClient.inlineErrors());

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

/// The server's code for what went wrong, for example `REAUTH_REQUIRED`.
String adminApiCode(Object error) {
  final data = error is DioException ? error.response?.data : null;
  return data is Map ? '${data['error'] ?? ''}' : '';
}
