const { linkIds } = require('./recruitment');

// Teable column names, in the order an administrator reads them. Columns that
// are renamed or added later still appear, under "Other details".
const groups = [
  ['Candidate', ['Names', 'Email', 'Phone No', 'Unique ID', 'College name', 'College Name', 'Department']],
  ['Application', ['Application_ID', 'Backup Role', 'Applied Date', 'Stages', 'Resume', 'Resume Flag', 'Application Remark', 'Remarks On Candidate']],
  ['Screening', ['Assigned To Screen', 'Screening Decision', 'Screened By', 'Screened At',
    'Academic - Screening (Max 10)', 'Skills - Screening (Max 8)', 'Role Fit - Screening (Max 4)', 'Experience - Screening (Max 4)',
    'Projects - Screening (Max 3)', 'Leadership - Screening (Max 2.5)', 'Professionalism - Screening (Max 2)']],
  ['Interviews', ['Interviewer Lead', 'Interviewer 1', 'Round 1 Result', 'Interviewer 2', 'Round 2 Result']],
];
const titles = { Names: 'Name', 'Phone No': 'Phone', 'College Name': 'College (list)', 'College name': 'College',
  Application_ID: 'Application number', Stages: 'Stage' };

/** Files and people are reduced to their names: Teable's values carry download tokens. */
function text(value) {
  if (value === null || value === undefined) return '';
  if (Array.isArray(value)) return value.map(text).filter(Boolean).join(', ');
  if (typeof value === 'boolean') return value ? 'Yes' : 'No';
  if (typeof value === 'object') return String(value.title || value.name || value.email || '');
  return String(value).trim();
}

/** Every readable column of one application, grouped. Administrators only. */
function applicationDetails(row, roles) {
  const left = new Map(Object.entries(row.fields || {}));
  const take = (name) => {
    const value = text(left.get(name));
    left.delete(name);
    return { label: titles[name] || name, value };
  };
  const sections = groups.map(([title, names]) => ({ title, fields: names.map(take) }));
  sections[0].fields.push({ label: 'Candidate record ID', value: linkIds(left.get('Candidate')).join(', ') });
  left.delete('Candidate');
  left.delete('Name'); // a formula repeating the candidate and role
  const link = take('Roles');
  const role = roles.find((item) => linkIds(row.fields.Roles).includes(item.id));
  sections[1].fields.unshift({ label: 'Role', value: role?.title || link.value }, { label: 'Company', value: role?.company || '' },
    { label: 'Job ID', value: role?.jobId || '' }, { label: 'Application record ID', value: row.id }, { label: 'Submitted', value: row.createdTime || '' });
  const rest = [...left.keys()].map(take).filter((field) => field.value);
  for (const [title, matches] of [['AI screening', true], ['Other details', false]]) {
    const fields = rest.filter((field) => /\bAI\b/.test(field.label) === matches);
    if (fields.length) sections.push({ title, fields });
  }
  return sections;
}

module.exports = { applicationDetails };
