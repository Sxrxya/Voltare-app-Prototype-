const { table, candidateField, completeId, normalizeEmail } = require('./recruitment');
const { scorecard, behavior, profile } = require('./scorecard');

// VCI_Report in Teable, by field ID: people rename columns ("Mail ID" is called
// "E-mail" there).
const vciField = {
  uniqueId: 'fldUhMjn5z6Qv7M1sLW', email: 'fld9GgELaSfHQWcYMs9', release: 'fld3xkb5oBZiIUkniyf',
  Leadership: 'fldCiISDx3jebG0NSJA', Professionalism: 'fldPIT8u2FXQFIvlrFF', Aptitude: 'fld6Wybv4YbSh8xIVTp',
  Reasoning: 'fldBxxDY9TztZluOPN2', Communication: 'fldtnW6bFrtwllr6SVD', Skills: 'fldqCYIf5DLDRODeFtx',
  'Role Fit': 'fldLeou5sHITPzrz46q', Academic: 'fld4MhruG7yw2UY03aU', Experience: 'fldnKG6EafSrKoPwCxn',
  Projects: 'fldbHgI8ihh70s1ClKG', 'Final Score': 'flduxwliRpGPKcKF6qX', 'Report Status': 'fldmwvfmVngTuxucnz8',
  'Assessment Score (Max 40)': 'fldYyXKBZpSMCccD29i', 'Overall Score': 'flddOURWxyRwKCQpY5j',
};
const text = (value) => String(value ?? '').trim();
const validEmail = (email) => /^[^\s@,;]+@[^\s@,;]+\.[^\s@,;]+$/.test(email);

/** The same report with its columns by name, as scorecard.js reads them. */
const byName = (row) => Object.fromEntries(Object.entries(vciField).slice(3).map(([name, id]) => [name, row.fields[id]]));

function indexCandidates(rows) {
  const byId = new Map();
  for (const row of rows) {
    const id = text(row.fields[candidateField.uniqueId]);
    if (id) byId.set(id, [...(byId.get(id) || []), row]);
  }
  return byId;
}

const REASONS = {
  NO_ID: 'The report has no Unique ID.',
  NO_CANDIDATE: 'No candidate in the Master Candidate table has this Unique ID.',
  ID_INCOMPLETE: 'The Unique ID is incomplete.',
  ID_SHARED: 'More than one candidate has this Unique ID.',
  NO_EMAIL: 'The candidate has no email address in the Master Candidate table.',
  EMAIL_INVALID: 'The candidate\'s email address in the Master Candidate table is not valid.',
  EMAIL_CONFLICT: 'The report has a different email address from the candidate.',
};
/** Whose report this is: by exact Unique ID only, and never by name. */
function identify(row, owners) {
  const id = text(row.fields[vciField.uniqueId]);
  const fail = (reason) => ({ reason, message: REASONS[reason] });
  if (!id) return fail('NO_ID');
  if (!owners?.length) return fail('NO_CANDIDATE');
  if (!completeId(id)) return fail('ID_INCOMPLETE');
  if (owners.length > 1) return fail('ID_SHARED');
  const [candidate] = owners;
  const email = text(candidate.fields[candidateField.email]);
  if (!email) return { ...fail('NO_EMAIL'), candidate };
  if (!validEmail(email)) return { ...fail('EMAIL_INVALID'), candidate };
  const saved = normalizeEmail(row.fields[vciField.email]);
  if (saved && saved !== normalizeEmail(email)) return { ...fail('EMAIL_CONFLICT'), candidate };
  return { candidate, email, missing: !saved };
}

/** What keeps a report from being shown, in words; empty when it is complete. */
function problems(row) {
  const named = byName(row);
  const found = [...behavior, ...profile].filter((key) => !(Number.isFinite(named[key]) && named[key] >= 0 && named[key] <= 10));
  const test = named['Assessment Score (Max 40)'];
  const list = found.length ? [`Missing or invalid: ${found.join(', ')}`] : [];
  if (!(Number.isFinite(test) && test >= 0 && test <= 40)) list.push('Missing or invalid: Assessment Score (Max 40)');
  if (!list.length && scorecard(named).final == null) list.push('The Final Score cannot be worked out');
  return list;
}

/** Candidates whose ID differs in exactly one part. For a person to check; nothing links them. */
function suggester(byId) {
  const parts = (id) => id.toUpperCase().split('-').map((part) => part.trim());
  const without = (list, skip) => list.map((part, i) => (i === skip ? '*' : part)).join('-');
  const NAMES = ['year', 'type', 'cycle', 'degree', 'department', 'last four characters'];
  const index = new Map();
  for (const [id, rows] of byId) {
    const list = parts(id);
    if (list.length !== NAMES.length || !completeId(id)) continue;
    list.forEach((_, i) => { const key = without(list, i); index.set(key, [...(index.get(key) || []), ...rows]); });
  }
  return (id) => {
    const list = parts(id);
    if (list.length !== NAMES.length) return [];
    const seen = new Map();
    list.forEach((_, i) => (index.get(without(list, i)) || []).forEach((row) => { if (!seen.has(row.id)) seen.set(row.id, { row, differs: NAMES[i] }); }));
    return [...seen.values()];
  };
}

module.exports = { vciField, table, byName, indexCandidates, identify, problems, suggester, REASONS, text };
