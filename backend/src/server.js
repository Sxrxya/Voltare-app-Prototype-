const express = require('express');
const cors = require('cors');
const helmet = require('helmet');
const rateLimit = require('express-rate-limit');
const { config, validateEnv } = require('./config/env');
const jobsRouter = require('./routes/jobs');
const profileRouter = require('./routes/profile');
const applicationsRouter = require('./routes/applications');
const vciRouter = require('./routes/vci');
const recruitmentAdminRouter = require('./routes/recruitmentAdmin');
const recruitmentNotificationsRouter = require('./routes/recruitmentNotifications');
const teableAdminRouter = require('./routes/teableAdmin');
const { adminRouter } = require('./routes/admin');
const { profilesRouter } = require('./routes/profiles');
const { deviceTokensRouter } = require('./routes/deviceTokens');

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
      methods: ['GET', 'POST', 'PUT', 'PATCH', 'DELETE'],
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
      teableConfigured: Boolean(
        (config.teableReadApiToken || config.teableApiToken) &&
          config.teableTableAppAccounts
      ),
      adminApi: 'firebase_admin_credentials_required',
    });
  });

  app.use('/api', jobsRouter);
  app.use('/api', profileRouter);
  app.use('/api', applicationsRouter);
  app.use('/api', vciRouter);
  app.use('/api', recruitmentAdminRouter);
  app.use('/api', recruitmentNotificationsRouter);
  app.use('/api', teableAdminRouter);
  app.use('/api', profilesRouter);
  app.use('/api', deviceTokensRouter);
  app.use('/api', adminRouter);

  // Redacted error handler — never expose secrets, tokens, or stack traces in responses
  app.use((err, _req, res, _next) => {
    const statusCode =
      Number.isInteger(err?.statusCode) &&
      err.statusCode >= 400 &&
      err.statusCode < 600
        ? err.statusCode
        : 502;
    const errorCode = err?.publicCode || 'UPSTREAM_ERROR';
    console.error(
      '[VOLTARE-BACKEND] Request error:',
      statusCode === 503 ? errorCode : 'Request processing failed.'
    );
    res.status(statusCode).json({
      error: errorCode,
      message:
        err?.publicMessage || (statusCode === 503
          ? 'Server-side Firebase Admin access is not configured.'
          : 'Unable to complete request.'),
    });
  });

  return app;
}

if (require.main === module) {
  validateEnv();
  const app = createApp();
  app.listen(config.port, '0.0.0.0', () => {
    console.log(
      `[VOLTARE-BACKEND] Listening on 0.0.0.0:${config.port} (collection=${config.wixCollection}, Wix writes=disabled)`
    );
  });
}

module.exports = { createApp };
