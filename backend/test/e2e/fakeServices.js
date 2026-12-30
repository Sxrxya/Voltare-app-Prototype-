// In-memory Teable + Wix used by the end-to-end suite. Behaviour mirrors what was
// verified against the live APIs: take <= 100, case-sensitive `is`,
// case-insensitive `contains`, computed fields are read-only, single selects
// reject unknown options when typecast is false, the Unique ID formula, lookups
// through manyOne links and reverse oneMany links.
const schema = require('./teable-schema.fixture.json');

const TEABLE = 'https://teable.fake';
const WIX = 'https://www.wixapis.com/data/v2';
let seq = 0;
const newId = (p) => p + String(++seq).padStart(12, '0') + 'Ab';

class FakeTeable {
  constructor() {
    this.tables = new Map();
    this.writes = [];
    for (const [id, t] of Object.entries(schema)) {
      this.tables.set(id, { ...t, id, rows: new Map(), auto: 0,
        byId: new Map(t.fields.map((f) => [f.id, f])), byName: new Map(t.fields.map((f) => [f.name, f])) });
    }
    // oneMany reverse links: host field -> [table, manyOne link field in that table]
    this.reverse = {
      fldqfXp36f90lZjpj3y: ['tblOQzfqKH2JZ30Tbpy', 'fldl9TO1q70bMSV2o8k'],
      fldsnuw73KZXBlLA3CS: ['tblOQzfqKH2JZ30Tbpy', 'fldTHGnf7WgoimKznDD'],
    };
  }
  table(id) { const t = this.tables.get(id); if (!t) throw httpError(404); return t; }
  seed(tableId, fields, extra = {}) {
    const t = this.table(tableId);
    const id = extra.id || newId('rec');
    t.rows.set(id, { id, fields: { ...fields }, createdTime: extra.createdTime || new Date(Date.now() - 86400000 * (++seq)).toISOString(), auto: ++t.auto });
    return id;
  }
  raw(tableId, id) { return this.table(tableId).rows.get(id); }
  find(tableId, pred) { return [...this.table(tableId).rows.values()].filter((r) => pred(this.view(tableId, r, 'id').fields)); }

