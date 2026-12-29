const crypto = require('node:crypto');
const { promisify } = require('node:util');
const { z } = require('zod');
const { config } = require('../config/env');
const { LEVELS, MODULES, isPrimaryEmail, resolveAccess } = require('./adminAccess');
const { ACTIVITY_COLLECTION, PROFILE_COLLECTION, isoDate, listManagedUsers, activityRecord, changesBetween } = require('./adminStore');
const { workflowError } = require('./operationGuard');

const scrypt = promisify(crypto.scrypt);
const EMPLOYEE_IDS = 'adminEmployeeIds';
const PRIMARY = ['adminSettings', 'primaryAdmin'];
const RECENT_SIGN_IN_SECONDS = 10 * 60;

const line = (label, max = 120) => z.string({ required_error: `Enter the ${label}.` }).trim().min(2, `Enter the ${label}.`).max(max, `The ${label} is too long.`);
const employeeId = z.string({ required_error: 'Enter the employee ID.' }).trim()
  .regex(/^[A-Za-z0-9][A-Za-z0-9 ./_-]{0,39}$/, 'Enter a valid employee ID: letters, numbers, spaces, dots, slashes and dashes.');
const password = z.string({ required_error: 'Enter a password.' }).max(128, 'The password is too long.')
  .refine((p) => p.length >= 12 && /[a-z]/.test(p) && /[A-Z]/.test(p) && /\d/.test(p) && /[^A-Za-z0-9]/.test(p),
    'Use at least 12 characters with an upper-case letter, a lower-case letter, a number and a symbol.');
const accessType = z.enum(Object.keys(LEVELS), { errorMap: () => ({ message: 'Choose the access type.' }) });
const modules = z.array(z.enum(Object.keys(MODULES))).max(20).transform((list) => [...new Set(list)]);
const createSchema = z.object({ accessType, fullName: line('full name'), designation: line('designation'),
  email: z.string({ required_error: 'Enter the email address.' }).trim().toLowerCase().email('Enter a valid email address.').max(254),
  temporaryPassword: password, employeeId, modules: modules.optional() }).strict();
const updateSchema = z.object({ accessType, fullName: line('full name'), designation: line('designation'),
  employeeId, modules: modules.optional() }).strict();
const passwordSchema = z.object({ temporaryPassword: password }).strict();
const ownPasswordSchema = z.object({ password }).strict();
const statusSchema = z.object({ status: z.enum(['active', 'inactive']) }).strict();

const LOG_LABELS = { level: 'Access type', modules: 'Modules', fullName: 'Name', designation: 'Designation', employeeId: 'Employee ID' };
const described = (access) => ({ ...access, level: LEVELS[access.level],
  modules: access.level === 'super_admin' ? 'All' : access.modules.map((key) => MODULES[key]).join(', ') });

const profileOf = (db, uid) => db.collection(PROFILE_COLLECTION).doc(uid);
const employeeKey = (value) => value.toUpperCase().replace(/[^A-Z0-9]/g, '');
const employeeRef = (db, value) => db.collection(EMPLOYEE_IDS).doc(employeeKey(value) || 'NONE');

function requireRecentSignIn(actor) {
  if (!actor.authTime || Date.now() / 1000 - actor.authTime > RECENT_SIGN_IN_SECONDS) {
    throw workflowError(403, 'REAUTH_REQUIRED', 'Enter your password again to confirm this change.');
  }
}
function chosenModules(level, list) {
  if (level === 'super_admin') return [];
  if (list && !list.length) throw workflowError(400, 'MODULES_REQUIRED', 'Choose at least one module.');
  return list || Object.keys(MODULES);
}
async function hashPassword(value) {
  const salt = crypto.randomBytes(16).toString('hex');
  return `${salt}:${(await scrypt(value, salt, 32)).toString('hex')}`;
}
async function samePassword(value, saved) {
  const [salt, hash] = String(saved || '').split(':');
  return Boolean(salt && hash) && crypto.timingSafeEqual(await scrypt(value, salt, 32), Buffer.from(hash, 'hex'));
}

/** The log entry is saved together with the change, so neither exists alone. */
function logIn(tx, admin, actor, action, target, details = {}) {
  tx.create(admin.firestore().collection(ACTIVITY_COLLECTION).doc(), activityRecord(admin, {
    adminUserId: actor.uid, actorName: actor.fullName || actor.email, actorEmail: actor.email, actorRole: actor.adminLevel,
    action, targetId: target.uid, targetName: target.name || target.email, result: 'success', ...details,
    facts: { Email: target.email, ...details.facts },
  }));
}

