const { config } = require('../config/env');
const {
  queryRecords,
  getRecord,
  createRecords,
  updateRecord,
  uploadAttachment,
} = require('./teable/teableService');

function assertAppAccountsConfigured() {
  if (!config.teableTableAppAccounts) {
    throw new Error('TEABLE_TABLE_APP_ACCOUNTS is not configured.');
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
    take: 1,
    filter,
    fieldKeyType: 'name',
    forceRefresh: true,
  });
  return page.records[0] || null;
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

module.exports = {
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
