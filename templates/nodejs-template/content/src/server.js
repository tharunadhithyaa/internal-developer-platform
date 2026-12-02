'use strict';

const http = require('node:http');
const express = require('express');
{% if values.monitoringEnabled %}
const promClient = require('prom-client');
{% endif %}

const SERVICE_NAME = '${{ values.name }}';
const SERVICE_DESCRIPTION = ${{ values.description | dump }};
const ENVIRONMENT = '${{ values.environment }}';
const DEFAULT_PORT = 8080;
const MONITORING_ENABLED = ${{ values.monitoringEnabled }};
const DATABASE_REQUIRED = ${{ values.databaseRequired }};

/**
 * Builds runtime health metadata without opening blocking external connections.
 */
function buildHealthPayload() {
  const payload = {
    status: 'ok',
    service: SERVICE_NAME,
    environment: ENVIRONMENT,
    uptimeSeconds: Math.floor(process.uptime()),
  };

  if (DATABASE_REQUIRED) {
    payload.database = {
      required: true,
      configured: Boolean(process.env.DATABASE_URL),
    };
  }

  return payload;
}

{% if values.monitoringEnabled %}
/**
 * Registers default Node.js process metrics and HTTP RED metrics on an isolated
 * Registry instance so unit tests can instantiate multiple apps safely.
 */
function configureMetrics(app) {
  const register = new promClient.Registry();
  promClient.collectDefaultMetrics({
    register,
    prefix: 'devhub_service_',
  });

  const httpRequestsTotal = new promClient.Counter({
    name: 'http_requests_total',
    help: 'Total count of HTTP requests handled by this microservice',
    labelNames: ['method', 'route', 'status_code'],
    registers: [register],
  });

  const httpRequestDurationSeconds = new promClient.Histogram({
    name: 'http_request_duration_seconds',
    help: 'Duration of HTTP requests in seconds',
    labelNames: ['method', 'route', 'status_code'],
    buckets: [0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1, 2.5],
    registers: [register],
  });

  app.use((req, res, next) => {
    const startNs = process.hrtime.bigint();
    res.on('finish', () => {
      const routeLabel = req.route?.path ? `${req.baseUrl}${req.route.path}` : req.path;
      const labels = {
        method: req.method,
        route: routeLabel,
        status_code: String(res.statusCode),
      };
      const elapsedSeconds = Number(process.hrtime.bigint() - startNs) / 1e9;
      httpRequestsTotal.inc(labels);
      httpRequestDurationSeconds.observe(labels, elapsedSeconds);
    });
    next();
  });

  app.get('/metrics', async (_req, res, next) => {
    try {
      res.set('Content-Type', register.contentType);
      res.status(200).send(await register.metrics());
    } catch (err) {
      next(err);
    }
  });
}

{% endif %}
/**
 * Creates a configured Express application with health, metadata, optional
 * Prometheus /metrics instrumentation, and uniform JSON error responses.
 */
function createApp() {
  const app = express();
  app.disable('x-powered-by');
  app.use(express.json({ limit: '256kb' }));

{% if values.monitoringEnabled %}
  configureMetrics(app);

{% endif %}
  app.get('/health', (_req, res) => {
    res.status(200).json(buildHealthPayload());
  });

  app.get('/', (_req, res) => {
    const endpoints = ['/health', '/'];
    if (MONITORING_ENABLED) {
      endpoints.push('/metrics');
    }

    res.status(200).json({
      service: SERVICE_NAME,
      description: SERVICE_DESCRIPTION,
      language: 'nodejs',
      environment: ENVIRONMENT,
      endpoints,
    });
  });

  app.use((req, res) => {
    res.status(404).json({
      error: 'Not Found',
      path: req.originalUrl,
    });
  });

  // eslint-disable-next-line no-unused-vars
  app.use((err, _req, res, _next) => {
    const statusCode = Number.isInteger(err?.statusCode) ? err.statusCode : 500;
    console.error(
      JSON.stringify({
        level: 'error',
        service: SERVICE_NAME,
        message: err?.message || 'Internal Server Error',
      }),
    );
    res.status(statusCode).json({
      error: statusCode >= 500 ? 'Internal Server Error' : err.message,
    });
  });

  return app;
}

/**
 * Binds the HTTP server on 0.0.0.0 and installs SIGTERM/SIGINT shutdown hooks.
 */
function startServer(port = Number(process.env.PORT) || DEFAULT_PORT) {
  const app = createApp();
  const server = http.createServer(app);

  server.listen(port, '0.0.0.0', () => {
    const address = server.address();
    const boundPort = typeof address === 'object' && address ? address.port : port;
    console.log(
      JSON.stringify({
        level: 'info',
        event: 'server_started',
        service: SERVICE_NAME,
        environment: ENVIRONMENT,
        port: boundPort,
      }),
    );
  });

  const shutdown = (signal) => {
    console.log(
      JSON.stringify({
        level: 'info',
        event: 'server_stopping',
        service: SERVICE_NAME,
        signal,
      }),
    );
    server.close((err) => {
      if (err) {
        console.error(JSON.stringify({ level: 'error', message: err.message }));
        process.exit(1);
      }
      process.exit(0);
    });
  };

  process.once('SIGTERM', () => shutdown('SIGTERM'));
  process.once('SIGINT', () => shutdown('SIGINT'));

  return server;
}

if (require.main === module) {
  startServer();
}

module.exports = {
  createApp,
  startServer,
};
