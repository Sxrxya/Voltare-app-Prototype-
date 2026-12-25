const { createHash } = require('node:crypto');

function documentKey(...values) {
  return createHash('sha256').update(JSON.stringify(values)).digest('hex');
}

function workflowError(statusCode, publicCode, message) {
  return Object.assign(new Error(message), { statusCode, publicCode, publicMessage: message });
}

const definiteRejection = (error) => [400, 401, 403, 404, 422, 429].includes(error.status);

// A durable marker blocks a repeat create even if Teable committed before
// returning an error. An operator must reconcile a stranded marker.
// With `staleAfterMs`, an unconfirmed marker older than that is retried: by then
// a write Teable had accepted would be visible to findExisting.
async function guardedCreate(db, key, { findExisting, create, staleAfterMs = 0 }) {
  const ref = db.collection('voltarePendingCreates').doc(key);
  const marker = await ref.get();
  if (!marker.exists) {
    await db.runTransaction(async (tx) => {
      if ((await tx.get(ref)).exists) {
        throw workflowError(409, 'WRITE_IN_PROGRESS', 'A write is already in progress. Check again shortly.');
      }
      tx.create(ref, { startedAt: new Date().toISOString() });
    });
    let writeStarted = false;
    try {
      const existing = await findExisting();
      if (existing) {
        await ref.delete();
        return existing;
      }
      writeStarted = true;
      const record = await create();
      if (!record?.id) throw new Error('Teable did not confirm a record ID.');
      await ref.set({ recordId: record.id }, { merge: true });
      return record;
    } catch (error) {
      if (!writeStarted || definiteRejection(error)) await ref.delete();
      throw error;
    }
  }
  const existing = await findExisting();
  if (existing) return existing;
  const { recordId, startedAt } = marker.data?.() || {};
  if (staleAfterMs && !recordId && Date.now() - Date.parse(startedAt) > staleAfterMs) {
    await db.runTransaction(async (tx) => {
      if ((await tx.get(ref)).data()?.startedAt === startedAt) tx.delete(ref);
    });
    return guardedCreate(db, key, { findExisting, create });
  }
  throw workflowError(409, 'WRITE_PENDING_REVIEW', 'The previous write has not been confirmed. Check again or contact support.');
}

module.exports = { documentKey, workflowError, guardedCreate, definiteRejection };
