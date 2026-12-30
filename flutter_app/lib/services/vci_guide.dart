import 'vci_pdf.dart';

/// One scoring band: every score from [from] up to the next band.
typedef VciBand = ({double from, String name, String range, String? note});

/// What a competency means and how its score is read, for candidates. Adapted
/// from pages 3 and 4 of the Voltare report. The screening thresholds and the
/// notes for recruiters on those pages are internal and are left out.
class VciGuide {
  const VciGuide(this.definition, this.assessed, this.bands, {this.weighted = false});

  final String definition;
  final List<String> assessed;
  final List<VciBand> bands;

  /// Profile competencies also count twice their score, out of 20.
  final bool weighted;

  /// A decimal belongs to the band whose lower limit it has reached: 7.95 is
  /// Proficient, not Excellent.
  VciBand? bandFor(num? score) => score == null || score < 0 || score > 10
      ? null
      : bands.firstWhere((band) => score >= band.from);
}

List<VciBand> _behaviour([List<String>? notes]) => [
      for (final (i, band) in const [(8.0, 'Excellent', '8–10'), (6.0, 'Proficient', '6–7.9'), (4.0, 'Developing', '4–5.9'), (0.0, 'Weak', '0–3.9')].indexed)
        (from: band.$1, name: band.$2, range: band.$3, note: notes?[i]),
    ];

List<VciBand> _profile(List<String> names, List<String> notes, [List<double> from = const [9, 6, 3, 0]]) => [
      for (var i = 0; i < 4; i++)
        (from: from[i], name: names[i], note: notes[i],
          range: '${vciNumber(from[i])}–${i == 0 ? '10' : '${from[i - 1].toInt() - 1}.9'}'),
    ];

final Map<String, VciGuide> vciGuides = {
  // The reference report has no usable notes for the bands of this one and of
  // Leadership: the text printed there describes other competencies.
  'Professionalism': VciGuide(
    'Conduct, preparedness, accountability and workplace etiquette shown during screening and the interview.',
    const ['Conduct', 'Preparedness', 'Accountability', 'Workplace etiquette'],
    _behaviour(),
  ),
  'Communication': VciGuide(
    'Clarity of expression, structured thinking, and your ability to explain ideas to someone who is not an expert.',
    const ['Clear expression', 'Structured thinking', 'Explaining ideas simply'],
    _behaviour(const ['Clear, confident and well organised', 'Understandable and mostly organised', 'Needs prompting for clarity', 'Difficult to follow']),
  ),
  'Reasoning': VciGuide(
    'Logical and analytical thinking, and how you approach unfamiliar or unclear problems.',
    const ['Logical thinking', 'Analytical thinking', 'Approach to unfamiliar problems'],
    _behaviour(const ['Sharp, structured problem-solving', 'Sound logic that reaches the answer', 'Reasoning steps are not yet consistent', 'Finds it hard to reach conclusions']),
  ),
  'Aptitude': VciGuide(
    'General cognitive aptitude and speed of learning seen in the assessment and the screening conversation.',
    const ['General aptitude', 'Speed of learning'],
    _behaviour(const ['Grasps new concepts quickly', 'Learns at the expected pace', 'Slower to pick up new ideas', 'Finds learning new ideas difficult']),
  ),
  'Leadership': VciGuide(
    'Initiative, ownership, and the ability to guide, influence and take responsibility for outcomes.',
    const ['Initiative', 'Ownership', 'Guiding and influencing others', 'Responsibility for outcomes'],
    _behaviour(),
  ),
  'Skills': VciGuide(
    'Depth of domain knowledge, technical proficiency and problem-solving ability assessed during screening.',
    const ['Domain knowledge', 'Technical proficiency', 'Problem-solving'],
    _profile(const ['Exceptional', 'Proficient', 'Developing', 'Insufficient'],
        const ['Goes beyond the technical level needed', 'Meets the requirements comfortably', 'Partial match; more practice would help', 'Not yet at the technical level needed']),
    weighted: true,
  ),
  'Role Fit': VciGuide(
    'How well your background, career path and interests align with the requirements of the role.',
    const ['Background', 'Career path', 'Interests', 'Role requirements'],
    _profile(const ['Exceptional', 'Strong', 'Partial', 'Weak'],
        const ['Very close fit with your stated interests', 'Good fit with minor gaps', 'Moderate fit', 'Little alignment with the role requirements']),
    weighted: true,
  ),
  'Academic': VciGuide(
    'Your academic record as a whole, including CGPA, SSLC and HSC scores, compared with an institutional benchmark.',
    const ['CGPA', 'SSLC score', 'HSC score'],
    _profile(const ['Outstanding', 'Good', 'Average', 'Below Par'],
        const ['CGPA of 8.5 or more', 'CGPA 7.0–8.4', 'CGPA 6.0–6.9', 'CGPA below 6.0'], const [9, 7, 5, 0]),
    weighted: true,
  ),
  'Projects': VciGuide(
    'Quality, complexity and relevance of your academic or personal projects, with credit for owning a project from start to finish.',
    const ['Quality', 'Complexity', 'Relevance', 'End-to-end ownership'],
    _profile(const ['Impressive', 'Good', 'Basic', 'Minimal'],
        const ['Several strong projects with impact', 'Solid projects with clear outputs', 'Mostly coursework, with limited depth', 'Few projects so far']),
    weighted: true,
  ),
  'Experience': VciGuide(
    'Relevance and duration of your internships or industry experience. Full-time work in a matching field scores higher.',
    const ['Relevance to the field', 'Duration', 'Internship or industry work'],
    _profile(const ['Extensive', 'Good', 'Limited', 'None'],
        const ['6 or more months of relevant experience', '2–5 months of relevant internship', 'Short or loosely related experience', 'No significant industry exposure yet']),
    weighted: true,
  ),
};

/// "Understanding Your VCI Report": page 5, in words for the candidate.
const vciMethodology = [
  ('Three scores, three questions',
      'Aggregate Score (out of 100): how you did overall. It adds your five behavioural competencies (out of 50) and your assessment test, scaled to 50.\n\n'
          'Final Score (out of 100): the Voltare framework score. It adds your assessment test (out of 40) and 60% of your ten competency scores together (out of 100).\n\n'
          'Weighted Composite Score (out of 100): your profile for a role. Each of the five profile competencies counts for 20.\n\n'
          'They measure different things, so they are normally not the same number.'),
  ('Candidate-level evaluation',
      'The first part of your report brings together your recorded evaluations as one overall competency profile.'),
  ('Application-level assessment',
      'The second part describes your performance for a particular role or application, with weighted scores and interview rounds. Doing well overall does not mean every role is a match.'),
  ('How scores are given',
      'Each of the ten competencies is scored out of 10. Tap the information button beside a competency to see what it measures and how to read your score.'),
  ('Human review',
      'Scores are calculated and added up automatically, but they support people\'s judgement. They do not replace it.'),
  ('Reading your report',
      'Use your scores as a guide to your strengths and to what you can practise next. How many evaluations you have, and how recent and complete they are, affects how much a score can tell you.'),
  ('Data accuracy',
      'Your report depends on the information recorded about you. If a detail is wrong or missing, tell the Voltare team so that it can be checked.'),
  ('Report validity',
      'Your report reflects what was known when it was made. Later evaluations or corrections can change it.'),
  ('Confidentiality',
      'Your report contains personal information. Voltare limits access to people who need it for recruitment. Think about who you share your copy with.'),
  ('No guarantee of employment',
      'Scores and results in this report are not a job offer and do not promise one.'),
];
