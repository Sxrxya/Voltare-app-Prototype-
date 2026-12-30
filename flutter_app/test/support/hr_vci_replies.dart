import 'package:dio/dio.dart';

import 'fake_api.dart';

Map<String, Object?> totals(int applications, int selected, int rejected, int backup, {int? candidates, int screeners = 0}) {
  final completed = selected + rejected + backup;
  return {'applications': applications, 'candidates': candidates ?? applications, 'completed': completed, 'pending': applications - completed, 'selected': selected,
    'rejected': rejected, 'backup': backup, 'completionRate': applications == 0 ? null : (completed * 1000 / applications).round() / 10, 'screeners': screeners};
}

const _options = {'colleges': ['Hill College', 'Sathyabama Institute of Science and Technology'], 'roles': ['Data Analyst', 'HR Intern']};
final _overview = {
  'totals': totals(5367, 475, 2244, 382, candidates: 2878, screeners: 3), 'assigned': totals(4609, 462, 2236, 380, candidates: 2276), 'unassigned': totals(758, 13, 8, 2, candidates: 602),
  'screeners': [
    {'id': 'usr1', 'name': 'Asha Rao', 'email': 'asha@voltare.in', ...totals(1102, 120, 600, 90, candidates: 540), 'screenedByThem': 402},
    {'id': 'usr2', 'name': 'Ravi Kumar', 'email': 'ravi@voltare.in', ...totals(640, 60, 300, 20, candidates: 300), 'screenedByThem': 0},
    {'id': 'usr3', 'name': 'Asha Rao', 'email': 'asha.two@voltare.in', ...totals(210, 10, 90, 15, candidates: 190), 'screenedByThem': 30},
  ],
  'activity': [for (var d = 22; d <= 30; d++) {'date': '2026-12-$d', 'selected': d % 5 + 2, 'rejected': d * 2 - 30, 'backup': d % 3}],
  'recorded': {'decisions': 3101, 'screener': 433, 'date': 433}, 'rounds': <String, Object?>{}, 'options': _options, 'checkedAt': '2026-12-30T08:00:00.000Z',
};

Map<String, Object?> application(int n, String decision, {String remark = ''}) => {
      'id': 'rec$n', 'number': 5000 + n, 'candidateId': 'c$n', 'candidate': 'Candidate $n', 'uniqueId': '2026-SIST-B1-BTK-IT-10$n', 'college': 'Sathyabama Institute of Science and Technology',
      'role': 'Data Analyst', 'assigned': [{'id': 'usr1', 'name': 'Asha Rao', 'email': 'asha@voltare.in'}],
      'screener': n == 1 ? {'id': 'usr2', 'name': 'Ravi Kumar', 'email': 'ravi@voltare.in'} : null, 'applied': '2026-11-10', 'screened': n == 1 ? '2026-12-23' : '',
      'decision': decision, 'stage': 'Screening', 'round1': '', 'round2': '', 'backupRole': '', 'override': '', 'remarks': '', 'applicationRemark': remark,
    };

Map<String, Object?> vciReport(String id, String status, {String name = '', String reason = '', List<String> problems = const [], bool ticked = false, List<Object?> suggestions = const []}) => {
      'id': id, 'status': status, 'uniqueId': '2026-SIST-B1-BTK-IT-7001', 'name': name, 'college': 'Hill College', 'email': name.isEmpty ? '' : 'person@example.com', 'candidateEmail': 'person@example.com',
      'createdAt': '2026-10-02T00:00:00.000Z', 'overall': 65.75, 'final': 69.45, 'reportStatus': 'Generated', 'ticked': ticked, 'reason': reason, 'problems': problems,
      'suggestions': suggestions, 'suggestionCount': suggestions.length, 'releasedAt': status == 'released' ? '2026-12-01T00:00:00.000Z' : null, 'withdrawnAt': null,
    };

/// Null when the request is for something else.
FakeReply? hrVciReply(RequestOptions r) {
  final q = r.queryParameters;
  final Object? body = switch (r.path) {
    '/api/admin/hr/overview' => _overview,
    '/api/admin/hr/applications' => {
        'person': null, 'totals': totals(1102, 120, 600, 90, candidates: 540), 'total': 1102, 'nextOffset': (q['offset'] as int) + 25, 'options': _options, 'checkedAt': '2026-12-30T08:00:00.000Z',
        'items': [application(1, 'selected'), application(2, 'rejected', remark: 'Needs more practice'), application(3, 'backup'), application(4, 'pending')],
      },
    '/api/admin/vci/reports' => {
        'counts': {'pending': 1101, 'released': 2, 'identity': 1103, 'incomplete': 6, 'withdrawn': 0}, 'reasons': q['status'] == 'identity' ? {'NO_CANDIDATE': 1057, 'NO_EMAIL': 35} : <String, int>{},
        'suggested': 317, 'ticked': 1, 'total': 60, 'nextOffset': (q['offset'] as int) + 25, 'checkedAt': '2026-12-30T08:00:00.000Z',
        'items': q['status'] == 'identity'
            ? [vciReport('recV2', 'identity', reason: 'NO_CANDIDATE', problems: ['No candidate in the Master Candidate table has this Unique ID.'],
                suggestions: [{'name': 'Meera S', 'uniqueId': '2026-SIST-B2-BTK-IT-7001', 'email': 'meera@example.com', 'college': 'Hill College', 'differs': 'cycle'}])]
            : [vciReport('recV1', q['status'] as String, name: 'Person One', ticked: true), vciReport('recV3', q['status'] as String, name: 'Person Two')],
      },
    '/api/admin/vci/reports/check' => {'ticked': 1, 'released': 1, 'withdrawn': 0, 'waiting': 2, 'emails': 3},
    '/api/admin/vci/reports/recV1' => {...vciReport('recV1', 'pending', name: 'Person One'), 'warnings': '', 'report': {
        'scores': {'Professionalism': 7, 'Communication': 6.5, 'Reasoning': 7.25, 'Aptitude': 6, 'Leadership': 5.5, 'Skills': 8, 'Academic': 7, 'Projects': 6, 'Experience': 5, 'Role Fit': 7.5},
        'assessment': 30, 'aggregate': 69.75, 'composite': 67, 'final': 69.45}},
    _ => null,
  };
  return body == null ? null : (200, body);
}
