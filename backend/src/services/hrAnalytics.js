const { snapshot } = require('./teable/snapshot');
const { table, candidateField, appField, roleField, linkIds } = require('./recruitment');
const { text } = require('./vciMatch');

// Screening work, counted from two shared reads (Applications and Master
// Candidate) for everyone at once. People are told apart by their Teable user
// ID. "Assigned" is the screener on the candidate; "screened by" is whoever last
// set the Screening Decision, which Teable has recorded only since December 2026.
const hrField = {
  assigned: 'flde5IBtZLaeLfvj3db', screenedBy: 'fldjxh8llZT5J5xMmEu', screenedAt: 'fldDY5wDqLXwwWnPPZU', applied: 'fldmHpr4vEqjka98Vpf',
  backupRole: 'fldbxlqY2Lc5Zl98VgR', override: 'fldYkAnjWFhLcdMpTzJ', remarks: 'fldkzG5CcaMYAGRWGhu', applicationRemark: 'fldLGesjWSXcVoAvu2b',
};
const DECISIONS = { Selected: 'selected', Rejected: 'rejected', BackUp: 'backup' };
const NOBODY = 'unassigned';
const columns = [...Object.values(hrField), appField.decision, appField.stage, appField.round1, appField.round2, appField.candidate, appField.role, appField.number];
const people = (cell) => [cell].flat().filter((person) => person?.id)
  .map(({ id, title, email }) => ({ id, name: text(title) || text(email) || 'Unnamed', email: text(email) }));
const day = (value) => { // the calendar day in India
  const at = Date.parse(value || '');
  return Number.isFinite(at) ? new Date(at + 330 * 60000).toISOString().slice(0, 10) : '';
};

async function applications({ fresh = false } = {}) {
  const options = fresh ? { ttlMs: 20000 } : { ttlMs: 5 * 60 * 1000, staleMs: 60 * 60 * 1000 };
  const [rows, candidates, roles] = await Promise.all([
    snapshot(table.applications, columns, options),
    snapshot(table.candidates, [candidateField.uniqueId, candidateField.name, candidateField.email, candidateField.college], options),
    snapshot(table.roles, [roleField.title], options),
  ]);
  const titles = new Map(roles.rows.map((row) => [row.id, text(row.fields[roleField.title])]));
  const known = new Map(candidates.rows.map((row) => [row.id, row.fields]));
  const items = rows.rows.map(({ id, fields: f }) => {
    const [candidateId] = linkIds(f[appField.candidate]);
    const candidate = known.get(candidateId) || {};
    const decision = DECISIONS[f[appField.decision]] || 'pending';
    const assigned = people(f[hrField.assigned]);
    // Clearing a decision also counts as changing it, so only a decision that is
    // there now has a screener.
    const [screener] = decision === 'pending' ? [] : people(f[hrField.screenedBy]);
    return { id, number: f[appField.number] ?? null, candidateId: candidateId || '', candidate: text(candidate[candidateField.name]),
      uniqueId: text(candidate[candidateField.uniqueId]), college: text(candidate[candidateField.college]),
      role: titles.get(linkIds(f[appField.role])[0]) || '', assigned, screener: screener || null, applied: day(f[hrField.applied]),
      screened: decision === 'pending' ? '' : day(f[hrField.screenedAt]), decision,
      stage: text(f[appField.stage]), round1: text(f[appField.round1]), round2: text(f[appField.round2]),
      backupRole: text(f[hrField.backupRole]), override: text(f[hrField.override]), remarks: text(f[hrField.remarks]),
      applicationRemark: text(f[hrField.applicationRemark]) };
  });
  return { items, checkedAt: new Date(Math.min(rows.at, candidates.at)).toISOString() };
}

function filtered(items, { from = '', to = '', dateBy = 'applied', college = '', role = '', decision = '', state = '' }) {
  return items.filter((row) => {
    const date = row[dateBy];
    if ((from || to) && (!date || (from && date < from) || (to && date > to))) return false;
    if (college && row.college !== college) return false;
    if (role && row.role !== role) return false;
    if (decision && row.decision !== decision) return false;
    return !state || (state === 'pending') === (row.decision === 'pending');
  });
}

