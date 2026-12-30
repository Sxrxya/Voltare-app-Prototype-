const crypto = require('node:crypto');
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
const { sessionsRouter } = require('./routes/sessions');
const accountRouter = require('./routes/account');
const accountDeletionsRouter = require('./routes/accountDeletions');

function createApp() {
  const app = express();
  app.set('trust proxy', 1);

  app.use((req, res, next) => {
    const requestId =
      String(req.headers['x-request-id'] || '').trim() || crypto.randomUUID();
    req.requestId = requestId;
    res.set('X-Request-Id', requestId);
    next();
  });

  app.use(helmet());
  app.use(
    cors({
      origin(origin, callback) {
        // Mobile native clients (Flutter Dio) send no Origin header
        if (!origin || config.allowedOrigins.includes(origin)) {
          return callback(null, true);
        }
        return callback(Object.assign(new Error('Origin not allowed by CORS'),{statusCode:403,publicCode:'ORIGIN_DENIED'}));
      },
      methods: ['GET', 'POST', 'PUT', 'PATCH', 'DELETE'],
      allowedHeaders: [
        'Content-Type',
        'Authorization',
        'Cache-Control',
        'X-Voltare-Session-Id',
        'X-Request-Id',
      ],
      exposedHeaders: ['Content-Disposition'],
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

  const authRateLimiter = rateLimit({
    windowMs: 60 * 1000,
    max: 30,
    standardHeaders: true,
    legacyHeaders: false,
    message: {
      error: 'RATE_LIMITED',
      message: 'Too many authentication requests. Please try again shortly.',
    },
  });

  app.use(express.json({ limit: '8mb' }));

  app.get('/health', (_req, res) => {
    if (config.nodeEnv === 'production') {
      return res.json({ status: 'ok' });
    }
    return res.json({
      status: 'ok',
      mode: 'read_write',
    });
  });

  app.use('/api/auth', authRateLimiter);
  app.use('/api', require('./routes/portal'));
  app.use('/api', jobsRouter);
  app.use('/api', profileRouter);
  app.use('/api', applicationsRouter);
  app.use('/api', vciRouter);
  app.use('/api', recruitmentAdminRouter);
  app.use('/api', recruitmentNotificationsRouter);
  app.use('/api', teableAdminRouter);
  app.use('/api', profilesRouter);
  app.use('/api', deviceTokensRouter);
  app.use('/api', sessionsRouter);
  app.use('/api', accountRouter);
  app.use('/api', accountDeletionsRouter);
  app.use('/api', adminRouter);
  app.use('/api', require('./routes/administrators'));
  app.use('/api', require('./routes/humanResources'));

  // Redacted error handler — never expose secrets, tokens, or stack traces in responses
  app.use((err, req, res, _next) => {
    const statusCode =
      Number.isInteger(err?.statusCode) &&
      err.statusCode >= 400 &&
      err.statusCode < 600
        ? err.statusCode
        : 502;
    const errorCode = err?.publicCode || 'UPSTREAM_ERROR';
    require('./services/requestErrors').logFailure(err,req,res.locals.failureStage);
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
  const redis = require('./services/redis');
  redis.start();
  require('./services/vciRelease').start();
  const server = app.listen(config.port, '0.0.0.0', () => {
    console.log(
      `[VOLTARE-BACKEND] Listening on 0.0.0.0:${config.port} (collection=${config.wixCollection}, Wix writes=admin)`
    );
  });
  server.requestTimeout = 30000;
  server.headersTimeout = 35000;

  const shutdown = (signal) => {
    console.log(`[VOLTARE-BACKEND] Received ${signal}, shutting down gracefully...`);
    server.close(() => {redis.close().finally(()=>process.exit(0));});
    setTimeout(() => process.exit(1), 10000).unref();
  };
  process.on('SIGTERM', () => shutdown('SIGTERM'));
  process.on('SIGINT', () => shutdown('SIGINT'));
}

module.exports = { createApp };
