const { config } = require('../config/env');

// Who may do what in the admin portal. The saved record, `adminAccess` in the
// person's server-only profile, decides. The older ways of naming an
// administrator (environment lists and custom claims) apply only while there is
// no such record, and count as Super Admin as they always have.
const LEVELS = { super_admin: 'Super Admin', admin: 'Admin', view_only: 'View Only' };
const MODULES = {
  candidates: 'Candidates', recruiters: 'Human Resources', colleges: 'Colleges', jobs: 'Jobs', applications: 'Applications',
  vci: 'VCI and assessments', career_reads: 'Career Reads',
};
const ACTIONS = { super_admin: ['view', 'edit', 'delete'], admin: ['view', 'edit'], view_only: ['view'] };

const SUPER = { superOnly: true };
const SETUP = { setup: true }; // also before the email and password are settled
const ANY = {}; // every administrator; the answer is cut down to their modules
const view = (module) => ({ module, action: 'view' });
const edit = (module) => ({ module, action: 'edit' });
const byRole = (action) => (req) => ({ candidate: { module: 'candidates', action }, recruiter: { module: 'recruiters', action },
  college: { module: 'colleges', action } })[req.query.role] || SUPER;

// Every admin route, by method and path as registered in Express. A route that
// is missing here is refused to everyone but a Super Admin.
const POLICY = {
  'GET /admin/session': SETUP,
  'POST /admin/password': SETUP,
  'GET /admin/overview': ANY,
  'GET /admin/action-queue': ANY,

  // The VCI pages look candidates up by name.
  'GET /admin/users': (req) => (req.query.role === 'candidate' ? view(['candidates', 'vci']) : byRole('view')(req)),
  'GET /admin/users/export': byRole('edit'), // personal data leaves the portal
  'PATCH /admin/users/:uid/status': { action: 'edit' }, // the handler checks the module of the account
  'DELETE /admin/users/:uid': SUPER,
  'GET /admin/users/:uid/account-type': SUPER,
  'POST /admin/users/:uid/account-type': SUPER,
  'DELETE /admin/account-type-requests/:uid': SUPER,
  'GET /admin/identity-reviews': view('candidates'),
  'PUT /admin/identity/:uid': edit('candidates'),
  'POST /admin/announcements': edit('candidates'),

  'GET /admin/colleges': view('colleges'),
  'PATCH /admin/colleges/:uid/approval': edit('colleges'),
  'GET /admin/colleges/:uid/students': view('colleges'),
  'GET /admin/colleges/:id/officers': view('colleges'),
  'PUT /admin/colleges/:id/officers': edit('colleges'),
  'GET /admin/roster': view('colleges'),
  'PUT /admin/roster/:id': edit('colleges'),
  'PUT /admin/students/:uid/college': edit('colleges'),

  'POST /admin/jobs': edit('jobs'),
  'PATCH /admin/jobs/:wixRecordId': edit('jobs'),
  'DELETE /admin/jobs/:id': SUPER,
  'GET /admin/role-mappings': view('jobs'),
  'PATCH /admin/roles/:id/status': edit('jobs'),

  'GET /admin/applications': view('applications'),
  'GET /admin/applications/:id': view('applications'),
  'GET /admin/applications/:id/resume': view('applications'),
  'PATCH /admin/applications/:id/stage': edit('applications'),
  'PATCH /admin/applications/:id/decision': edit('applications'),
  'POST /admin/applications/:id/reapplication': edit('applications'),
  'PUT /admin/placements/:id': edit('applications'),

  'GET /admin/hr/overview': view('recruiters'),
  'GET /admin/hr/applications': view('recruiters'),

  'GET /admin/reviews': view('vci'),
  'PATCH /admin/reviews/:uid': edit('vci'),
  'PUT /admin/reviews/:uid/draft': edit('vci'),
  'POST /admin/reviews/:uid/complete': edit('vci'),
  'GET /admin/vci/reports': view('vci'),
  'GET /admin/vci/reports/:id': view('vci'),
  'POST /admin/vci/reports/check': edit('vci'),
  'GET /admin/candidates/:uid/vci': view('vci'),
  'PATCH /admin/candidates/:uid/vci': edit('vci'),
  'PUT /admin/candidates/:uid/feedback': edit('vci'),
  'PUT /admin/release-date/:uid': edit('vci'),

  'POST /admin/blogs': edit('career_reads'),
  'DELETE /admin/blogs/:id': SUPER,

  'GET /admin/activity': SUPER,
  'GET /admin/audit-logs': SUPER,
  'GET /admin/teable/schema': SUPER,
  'GET /admin/account-deletions': SUPER,
  'GET /admin/account-deletions/:uid': SUPER,
  'POST /admin/account-deletions/:uid/withdraw': SUPER,
  'POST /admin/account-deletions/:uid/hold': SUPER,
  'POST /admin/account-deletions/:uid/erase': SUPER,
  'POST /admin/account-deletions/:uid/complete': SUPER,

  'GET /admin/administrators': SUPER,
  'POST /admin/administrators': SUPER,
  'PATCH /admin/administrators/:uid': SUPER,
  'POST /admin/administrators/:uid/password': SUPER,
  'PATCH /admin/administrators/:uid/status': SUPER,
};