/** Loads an administrator, and refuses anyone who is not one. */
async function load(admin, uid) {
  const user = await admin.auth().getUser(uid).catch((error) => {
    if (error.code === 'auth/user-not-found') return null;
    throw error;
  });
  const profile = user && (await profileOf(admin.firestore(), uid).get()).data();
  const access = user && accessOf(user, profile);
  if (!access) throw workflowError(404, 'ADMIN_NOT_FOUND', 'This administrator was not found.');
  return { user, profile: profile || {}, access };
}
function accessOf(user, profile) {
  const access = resolveAccess({ uid: user.uid, email: user.email, emailVerified: user.emailVerified, claims: user.customClaims || {} }, profile);
  // Protected from the start, also before their first sign-in on this version.
  if (isPrimaryEmail(user.email, user.emailVerified)) {
    return { designation: '', employeeId: '', ...access, level: 'super_admin', primary: true, active: true, state: 'active', modules: Object.keys(MODULES) };
  }
  return access;
}
function refuseProtected(access, actor, uid, what) {
  if (access.primary) throw workflowError(403, 'PRIMARY_ADMIN_PROTECTED', `The primary Super Admin ${what}.`);
  if (actor.uid === uid) throw workflowError(403, 'OWN_ACCESS_PROTECTED', 'Ask another Super Admin to change your own access.');
}

function view(user, profile, access) {
  return {
    id: user.uid, email: user.email || '', emailVerified: user.emailVerified === true,
    fullName: profile?.fullName || user.displayName || '', designation: access.designation, employeeId: access.employeeId,
    accessType: access.level, modules: access.modules, primary: access.primary,
    status: access.active && !user.disabled ? 'active' : 'inactive', state: access.state,
    createdAt: isoDate(profile?.adminAccess?.createdAt || user.metadata?.creationTime), lastLoginAt: isoDate(user.metadata?.lastSignInTime),
  };
}

async function listAdministrators(admin) {
  const ids = (await listManagedUsers({ firebaseAdmin: admin, role: 'super_admin' })).map((user) => user.id);
  const items = [];
  for (let i = 0; i < ids.length; i += 100) {
    const batch = ids.slice(i, i + 100);
    const [{ users }, docs] = await Promise.all([
      admin.auth().getUsers(batch.map((uid) => ({ uid }))),
      admin.firestore().getAll(...batch.map((uid) => profileOf(admin.firestore(), uid))),
    ]);
    const profiles = new Map(docs.map((doc) => [doc.id, doc.data()]));
    for (const user of users) {
      const access = accessOf(user, profiles.get(user.uid));
      if (access) items.push(view(user, profiles.get(user.uid), access));
    }
  }
  const order = Object.keys(LEVELS);
  return items.sort((a, b) => Number(b.primary) - Number(a.primary) || order.indexOf(a.accessType) - order.indexOf(b.accessType) ||
    a.fullName.localeCompare(b.fullName));
}
async function readAdministrator(admin, uid) {
  const { user, profile, access } = await load(admin, uid);
  return view(user, profile, access);
}

const taken = () => workflowError(409, 'EMPLOYEE_ID_IN_USE', 'Another administrator already has this employee ID.');
const emailTaken = () => workflowError(409, 'EMAIL_IN_USE', 'An account with this email address already exists. Use a different address.');

async function createAdministrator(admin, actor, input) {
  requireRecentSignIn(actor);
  const data = createSchema.parse(input);
  const access = { level: data.accessType, modules: chosenModules(data.accessType, data.modules) };
  if (data.email.endsWith('@voltare.example')) throw workflowError(400, 'INVALID_EMAIL', 'Demo addresses cannot be used here.');
  const existing = await admin.auth().getUserByEmail(data.email).catch((error) => {
    if (error.code === 'auth/user-not-found') return null;
    throw error;
  });
  if (existing) throw emailTaken();
  const db = admin.firestore();
  if ((await employeeRef(db, data.employeeId).get()).exists) throw taken();

  const tempPassword = await hashPassword(data.temporaryPassword);
  const user = await admin.auth().createUser({ email: data.email, password: data.temporaryPassword, displayName: data.fullName, emailVerified: false })
    .catch((error) => {
      if (error.code === 'auth/email-already-exists') throw emailTaken();
      if (/password/.test(error.code || '')) throw workflowError(400, 'WEAK_PASSWORD', 'Firebase refused this password. Choose a stronger one.');
      throw error;
    });
  try {
    const now = admin.firestore.FieldValue.serverTimestamp();
    await db.runTransaction(async (tx) => {
      const reservation = employeeRef(db, data.employeeId);
      if ((await tx.get(reservation)).exists) throw taken();
      tx.create(reservation, { uid: user.uid, employeeId: data.employeeId });
      // Replaces nothing: this account was created a moment ago.
      tx.set(profileOf(db, user.uid), {
        role: 'admin', status: 'active', accountStatus: 'active', email: data.email, fullName: data.fullName, createdAt: now, updatedAt: now,
        adminAccess: { ...access, status: 'active', designation: data.designation, employeeId: data.employeeId,
          mustChangePassword: true, tempPassword, createdAt: now, createdBy: actor.uid },
      });
      logIn(tx, admin, actor, 'administrator_created', { uid: user.uid, email: data.email, name: data.fullName }, {
        newStatus: 'active', facts: { 'Access type': described(access).level, Modules: described(access).modules, Designation: data.designation, 'Employee ID': data.employeeId },
      });
    });
  } catch (error) {
    // Without its access record this sign-in is of no use, and it would block the address.
    await admin.auth().deleteUser(user.uid).catch(() => {});
    throw error;
  }
  return readAdministrator(admin, user.uid);
}

