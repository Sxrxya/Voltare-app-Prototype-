const { config } = require('../config/env');
const { workflowError } = require('./operationGuard');
const { getRecord, updateRecord, uploadAttachment } = require('./teable/teableService');

const maxSize = 5 * 1024 * 1024;

function pdf(fileName, buffer) {
  if (!/^[^/\\\u0000-\u001f]+\.pdf$/i.test(fileName) || buffer.length > maxSize ||
      !buffer.subarray(0, 5).equals(Buffer.from('%PDF-'))) {
    throw workflowError(400, 'INVALID_RESUME', 'Attach a PDF resume of 5 MB or less.');
  }
  return { fileName, buffer, mimeType: 'application/pdf' };
}

async function readAttachment(attachment) {
  if (!attachment?.presignedUrl) {
    throw workflowError(404, 'RESUME_NOT_FOUND', 'The resume is unavailable.');
  }
  const url = new URL(attachment.presignedUrl, config.teableBaseUrl);
  const allowed = [new URL(config.teableBaseUrl).hostname, ...config.teableAttachmentHosts];
  if (url.protocol !== 'https:' || url.port || url.username || url.password || !allowed.includes(url.hostname)) {
    throw workflowError(502, 'UNSUPPORTED_ATTACHMENT_HOST', 'The resume download host is unavailable.');
  }
  const response = await fetch(url, { signal: AbortSignal.timeout(15000), redirect: 'error' });
  if (!response.ok || !response.body) throw workflowError(502, 'ATTACHMENT_UNAVAILABLE', 'The saved resume could not be downloaded.');
  const chunks = [];
  let size = 0;
  for await (const chunk of response.body) {
    size += chunk.length;
    if (size > maxSize) throw workflowError(413, 'FILE_TOO_LARGE', 'The saved resume exceeds 5 MB.');
    chunks.push(chunk);
  }
  return Buffer.concat(chunks, size);
}

async function replaceAttachment(tableId, record, fieldId, file, actor) {
  const previous = new Set((record.fields[fieldId] || []).map((item) => item.id));
  await uploadAttachment(tableId, record.id, fieldId, { ...file, actor });
  const refreshed = await getRecord(tableId, record.id, { fieldKeyType: 'id' });
  const added = (refreshed.fields[fieldId] || []).filter((item) => !previous.has(item.id));
  if (added.length !== 1) {
    throw workflowError(409, 'ATTACHMENT_PENDING_REVIEW', 'The new attachment could not be confirmed.');
  }
  const { id, name, token } = added[0];
  if (previous.size > 0) {
    await updateRecord(tableId, record.id, { [fieldId]: [{ id, name, token }] }, {
      fieldKeyType: 'id', typecast: false, actor,
    });
  }
  return added[0];
}

module.exports = { maxSize, pdf, readAttachment, replaceAttachment };
