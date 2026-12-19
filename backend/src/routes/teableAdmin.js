const express = require('express');
const { requireFirebaseAuth, requireAdminOrRecruiter } = require('../middleware/auth');
const {
  discoverAndSaveSchema,
  loadSchemaRegistry,
} = require('../services/teable/teableDiscovery');

const router = express.Router();

router.get(
  '/admin/teable/schema',
  requireFirebaseAuth,
  requireAdminOrRecruiter,
  async (req, res, next) => {
    try {
      const refresh = req.query.refresh === 'true';
      const registry = refresh ? await discoverAndSaveSchema() : loadSchemaRegistry() || (await discoverAndSaveSchema());
      return res.json({ registry });
    } catch (err) {
      return next(err);
    }
  }
);

module.exports = router;