/** Environment lists and claims, which predate the saved records. */
function configuredAdmin({ uid, email, emailVerified, claims = {} }) {
  const role = String(claims.role || '').trim().toLowerCase();
  return claims.admin === true || ['admin', 'superadmin', 'super_admin'].includes(role) || config.adminUids.includes(uid) ||
    (emailVerified === true && config.adminEmails.includes(String(email || '').trim().toLowerCase()));
}
const isPrimaryEmail = (email, emailVerified) => emailVerified === true && Boolean(config.primaryAdminEmail) &&
  String(email || '').trim().toLowerCase() === config.primaryAdminEmail;

/** Null for everyone who is not an administrator. */
function resolveAccess(account, profile) {
  const saved = profile?.adminAccess;
  if (saved?.level) {
    const primary = saved.primary === true;
    const level = primary ? 'super_admin' : LEVELS[saved.level] ? saved.level : 'view_only';
    return {
      level, primary, active: primary || saved.status !== 'inactive',
      modules: level === 'super_admin' ? Object.keys(MODULES) : (saved.modules || []).filter((key) => MODULES[key]),
      state: primary ? 'active' : account.emailVerified !== true ? 'verify_email' : saved.mustChangePassword ? 'change_password' : 'active',
      designation: saved.designation || '', employeeId: saved.employeeId || '',
    };
  }
  if (!configuredAdmin(account)) return null;
  return { level: 'super_admin', primary: false, active: true, modules: Object.keys(MODULES), state: 'active', designation: '', employeeId: '' };
}

const can = (access, module, action = 'view') => Boolean(access?.active && access.state === 'active' &&
  ACTIONS[access.level]?.includes(action) && (access.level === 'super_admin' || !module || [module].flat().some((key) => access.modules.includes(key))));
/** What the portal needs to show the right pages. */
const publicAccess = ({ level, primary, modules, state }) => ({ level, primary, modules, state });

/** Null when allowed, or why not. */
function refusal(access, req) {
  const method = req.method === 'HEAD' ? 'GET' : req.method;
  const found = POLICY[`${method} ${req.route?.path}`];
  const rule = typeof found === 'function' ? found(req) : found || SUPER;
  if (!access?.active) return ['FORBIDDEN', 'Administrator role required.'];
  if (rule.setup) return null;
  if (access.state === 'verify_email') return ['ADMIN_EMAIL_UNVERIFIED', 'Confirm your email address first.'];
  if (access.state === 'change_password') return ['PASSWORD_CHANGE_REQUIRED', 'Choose your own password first.'];
  if (access.level === 'super_admin') return null;
  if (rule.superOnly) return ['SUPER_ADMIN_REQUIRED', 'Only a Super Admin can do this.'];
  if (!can(access, rule.module, rule.action)) {
    return ['ACCESS_LEVEL', access.level === 'view_only' && rule.action !== 'view' ? 'Your access is view only.' : 'You do not have access to this module.'];
  }
  return null;
}

module.exports = { LEVELS, MODULES, POLICY, configuredAdmin, isPrimaryEmail, resolveAccess, publicAccess, can, refusal };