  // ---- computed values ----
  value(t, row, field) {
    if (this.reverse[field.id]) {
      const [other, link] = this.reverse[field.id];
      return [...this.table(other).rows.values()].filter((r) => linkIdsOf(r.fields[link]).includes(row.id))
        .map((r) => ({ id: r.id, title: this.primary(other, r) }));
    }
    if (field.type === 'link') {
      const ids = linkIdsOf(row.fields[field.id]);
      const target = field.link.table;
      const out = ids.filter((id) => this.table(target).rows.has(id)).map((id) => ({ id, title: this.primary(target, this.raw(target, id)) }));
      return field.link.rel === 'manyOne' ? out[0] : out;
    }
    if (field.lookup) {
      const { linkFieldId, lookupFieldId, foreignTableId } = field.lookupOptions;
      const linked = linkIdsOf(row.fields[linkFieldId])[0];
      const foreign = linked && this.raw(foreignTableId, linked);
      return foreign ? this.value(this.table(foreignTableId), foreign, this.table(foreignTableId).byId.get(lookupFieldId)) : undefined;
    }
    if (field.type === 'autoNumber') return row.auto;
    if (field.id === 'fldw9AAsR5vj14fJJDq') { // Master Candidate Unique ID formula
      const f = row.fields; const v = (k) => (f[k] == null || f[k] === '' ? '' : String(f[k]));
      const orNA = (k) => v(k) || 'NA';
      return [v('fldyIOYprlPWL0vcYJV'), v('fldH3OH8JVWagOFTK8y'), orNA('fld1Zd9Vh3iLX0r4HRM'), orNA('fldRvutafUEBAaPEzaP'),
        orNA('fldlonW3XmI88nxZJlK'), v('fldh0jMSwso4mdpimm8').trim().toUpperCase().slice(-4)].join('-');
    }
    if (field.id === 'fldeJ6pPQY011F0kbP9') return this.value(t, row, t.byId.get('fldl9TO1q70bMSV2o8k'))?.title;
    if (['lastModifiedBy', 'lastModifiedTime'].includes(field.type)) return row.fields[field.id];
    if (field.computed) return undefined;
    return row.fields[field.id];
  }
  primary(tableId, row) {
    const t = this.table(tableId); const p = t.fields.find((f) => f.primary);
    return p ? this.value(t, row, p) : row.id;
  }
  view(tableId, row, keyType) {
    const t = this.table(tableId); const fields = {};
    for (const f of t.fields) {
      const v = this.value(t, row, f);
      if (v !== undefined && v !== null && v !== '' && !(Array.isArray(v) && !v.length)) fields[keyType === 'id' ? f.id : f.name] = v;
    }
    return { id: row.id, fields, createdTime: row.createdTime };
  }
  // ---- filters ----
  match(tableId, row, filter) {
    if (!filter) return true;
    const results = (filter.filterSet || []).map((item) => {
      if (item.filterSet) return this.match(tableId, row, item);
      const t = this.table(tableId); const f = t.byId.get(item.fieldId);
      if (!f) throw httpError(400);
      let v = this.value(t, row, f);
      // People are matched by user ID only, as verified against the live API.
      if (f.type === 'link' && item.operator === 'isAnyOf') v = linkIdsOf(v)[0];
      if (v && typeof v === 'object' && !Array.isArray(v)) v = f.type === 'user' ? v.id : v.title;
      const s = v == null ? '' : String(v);
      if (item.operator === 'is') return f.type === 'checkbox' ? !!v === !!item.value : s === String(item.value);
      // Live Teable refuses "contains" on these column types.
      if (item.operator === 'contains' && ['number', 'autoNumber', 'singleSelect'].includes(f.type)) throw httpError(400);
      if (item.operator === 'contains') return s.toLowerCase().includes(String(item.value).toLowerCase());
      if (item.operator === 'isAnyOf') return item.value.map(String).includes(s);
      throw httpError(400);
    });
    return filter.conjunction === 'or' ? results.some(Boolean) : results.every(Boolean);
  }
  // ---- writes ----
  toIds(t, fields, keyType, typecast) {
    const out = {};
    for (const [k, v] of Object.entries(fields || {})) {
      const f = keyType === 'id' ? t.byId.get(k) : t.byName.get(k);
      if (!f) throw httpError(400, 'unknown field ' + k);
      if (f.computed) throw httpError(400, 'computed field ' + f.name);
      if (!typecast && f.type === 'singleSelect' && v != null && !f.choices.includes(v)) throw httpError(400, 'bad option ' + f.name);
      if (!typecast && f.type === 'number' && v != null && typeof v !== 'number') throw httpError(400, 'number ' + f.name);
      out[f.id] = f.type === 'link' && v ? (Array.isArray(v) ? v : [v]).map((x) => (typeof x === 'string' ? x : x.id)) : v;
    }
    return out;
  }
  async handle(method, url, body) {
    const u = new URL(url); const parts = u.pathname.replace(/^\/api\//, '').split('/');
    if (parts[0] === 'base' && parts[2] === 'collaborators' && parts[3] === 'users') {
      const q = (u.searchParams.get('search') || '').toLowerCase();
      return { users: (this.people || []).filter((p) => p.email.toLowerCase().includes(q)), total: 0 };
    }
    if (parts[0] !== 'table') throw httpError(404);
    const t = this.table(parts[1]);
    if (method === 'GET' && parts.length === 3) {
      const take = Number(u.searchParams.get('take') || 100), skip = Number(u.searchParams.get('skip') || 0);
      if (take > 100) throw httpError(400);
      const keyType = u.searchParams.get('fieldKeyType') || 'name';
      const filter = u.searchParams.get('filter') ? JSON.parse(u.searchParams.get('filter')) : null;
      const view = u.searchParams.get('viewId') ? t.views.find((x) => x.id === u.searchParams.get('viewId')) : null;
      if (u.searchParams.get('viewId') && !view) throw httpError(400);
      const rows = [...t.rows.values()].filter((r) => this.match(t.id, r, view?.filter) && this.match(t.id, r, filter));
      const [sort] = JSON.parse(u.searchParams.get('orderBy') || '[]');
      if (sort) { // Without orderBy, rows come back oldest first, as in Teable.
        const f = t.byId.get(sort.fieldId); if (!f) throw httpError(400);
        const sign = sort.order === 'desc' ? -1 : 1;
        rows.sort((a, b) => { const [x, y] = [this.value(t, a, f), this.value(t, b, f)]; return sign * (x > y ? 1 : x < y ? -1 : 0); });
      }
      return { records: rows.slice(skip, skip + take).map((r) => this.view(t.id, r, keyType)), total: rows.length };
    }
    if (method === 'GET' && parts.length === 4) {
      const row = t.rows.get(parts[3]); if (!row) throw httpError(404);
      return this.view(t.id, row, u.searchParams.get('fieldKeyType') || 'name');
    }
    if (method === 'POST' && parts.length === 3) {
      const created = body.records.map(({ fields }) => {
        const id = newId('rec');
        t.rows.set(id, { id, fields: this.toIds(t, fields, body.fieldKeyType, body.typecast), createdTime: new Date().toISOString(), auto: ++t.auto });
        this.writes.push({ op: 'create', table: t.name, id });
        return this.view(t.id, t.rows.get(id), body.fieldKeyType);
      });
      return { records: created };
    }
    if (method === 'PATCH' && parts.length === 3) {
      if (body.records.length > 100) throw httpError(400);
      return body.records.map(({ id, fields }) => {
        const row = t.rows.get(id); if (!row) throw httpError(404);
        Object.assign(row.fields, this.toIds(t, fields, body.fieldKeyType, body.typecast));
        this.writes.push({ op: 'update', table: t.name, id, keys: Object.keys(fields) });
        return this.view(t.id, row, body.fieldKeyType);
      });
    }
    if (method === 'PATCH' && parts.length === 4) {
      const row = t.rows.get(parts[3]); if (!row) throw httpError(404);
      Object.assign(row.fields, this.toIds(t, body.record.fields, body.fieldKeyType, body.typecast));
      this.writes.push({ op: 'update', table: t.name, id: row.id, keys: Object.keys(body.record.fields) });
      return this.view(t.id, row, body.fieldKeyType);
    }
    if (method === 'DELETE' && parts.length === 4) {
      if (this.denyDelete) throw httpError(403);
      if (!t.rows.delete(parts[3])) throw httpError(404);
      this.writes.push({ op: 'delete', table: t.name, id: parts[3] });
      return {};
    }
    if (method === 'POST' && parts[5] === 'uploadAttachment') {
      const row = t.rows.get(parts[3]); const file = body.get('file');
      const token = newId('att');
      const item = { id: token, name: file.name, token, mimetype: file.type, size: file.size, presignedUrl: TEABLE + '/att/' + token };
      this.files.set(token, Buffer.from(await file.arrayBuffer()));
      row.fields[parts[4]] = [...(row.fields[parts[4]] || []), item];
      this.writes.push({ op: 'upload', table: t.name, id: row.id });
      return this.view(t.id, row, 'id');
    }
    throw httpError(404);
  }
}
FakeTeable.prototype.files = new Map();

class FakeWix {
  constructor() { this.items = new Map(); }
  seed(data) { const _id = data._id || newId('wix'); this.items.set(_id, { ...data, _id }); return _id; }
  async handle(method, url, body) {
    const u = new URL(url); const path = u.pathname.replace('/data/v2/', '');
    if (method === 'POST' && path === 'items/query') return { dataItems: [...this.items.values()].map((data) => ({ id: data._id, data })), pagingMetadata: { hasNext: false } };
    const id = decodeURIComponent(path.split('/')[1] || '');
    if (method === 'GET') { const d = this.items.get(id); if (!d) throw httpError(404); return { dataItem: { id, data: d } }; }
    if (method === 'POST' && path === 'items') { const _id = this.seed(body.dataItem.data); return { dataItem: { id: _id, data: this.items.get(_id) } }; }
    if (method === 'PUT') { this.items.set(id, { ...body.dataItem.data, _id: id }); return { dataItem: { id, data: this.items.get(id) } }; }
    if (method === 'DELETE') { this.items.delete(id); return {}; }
    throw httpError(404);
  }
}

function linkIdsOf(v) { return (Array.isArray(v) ? v : v ? [v] : []).map((x) => (typeof x === 'string' ? x : x?.id)).filter(Boolean); }
function httpError(status, message = '') { return Object.assign(new Error(message || 'HTTP ' + status), { httpStatus: status }); }

/** Routes Teable/Wix to the fakes, lets localhost through, refuses everything else. */
function install({ teable, wix, feed }) {
  const real = global.fetch;
  const external = [];
  global.fetch = async (input, opts = {}) => {
    const url = String(input instanceof URL ? input.href : input.url || input);
    const method = (opts.method || 'GET').toUpperCase();
    let fake = null;
    if (url.startsWith(TEABLE + '/att/')) {
      const buf = FakeTeable.prototype.files.get(url.split('/att/')[1]);
      return buf ? new Response(buf, { status: 200 }) : new Response('', { status: 404 });
    }
    if (url === 'https://voltare.substack.com/feed') return feed();
    if (url.startsWith(TEABLE + '/api/')) fake = teable;
    else if (url.startsWith(WIX + '/')) fake = wix;
    else if (/^https?:\/\/(127\.0\.0\.1|localhost)[:/]/.test(url)) return real(input, opts);
    else { external.push(url.split('?')[0]); throw new Error('E2E network guard blocked ' + url.split('?')[0]); }
    try {
      const body = opts.body instanceof FormData ? opts.body : opts.body ? JSON.parse(opts.body) : undefined;
      const out = await fake.handle(method, url, body);
      return new Response(JSON.stringify(out), { status: 200, headers: { 'content-type': 'application/json' } });
    } catch (e) {
      if (!e.httpStatus) throw e;
      return new Response(JSON.stringify({ message: e.message }), { status: e.httpStatus, headers: { 'content-type': 'application/json' } });
    }
  };
  return { external, restore: () => { global.fetch = real; } };
}

module.exports = { FakeTeable, FakeWix, install, TEABLE };
