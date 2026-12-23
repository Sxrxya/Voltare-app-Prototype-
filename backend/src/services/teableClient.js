const { config } = require('../config/env');
const { getFirebaseAdmin } = require('../middleware/auth');
const { normalizeTeableDegree } = require('./accountMapper');
const { documentKey, guardedCreate, workflowError } = require('./operationGuard');
const {
  queryRecords,
  getRecord,
  createRecords,
  updateRecord,
  uploadAttachment,
} = require('./teable/teableService');

function assertAppAccountsConfigured() {
  if (!config.teableTableAppAccounts) {
    throw workflowError(503,'TEABLE_TABLE_MISSING','Profile storage is temporarily unavailable.');
  }
}

async function findAccountByFirebaseUid(firebaseUid) {
  assertAppAccountsConfigured();
  const filter = {
    conjunction: 'and',
    filterSet: [
      {
        fieldId: 'fldX7y32q8dr4HPAAfo', // firebase_uid
        operator: 'is',
        value: firebaseUid,
      },
    ],
  };
  const page = await queryRecords(config.teableTableAppAccounts, {
    take: 2,
    filter,
    fieldKeyType: 'name',
    forceRefresh: true,
  });
  if (page.records.length > 1) {
    throw workflowError(409, 'ACCOUNT_CONFLICT', 'Recruitment must review multiple profiles for this account.');
  }
  const row=page.records[0];
  if(row && row.fields?.firebase_uid!==firebaseUid){
    throw workflowError(409,'ACCOUNT_CONFLICT','This account requires review.');
  }
  return row || null;
}

async function getAccountByRecordId(recordId) {
  assertAppAccountsConfigured();
  return getRecord(config.teableTableAppAccounts, recordId, { fieldKeyType: 'name' });
}

async function createAccount(fields) {
  assertAppAccountsConfigured();
  const created = await createRecords(config.teableTableAppAccounts, [fields], {
    fieldKeyType: 'name',
    typecast: true,
  });
  return created[0] || null;
}

async function updateAccount(recordId, fields, { fieldKeyType = 'name' } = {}) {
  assertAppAccountsConfigured();
  return updateRecord(config.teableTableAppAccounts, recordId, fields, {
    fieldKeyType,
    typecast: true,
  });
}

async function uploadAttachmentToAccount(recordId, fieldId, { fileName, mimeType, buffer }) {
  assertAppAccountsConfigured();
  return uploadAttachment(config.teableTableAppAccounts, recordId, fieldId, {
    fileName,
    mimeType,
    buffer,
  });
}

const pendingAccountCreations = new Map();

async function ensureTeableAccount(user, profile = {}) {
  const existing = await findAccountByFirebaseUid(user.uid);
  if (existing) return existing;

  const normalizedDegree = normalizeTeableDegree(profile.degree);
  const createPayload = {
    firebase_uid: user.uid,
    email: user.email,
    role: 'candidate',
    full_name: profile.fullName || user.fullName || user.name || 'Voltare Candidate',
    phone: profile.phone || '',
    college_name: profile.collegeName || null,
    ...(normalizedDegree ? { degree: normalizedDegree } : {}),
    department: profile.department || null,
    graduation_year: profile.graduationYear ?? null,
    has_completed_vci: false,
  };

  let firestoreDb = null;
  try {
    firestoreDb = getFirebaseAdmin().firestore();
  } catch (err) {
    if (err?.publicCode !== 'FIREBASE_ADMIN_UNAVAILABLE') throw err;
  }

  if (firestoreDb) {
    return guardedCreate(firestoreDb, documentKey('app-account', user.uid), {
      findExisting: () => findAccountByFirebaseUid(user.uid),
      create: () => createAccount(createPayload),
    });
  }

  if (pendingAccountCreations.has(user.uid)) {
    return pendingAccountCreations.get(user.uid);
  }
  const creation = (async () => {
    const recheck = await findAccountByFirebaseUid(user.uid);
    if (recheck) return recheck;
    return createAccount(createPayload);
  })();
  pendingAccountCreations.set(user.uid, creation);
  try {
    return await creation;
  } finally {
    pendingAccountCreations.delete(user.uid);
  }
}

module.exports = {
  ensureTeableAccount,
  APP_ACCOUNTS_FIELDS: {
    firebaseUid: 'fldX7y32q8dr4HPAAfo',
    email: 'fldov2TcVudVnoFQM49',
    role: 'fldmg4aRYhgGGaUWNCO',
    fullName: 'fldfZScWlBkwVCyDqLr',
    phone: 'fldvBpjc7mJ7PD6QXYp',
    profilePic: 'fldWu789uNoSREKR6lw',
    collegeName: 'fldf3Wh3FPvKUrzg5dd',
    department: 'fldEoZ2DZiwoXNKChGr',
    graduationYear: 'fldZLwNxIYXvjHjxn3N',
    linkedinUrl: 'fldgcsTJaRHcQyWV5Jp',
    skills: 'fldcOKbkWFSZ2Jt3P2u',
    resume: 'fldbwY9bQ8eNpnpI6yE',
    hasCompletedVci: 'fldiOU0MSQDmCRdSTNO',
  },
  findAccountByFirebaseUid,
  getAccountByRecordId,
  createAccount,
  updateAccount,
  uploadAttachmentToAccount,
};
