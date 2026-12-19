const fs = require('fs');
const path = require('path');
const { config } = require('../../config/env');
const { teableRequest } = require('./teableHttp');

const REGISTRY_PATH = path.join(__dirname, 'schemaRegistry.generated.json');

function summarizeField(f) {
  const summary = {
    id: f.id,
    name: f.name,
    type: f.type,
    isPrimary: Boolean(f.isPrimary),
    isLookup: Boolean(f.isLookup),
    isComputed: Boolean(f.isComputed),
    notNull: Boolean(f.notNull),
    unique: Boolean(f.unique),
  };

  if (f.type === 'singleSelect' || f.type === 'multipleSelect') {
    const choices = f.options && Array.isArray(f.options.choices) ? f.options.choices : [];
    summary.choices = choices.map((c) => c.name);
  }
  if (f.type === 'link' && f.options) {
    summary.link = {
      relationship: f.options.relationship || null,
      foreignTableId: f.options.foreignTableId || null,
      symmetricFieldId: f.options.symmetricFieldId || null,
      isOneWay: Boolean(f.options.isOneWay),
    };
  }
  if (f.isLookup && f.lookupOptions) {
    summary.lookup = {
      foreignTableId: f.lookupOptions.foreignTableId || null,
      linkFieldId: f.lookupOptions.linkFieldId || null,
      lookupFieldId: f.lookupOptions.lookupFieldId || null,
    };
  }
  if (f.type === 'formula' && f.options) {
    summary.formula = {
      expression: f.options.expression || null,
    };
  }
  return summary;
}

async function discoverBases() {
  const basesById = new Map();
  const spaces = [];

  try {
    const spaceList = await teableRequest('/space', { method: 'GET', mode: 'read' });
    if (Array.isArray(spaceList)) {
      for (const sp of spaceList) {
        spaces.push({ id: sp.id, name: sp.name });
        try {
          const baseList = await teableRequest(`/space/${encodeURIComponent(sp.id)}/base`, {
            method: 'GET',
            mode: 'read',
          });
          if (Array.isArray(baseList)) {
            for (const b of baseList) {
              basesById.set(b.id, {
                id: b.id,
                name: b.name,
                spaceId: sp.id,
                spaceName: sp.name,
              });
            }
          }
        } catch (err) {
          spaces[spaces.length - 1].baseListError = err.message;
        }
      }
    }
  } catch (err) {
    spaces.push({ error: err.message });
  }

  for (const fallbackBaseId of [config.teableBaseId, config.teableApplicationsBaseId]) {
    if (fallbackBaseId && !basesById.has(fallbackBaseId)) {
      try {
        const b = await teableRequest(`/base/${encodeURIComponent(fallbackBaseId)}`, {
          method: 'GET',
          mode: 'read',
        });
        basesById.set(b.id || fallbackBaseId, {
          id: b.id || fallbackBaseId,
          name: b.name || fallbackBaseId,
          spaceId: b.spaceId || null,
        });
      } catch (err) {
        basesById.set(fallbackBaseId, {
          id: fallbackBaseId,
          name: fallbackBaseId,
          accessError: err.message,
        });
      }
    }
  }

  return { spaces, bases: Array.from(basesById.values()) };
}

async function discoverTableDetails(tableId, tableMeta = {}) {
  const [fieldsRaw, viewsRaw] = await Promise.all([
    teableRequest(`/table/${encodeURIComponent(tableId)}/field`, { method: 'GET', mode: 'read' }),
    teableRequest(`/table/${encodeURIComponent(tableId)}/view`, { method: 'GET', mode: 'read' }),
  ]);

  const fields = Array.isArray(fieldsRaw) ? fieldsRaw.map(summarizeField) : [];
  const views = Array.isArray(viewsRaw)
    ? viewsRaw.map((v) => ({ id: v.id, name: v.name, type: v.type }))
    : [];

  return {
    id: tableId,
    name: tableMeta.name || tableId,
    dbTableName: tableMeta.dbTableName || null,
    views,
    fields,
    relationships: fields.filter((f) => f.type === 'link').map((f) => ({ fieldId: f.id, name: f.name, ...f.link })),
    lookups: fields.filter((f) => f.isLookup).map((f) => ({ fieldId: f.id, name: f.name, ...f.lookup })),
    formulas: fields.filter((f) => f.type === 'formula').map((f) => ({ fieldId: f.id, name: f.name, ...f.formula })),
    attachments: fields.filter((f) => f.type === 'attachment').map((f) => ({ fieldId: f.id, name: f.name })),
  };
}

async function discoverAndSaveSchema() {
  const { spaces, bases } = await discoverBases();
  const discoveredBases = [];

  for (const base of bases) {
    if (base.accessError) {
      discoveredBases.push({ ...base, tables: [] });
      continue;
    }
    try {
      const tableList = await teableRequest(`/base/${encodeURIComponent(base.id)}/table`, {
        method: 'GET',
        mode: 'read',
      });
      const tables = [];
      for (const tbl of Array.isArray(tableList) ? tableList : []) {
        try {
          tables.push(await discoverTableDetails(tbl.id, tbl));
        } catch (err) {
          tables.push({ id: tbl.id, name: tbl.name, accessError: err.message });
        }
      }
      discoveredBases.push({ ...base, tables });
    } catch (err) {
      discoveredBases.push({ ...base, accessError: err.message, tables: [] });
    }
  }

  const knownTableIds = new Set();
  for (const b of discoveredBases) {
    for (const t of b.tables || []) {
      knownTableIds.add(t.id);
    }
  }

  const externalTableIds = new Set();
  for (const b of discoveredBases) {
    for (const t of b.tables || []) {
      for (const rel of t.relationships || []) {
        if (rel.foreignTableId && !knownTableIds.has(rel.foreignTableId)) {
          externalTableIds.add(rel.foreignTableId);
        }
      }
    }
  }

  const linkedExternalTables = [];
  for (const extId of externalTableIds) {
    try {
      linkedExternalTables.push(await discoverTableDetails(extId, { name: extId }));
    } catch (err) {
      linkedExternalTables.push({ id: extId, accessError: err.message });
    }
  }

  const registry = {
    discoveredAt: new Date().toISOString(),
    baseUrl: config.teableBaseUrl,
    spaces,
    bases: discoveredBases,
    linkedExternalTables,
  };

  fs.writeFileSync(REGISTRY_PATH, JSON.stringify(registry, null, 2));
  return registry;
}

function loadSchemaRegistry() {
  if (!fs.existsSync(REGISTRY_PATH)) return null;
  return JSON.parse(fs.readFileSync(REGISTRY_PATH, 'utf8'));
}

module.exports = {
  discoverAndSaveSchema,
  loadSchemaRegistry,
  REGISTRY_PATH,
};