/** Applications are counted once each; candidates once however many roles they applied for. */
function totals(rows) {
  const count = (decision) => rows.filter((row) => row.decision === decision).length;
  const pending = count('pending'), completed = rows.length - pending;
  return { applications: rows.length, candidates: new Set(rows.map((row) => row.candidateId).filter(Boolean)).size, completed, pending,
    selected: count('selected'), rejected: count('rejected'), backup: count('backup'),
    completionRate: rows.length ? Math.round((completed / rows.length) * 1000) / 10 : null };
}

function overview(items, filters) {
  const rows = filtered(items, filters);
  const assigned = rows.filter((row) => row.assigned.length);
  const work = new Map();
  const entry = (person) => { if (!work.has(person.id)) work.set(person.id, { ...person, rows: [], screened: 0 }); return work.get(person.id); };
  for (const row of rows) {
    row.assigned.forEach((person) => entry(person).rows.push(row));
    if (row.screener) entry(row.screener).screened++;
  }
  const screeners = [...work.values()].map(({ rows: own, screened, ...person }) => ({ ...person, ...totals(own), screenedByThem: screened }))
    .sort((a, b) => b.applications - a.applications || a.name.localeCompare(b.name));
  const days = {};
  rows.filter((row) => row.screened).forEach((row) => { (days[row.screened] ||= { selected: 0, rejected: 0, backup: 0 })[row.decision]++; });
  const done = rows.filter((row) => row.decision !== 'pending');
  return { totals: { ...totals(rows), screeners: screeners.filter((person) => person.applications).length }, assigned: totals(assigned),
    unassigned: totals(rows.filter((row) => !row.assigned.length)), screeners,
    activity: Object.entries(days).sort(([a], [b]) => a.localeCompare(b)).slice(-60).map(([date, counts]) => ({ date, ...counts })),
    recorded: { decisions: done.length, screener: done.filter((row) => row.screener).length, date: done.filter((row) => row.screened).length },
    rounds: Object.fromEntries(['round1', 'round2'].map((key) => [key, { selected: rows.filter((row) => row[key] === 'Selected').length, rejected: rows.filter((row) => row[key] === 'Rejected').length }])) };
}
const names = (items, key) => [...new Set(items.map((row) => row[key]).filter(Boolean))].sort((a, b) => a.localeCompare(b));
const options = (items) => ({ colleges: names(items, 'college'), roles: names(items, 'role') });

const SORTS = ['number', 'candidate', 'uniqueId', 'role', 'college', 'applied', 'screened', 'decision', 'stage'];
/** One person's applications: those assigned to them, or those they decided. */
function details(items, { screener, work = 'assigned', query = '', sort = 'number', order = 'desc', offset = 0, limit = 25, ...filters }) {
  const theirs = items.filter((row) => (screener === NOBODY ? !row.assigned.length
    : work === 'screened' ? row.screener?.id === screener : row.assigned.some((person) => person.id === screener)));
  const words = query.toLowerCase();
  const rows = filtered(theirs, filters).filter((row) => !words ||
    [row.candidate, row.uniqueId, row.role, row.college, String(row.number ?? '')].some((value) => value.toLowerCase().includes(words)));
  const sign = order === 'asc' ? 1 : -1;
  rows.sort((a, b) => {
    const [x, y] = [a[sort], b[sort]];
    if (!x || !y) return x === y ? 0 : x ? -1 : 1; // what is not recorded comes last either way
    return sign * (typeof x === 'number' ? x - y : x.localeCompare(y));
  });
  const person = theirs.length && screener !== NOBODY
    ? (work === 'screened' ? theirs[0].screener : theirs[0].assigned.find(({ id }) => id === screener)) : null;
  return { person, totals: totals(rows), total: rows.length, items: rows.slice(offset, offset + limit),
    nextOffset: offset + limit < rows.length ? offset + limit : null, options: options(theirs) };
}

module.exports = { applications, overview, details, options, SORTS, NOBODY, hrField };