async function updateAdministrator(admin, actor, uid, input) {
  requireRecentSignIn(actor);
  const { user, access: current } = await load(admin, uid);
  // An administrator from before this page may not have been given an employee ID.
  const schema = current.employeeId ? updateSchema : updateSchema.extend({ employeeId: employeeId.or(z.literal('')) });
  const data = schema.parse(input);
  const next = { level: data.accessType, modules: chosenModules(data.accessType, data.modules) };
  const db = admin.firestore();
  const { FieldValue } = admin.firestore;
  await db.runTransaction(async (tx) => {
    const ref = profileOf(db, uid);
    const profile = (await tx.get(ref)).data() || {};
    const access = accessOf(user, profile);
    const sameModules = (a, b) => [...a].sort().join() === [...b].sort().join();
    const accessChanged = access.level !== next.level || (next.level !== 'super_admin' && !sameModules(access.modules, next.modules));
    if (accessChanged) refuseProtected(access, actor, uid, 'always keeps full access');
    if (access.primary && actor.uid !== uid) refuseProtected(access, actor, uid, 'can only be edited by themselves');
    const moved = employeeKey(data.employeeId) !== employeeKey(access.employeeId);
    if (moved && data.employeeId) {
      const reservation = await tx.get(employeeRef(db, data.employeeId));
      if (reservation.exists && reservation.data().uid !== uid) throw taken();
    }
    if (moved && access.employeeId) tx.delete(employeeRef(db, access.employeeId));
    if (moved && data.employeeId) tx.set(employeeRef(db, data.employeeId), { uid, employeeId: data.employeeId });
    const before = described({ ...access, fullName: profile.fullName || user.displayName || '' });
    const after = described({ ...next, fullName: data.fullName, designation: data.designation, employeeId: data.employeeId });
    const changes = changesBetween(LOG_LABELS, before, after);
    if (!changes.length) return;
    tx.set(ref, {
      email: profile.email || user.email, fullName: data.fullName, updatedAt: FieldValue.serverTimestamp(),
      adminAccess: { ...profile.adminAccess, ...next, primary: access.primary, status: access.active ? 'active' : 'inactive',
        designation: data.designation, employeeId: data.employeeId, updatedBy: actor.uid, updatedAt: FieldValue.serverTimestamp() },
    }, { merge: true });
    logIn(tx, admin, actor, accessChanged ? 'administrator_access_changed' : 'administrator_updated', { uid, email: user.email, name: data.fullName }, { changes });
  });
  if (user.displayName !== data.fullName) await admin.auth().updateUser(uid, { displayName: data.fullName });
  return readAdministrator(admin, uid);
}

async function resetAdministratorPassword(admin, actor, uid, input) {
  requireRecentSignIn(actor);
  const { temporaryPassword } = passwordSchema.parse(input);
  const { user, profile, access } = await load(admin, uid);
  if (access.primary || actor.uid === uid) {
    throw workflowError(403, access.primary ? 'PRIMARY_ADMIN_PROTECTED' : 'OWN_ACCESS_PROTECTED', 'This password is changed with “Forgot Password” on the sign-in page.');
  }
  const tempPassword = await hashPassword(temporaryPassword);
  const db = admin.firestore();
  // The account is held at "choose a password" first, so the temporary
  // password never opens the portal by itself.
  await db.runTransaction(async (tx) => {
    const saved = (await tx.get(profileOf(db, uid))).data() || {};
    tx.set(profileOf(db, uid), { email: saved.email || user.email, adminAccess: { ...saved.adminAccess, level: access.level,
      modules: access.level === 'super_admin' ? [] : access.modules, status: access.active ? 'active' : 'inactive',
      mustChangePassword: true, tempPassword } }, { merge: true });
    logIn(tx, admin, actor, 'administrator_password_reset', { uid, email: user.email, name: profile.fullName || user.displayName },
      { facts: { Effect: 'Signed out everywhere; must choose a new password' } });
  });
  await admin.auth().updateUser(uid, { password: temporaryPassword });
  await admin.auth().revokeRefreshTokens(uid);
  return readAdministrator(admin, uid);
}

