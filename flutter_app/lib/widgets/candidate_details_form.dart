import 'package:material_ui/material_ui.dart';

import '../core/theme/voltare_theme.dart';
import '../models/voltare_models.dart';

/// The answers behind [CandidateDetailsFields].
class CandidateDetailsController {
  static const degrees = [
    'B.E', 'B.Tech', 'B.Sc', 'B.Com', 'BBA', 'BCA', 'BA', //
    'M.E', 'M.Tech', 'M.Sc', 'M.Com', 'MBA', 'MCA',
  ];
  static const other = 'Other';

  final name = TextEditingController();
  final phone = TextEditingController();
  final college = TextEditingController();
  final department = TextEditingController();
  final registration = TextEditingController();
  final linkedin = TextEditingController();
  final otherDegree = TextEditingController();
  String? degree;
  int? graduationYear;

  static String _plain(String value) =>
      value.toUpperCase().replaceAll(RegExp('[^A-Z]'), '');

  /// Fills what is still empty, so nothing already typed is replaced.
  void fill(Map<String, dynamic> saved) {
    void text(TextEditingController field, String key) {
      final value = '${saved[key] ?? ''}'.trim();
      if (field.text.trim().isEmpty && value.isNotEmpty) field.text = value;
    }

    text(name, 'fullName');
    text(phone, 'phone');
    text(college, 'collegeName');
    text(department, 'department');
    text(registration, 'registrationNumber');
    text(linkedin, 'linkedinUrl');
    final savedDegree = '${saved['degree'] ?? ''}'.trim();
    if (degree == null && savedDegree.isNotEmpty) {
      final known = degrees.where((d) => _plain(d) == _plain(savedDegree));
      degree = known.isEmpty ? other : known.first;
      if (known.isEmpty) otherDegree.text = savedDegree;
    }
    final year = int.tryParse('${saved['graduationYear'] ?? ''}');
    if (year != null && years.contains(year)) graduationYear ??= year;
  }

  static List<int> get years {
    final now = DateTime.now().year;
    return [for (var year = now + 6; year >= now - 12; year--) year];
  }

  CandidateDetails get value => CandidateDetails(
        fullName: name.text.trim(),
        phone: phone.text.trim(),
        collegeName: college.text.trim(),
        degree: degree == other ? otherDegree.text.trim() : degree ?? '',
        department: department.text.trim(),
        graduationYear: graduationYear ?? 0,
        registrationNumber: registration.text.trim(),
        linkedinUrl: linkedin.text.trim(),
      );

  void dispose() {
    for (final field in [
      name, phone, college, department, registration, linkedin, otherDegree, //
    ]) {
      field.dispose();
    }
  }
}

InputDecoration candidateFieldDecoration(String label, IconData icon, {String? helper}) =>
    InputDecoration(
      labelText: label,
      helperText: helper,
      helperMaxLines: 2,
      errorMaxLines: 2,
      prefixIcon: Icon(icon, size: 18, color: VoltareColors.maroon),
      fillColor: Colors.white,
    );

/// Every answer the candidate ID needs. Put it inside a [Form]: the same
/// questions are required for an email sign-up and after Google.
class CandidateDetailsFields extends StatefulWidget {
  const CandidateDetailsFields({
    super.key,
    required this.controller,
    this.enabled = true,
    this.afterName = const [],
  });

  final CandidateDetailsController controller;
  final bool enabled;

  /// Shown between the name and the phone number.
  final List<Widget> afterName;

  @override
  State<CandidateDetailsFields> createState() => _CandidateDetailsFieldsState();
}

class _CandidateDetailsFieldsState extends State<CandidateDetailsFields> {
  static const _gap = SizedBox(height: 12);

  Widget _text(
    TextEditingController field,
    String label,
    IconData icon, {
    String? Function(String value)? check,
    String? helper,
    TextInputType? keyboard,
    TextCapitalization capitals = TextCapitalization.none,
    int max = 120,
  }) =>
      TextFormField(
        controller: field,
        enabled: widget.enabled,
        keyboardType: keyboard,
        textCapitalization: capitals,
        textInputAction: TextInputAction.next,
        maxLength: max,
        buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        decoration: candidateFieldDecoration(label, icon, helper: helper),
        validator: (value) => check?.call((value ?? '').trim()),
      );

  String? Function(String) _needed(String what) =>
      (value) => value.length < 2 ? 'Enter your $what.' : null;

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _text(c.name, 'Full name', Icons.person_rounded,
            check: _needed('full name'), capitals: TextCapitalization.words),
        _gap,
        ...widget.afterName,
        _text(c.phone, 'Phone number', Icons.phone_rounded,
            keyboard: TextInputType.phone, max: 20, check: (value) {
          final digits = value.replaceAll(RegExp(r'\D'), '');
          return RegExp(r'^\+?[0-9 ()-]+$').hasMatch(value) &&
                  digits.length >= 10 &&
                  digits.length <= 15
              ? null
              : 'Enter a valid phone number.';
        }),
        const _GroupLabel('Your college'),
        _text(c.college, 'College name', Icons.account_balance_rounded,
            check: _needed('college name'), max: 180, capitals: TextCapitalization.words),
        _gap,
        _text(
          c.registration,
          'College registration number',
          Icons.badge_outlined,
          helper: 'Your full roll or register number. Its last four characters end your candidate ID.',
          capitals: TextCapitalization.characters,
          max: 80,
          check: (value) =>
              value.replaceAll(RegExp('[^A-Za-z0-9]'), '').length >= 4 &&
                      value.contains(RegExp(r'\d'))
                  ? null
                  : 'Enter your full college registration number.',
        ),
        _gap,
        DropdownButtonFormField<String>(
          initialValue: c.degree,
          isExpanded: true,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          decoration: candidateFieldDecoration('Degree', Icons.school_rounded),
          items: [
            for (final degree in [
              ...CandidateDetailsController.degrees,
              CandidateDetailsController.other,
            ])
              DropdownMenuItem(value: degree, child: Text(degree)),
          ],
          onChanged: widget.enabled ? (value) => setState(() => c.degree = value) : null,
          validator: (value) => value == null ? 'Choose your degree.' : null,
        ),
        if (c.degree == CandidateDetailsController.other) ...[
          _gap,
          _text(c.otherDegree, 'Your degree', Icons.edit_rounded,
              check: _needed('degree'), max: 60),
        ],
        _gap,
        _text(c.department, 'Department', Icons.category_outlined,
            helper: 'For example CSE, ECE or Mechanical',
            check: _needed('department'), max: 80),
        _gap,
        DropdownButtonFormField<int>(
          initialValue: c.graduationYear,
          isExpanded: true,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          decoration: candidateFieldDecoration('Graduation year', Icons.event_rounded),
          items: [
            for (final year in CandidateDetailsController.years)
              DropdownMenuItem(value: year, child: Text('$year')),
          ],
          onChanged: widget.enabled ? (value) => setState(() => c.graduationYear = value) : null,
          validator: (value) => value == null ? 'Choose your graduation year.' : null,
        ),
        _gap,
        _text(c.linkedin, 'LinkedIn profile (optional)', Icons.link_rounded,
            keyboard: TextInputType.url, max: 300),
      ],
    );
  }
}

class _GroupLabel extends StatelessWidget {
  const _GroupLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 18, 2, 10),
        child: Text(
          text,
          style: VoltareTheme.bodySans(
            fontSize: 13,
            fontWeight: FontWeight.w800,
            color: VoltareColors.maroon,
          ),
        ),
      );
}
