int _int(Object? value) => (value as num?)?.toInt() ?? 0;
String _text(Object? value) => (value ?? '').toString();
List<Map<String, dynamic>> _maps(Object? value) => (value as List? ?? const []).whereType<Map<String, dynamic>>().toList();

class HrTotals {
  HrTotals(Map<String, dynamic> json)
      : applications = _int(json['applications']), candidates = _int(json['candidates']), completed = _int(json['completed']),
        pending = _int(json['pending']), selected = _int(json['selected']), rejected = _int(json['rejected']), backup = _int(json['backup']),
        screeners = _int(json['screeners']), completionRate = (json['completionRate'] as num?)?.toDouble();

  final int applications, candidates, completed, pending, selected, rejected, backup, screeners;
  final double? completionRate;

  String get rate => completionRate == null ? '—' : '${completionRate!.toStringAsFixed(1).replaceFirst('.0', '')}%';
}

/// A person in Teable. [id] tells people apart; two can have the same name.
class HrScreener {
  HrScreener(Map<String, dynamic> json)
      : id = _text(json['id']), name = _text(json['name']), email = _text(json['email']), totals = HrTotals(json), screenedByThem = _int(json['screenedByThem']);
  const HrScreener.unassigned(this.totals) : id = 'unassigned', name = 'Not assigned', email = '', screenedByThem = 0;

  final String id, name, email;

  /// Applications assigned to them.
  final HrTotals totals;

  /// Decisions Teable recorded as made by them, assigned to them or not.
  final int screenedByThem;
}

typedef HrDay = ({String date, int selected, int rejected, int backup});
typedef HrOptions = ({List<String> colleges, List<String> roles});

HrOptions _options(Object? value) {
  final json = value as Map? ?? const {};
  return (colleges: [...(json['colleges'] as List? ?? const []).cast<String>()], roles: [...(json['roles'] as List? ?? const []).cast<String>()]);
}

class HrOverview {
  HrOverview(Map<String, dynamic> json)
      : totals = HrTotals(json['totals'] as Map<String, dynamic>), assigned = HrTotals(json['assigned'] as Map<String, dynamic>),
        unassigned = HrTotals(json['unassigned'] as Map<String, dynamic>), screeners = _maps(json['screeners']).map(HrScreener.new).toList(),
        activity = [for (final d in _maps(json['activity'])) (date: _text(d['date']), selected: _int(d['selected']), rejected: _int(d['rejected']), backup: _int(d['backup']))],
        decisions = _int((json['recorded'] as Map)['decisions']), withScreener = _int((json['recorded'] as Map)['screener']), withDate = _int((json['recorded'] as Map)['date']),
        options = _options(json['options']), checkedAt = _text(json['checkedAt']);

  final HrTotals totals, assigned, unassigned;
  final List<HrScreener> screeners;
  final List<HrDay> activity;
  final int decisions, withScreener, withDate;
  final HrOptions options;
  final String checkedAt;
}

class HrApplication {
  HrApplication(this._json);
  final Map<String, dynamic> _json;

  /// What Teable holds, or "Not recorded".
  String field(String key) {
    final value = _text(_json[key]).trim();
    return value.isEmpty ? missing : value;
  }

  String get id => _text(_json['id']);
  String get decision => _text(_json['decision']);
  String get assigned => _maps(_json['assigned']).map((p) => _text(p['name'])).join(', ').ifEmpty('Not assigned');
  String get screener => _text((_json['screener'] as Map?)?['name']).ifEmpty(missing);

  static const missing = 'Not recorded';
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

class HrApplicationPage {
  HrApplicationPage(Map<String, dynamic> json)
      : items = _maps(json['items']).map(HrApplication.new).toList(), total = _int(json['total']), nextOffset = (json['nextOffset'] as num?)?.toInt(),
        totals = HrTotals(json['totals'] as Map<String, dynamic>), options = _options(json['options']), checkedAt = _text(json['checkedAt']);

  final List<HrApplication> items;
  final int total;
  final int? nextOffset;
  final HrTotals totals;
  final HrOptions options;
  final String checkedAt;
}

/// What to count. Dates are calendar days in India, yyyy-mm-dd.
class HrFilter {
  const HrFilter({this.from = '', this.to = '', this.dateBy = 'applied', this.college = '', this.role = '', this.decision = '', this.state = ''});
  final String from, to, dateBy, college, role, decision, state;

  HrFilter copyWith({String? from, String? to, String? dateBy, String? college, String? role, String? decision, String? state}) => HrFilter(
      from: from ?? this.from, to: to ?? this.to, dateBy: dateBy ?? this.dateBy, college: college ?? this.college,
      role: role ?? this.role, decision: decision ?? this.decision, state: state ?? this.state);

  Map<String, String> get query => {
        for (final MapEntry(:key, :value) in {'from': from, 'to': to, 'college': college, 'role': role, 'decision': decision, 'state': state}.entries)
          if (value.isNotEmpty) key: value,
        if (from.isNotEmpty || to.isNotEmpty) 'dateBy': dateBy,
      };
  bool get isEmpty => query.isEmpty;
}
