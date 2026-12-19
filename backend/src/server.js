const express = require('express');
const cors = require('cors');
const helmet = require('helmet');
const rateLimit = require('express-rate-limit');
const { config, validateEnv } = require('./config/env');
const jobsRouter = require('./routes/jobs');
const profileRouter = require('./routes/profile');
const teableAdminRouter = require('./routes/teableAdmin');

function createApp() {
  const app = express();

  app.use(helmet());
  app.use(
    cors({
      origin(origin, callback) {
        // Mobile native clients (Flutter Dio) send no Origin header
        if (!origin || config.allowedOrigins.includes(origin)) {
          return callback(null, true);
        }
        return callback(new Error('Origin not allowed by CORS'));
      },
      methods: ['GET', 'POST', 'PATCH'],
      allowedHeaders: ['Content-Type', 'Authorization', 'Cache-Control'],
    })
  );

  app.use(
    rateLimit({
      windowMs: 60 * 1000,
      max: 120,
      standardHeaders: true,
      legacyHeaders: false,
    })
  );

  app.use(express.json({ limit: '8mb' }));

  app.get('/health', (_req, res) => {
    res.json({
      status: 'ok',
      mode: 'read_write',
      collection: config.wixCollection,
      firebaseProjectId: config.firebaseProjectId,
      teableConfigured: Boolean(config.teableApiToken && config.teableTableAppAccounts),
    });
  });

  app.use('/api', jobsRouter);
  app.use('/api', profileRouter);
  app.use('/api', teableAdminRouter);

  // Redacted error handler — never expose secrets, tokens, or stack traces in responses
  app.use((err, _req, res, _next) => {
    const safeMessage =
      err && typeof err.message === 'string'
        ? err.message.replace(/IST\.[A-Za-z0-9._-]+/g, '[REDACTED_KEY]')
        : 'Internal server error';
    console.error('[VOLTARE-BACKEND] Request error:', safeMessage);
    res.status(502).json({
      error: 'UPSTREAM_ERROR',
      message: 'Unable to complete request.',
    });
  });

  return app;
}

if (require.main === module) {
  validateEnv();
  const app = createApp();
  app.listen(config.port, '0.0.0.0', () => {
    console.log(
      `[VOLTARE-BACKEND] Listening on 0.0.0.0:${config.port} (collection=${config.wixCollection}, mode=read_only)`
    );
  });
}

module.exports = { createApp };