async function setAdministratorStatus(admin, actor, uid, input) {
  requireRecentSignIn(actor);
  const { status } = statusSchema.parse(input);
  const { user, profile, access } = await load(admin, uid);
  refuseProtected(access, actor, uid, 'cannot be deactivated');
  const before = access.active && !user.disabled ? 'active' : 'inactive';
  if (before === status) return view(user, profile, access);
  const db = admin.firestore();
  const active = status === 'active';
  if (active) await admin.auth().updateUser(uid, { disabled: false });
  await db.runTransaction(async (tx) => {
    const saved = (await tx.get(profileOf(db, uid))).data() || {};
    tx.set(profileOf(db, uid), { email: saved.email || user.email, status, accountStatus: status,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      adminAccess: { ...saved.adminAccess, level: access.level, modules: access.level === 'super_admin' ? [] : access.modules, status } }, { merge: true });
    logIn(tx, admin, actor, active ? 'administrator_activated' : 'administrator_deactivated',
      { uid, email: user.email, name: profile.fullName || user.displayName },
      { previousStatus: before, newStatus: status, facts: { Effect: active ? 'Can sign in again' : 'Signed out everywhere; cannot sign in' } });
  });
  if (!active) {
    await admin.auth().updateUser(uid, { disabled: true });
    await admin.auth().revokeRefreshTokens(uid);
  }
  return readAdministrator(admin, uid);
}

/** The last step of a new administrator: replaces the temporary password. */
async function chooseOwnPassword(admin, actor, input) {
  requireRecentSignIn(actor);
  const next = ownPasswordSchema.parse(input).password;
  const db = admin.firestore();
  const profile = (await profileOf(db, actor.uid).get()).data() || {};
  if (!profile.adminAccess?.mustChangePassword) throw workflowError(409, 'PASSWORD_ALREADY_SET', 'Use “Forgot Password” on the sign-in page to change your password.');
  if (!actor.emailVerified) throw workflowError(403, 'ADMIN_EMAIL_UNVERIFIED', 'Confirm your email address first.');
  if (await samePassword(next, profile.adminAccess.tempPassword)) throw workflowError(400, 'PASSWORD_UNCHANGED', 'Choose a password that is different from the temporary one.');
  await admin.auth().updateUser(actor.uid, { password: next });
  await db.runTransaction(async (tx) => {
    tx.update(profileOf(db, actor.uid), { 'adminAccess.mustChangePassword': false, 'adminAccess.tempPassword': admin.firestore.FieldValue.delete() });
    logIn(tx, admin, actor, 'administrator_password_chosen', { uid: actor.uid, email: actor.email, name: actor.fullName });
  });
  return { saved: true };
}

/**
 * The first verified sign-in with the designated address becomes the primary
 * Super Admin, for good and by UID: the address is not looked at again.
 */
async function claimPrimary(admin, { uid, email, name }) {
  const db = admin.firestore();
  const pin = db.collection(PRIMARY[0]).doc(PRIMARY[1]);
  return db.runTransaction(async (tx) => {
    const [pinned, doc] = [await tx.get(pin), await tx.get(profileOf(db, uid))];
    if (pinned.exists && pinned.data().uid !== uid) return null;
    const profile = doc.data() || {};
    const access = { ...profile.adminAccess, level: 'super_admin', primary: true, status: 'active', modules: [], mustChangePassword: false };
    if (!pinned.exists) {
      tx.create(pin, { uid, email, since: new Date().toISOString() });
      logIn(tx, admin, { uid, email, fullName: profile.fullName || name, adminLevel: 'super_admin' }, 'primary_super_admin_set',
        { uid, email, name: profile.fullName || name });
    }
    tx.set(profileOf(db, uid), { email, adminAccess: access, ...(doc.exists ? {} : { role: 'admin', fullName: name || email, status: 'active', accountStatus: 'active',
      createdAt: admin.firestore.FieldValue.serverTimestamp() }) }, { merge: true });
    return { ...profile, adminAccess: access };
  });
}

module.exports = { listAdministrators, createAdministrator, updateAdministrator, resetAdministratorPassword, setAdministratorStatus,
  chooseOwnPassword, claimPrimary, hashPassword, samePassword, createSchema };
