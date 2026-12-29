const PERMISSIONS = {
  administrator: new Set(['profile.read.self', 'profile.update.self']),
  candidate: new Set([
    'profile.read.self',
    'profile.update.self',
    'jobs.read',
    'applications.create.self',
    'applications.read.self',
    'resumes.read.self',
    'vci.read.self',
  ]),
  college: new Set([
    'profile.read.self',
    'profile.update.self',
    'jobs.read',
    'applications.read.institution',
    'resumes.read.institution',
  ]),
  recruiter: new Set([
    'profile.read.self',
    'profile.update.self',
    'jobs.read',
    'jobs.create',
    'jobs.update',
    'applications.read.assigned',
    'applications.update.stage',
    'resumes.read.assigned',
    'vci.read.assigned',
  ]),
  superAdmin: new Set([
    'profile.read.self',
    'profile.update.self',
    'jobs.read',
    'jobs.create',
    'jobs.update',
    'jobs.publish',
    'applications.create.self',
    'applications.read.self',
    'applications.read.assigned',
    'applications.read.institution',
    'applications.update.stage',
    'resumes.read.self',
    'resumes.read.assigned',
    'resumes.read.institution',
    'vci.read.self',
    'vci.read.assigned',
    'vci.release',
    'colleges.approve',
    'colleges.suspend',
    'users.manage',
    'roles.manage',
    'audit.read',
    'notifications.send',
    'settings.manage',
  ]),
};

function normalizeRole(role) {
  const raw = String(role || '').trim().toLowerCase();
  // Admin and View Only accounts have no permissions here: their admin routes
  // are authorized by services/adminAccess.js, and they have no others.
  if (raw === 'administrator') return 'administrator';
  if (raw === 'superadmin' || raw === 'super_admin' || raw === 'admin') {
    return 'superAdmin';
  }
  if (raw === 'recruiter') return 'recruiter';
  if (raw === 'college') return 'college';
  return 'candidate';
}

function hasPermission(role, permission) {
  const normalized = normalizeRole(role);
  const perms = PERMISSIONS[normalized];
  if (!perms) return false;
  return perms.has(permission);
}

module.exports = {
  PERMISSIONS,
  normalizeRole,
  hasPermission,
};
