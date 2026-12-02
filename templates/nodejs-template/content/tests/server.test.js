'use strict';

const http = require('node:http');
const assert = require('node:assert/strict');
const { after, before, describe, it } = require('node:test');
const { createApp } = require('../src/server');

describe('${{ values.name }} HTTP server', () => {
  let server;
  let baseUrl;

  before(async () => {
    server = http.createServer(createApp());
    await new Promise((resolve) => {
      server.listen(0, '127.0.0.1', resolve);
    });
    const { port } = server.address();
    baseUrl = `http://127.0.0.1:${port}`;
  });

  after(async () => {
    if (!server) {
      return;
    }
    await new Promise((resolve, reject) => {
      server.close((err) => (err ? reject(err) : resolve()));
    });
  });

  it('GET /health returns 200 ok with service identity', async () => {
    const response = await fetch(`${baseUrl}/health`);
    assert.equal(response.status, 200);

    const body = await response.json();
    assert.equal(body.status, 'ok');
    assert.equal(body.service, '${{ values.name }}');
    assert.equal(body.environment, '${{ values.environment }}');
  });

  it('GET / returns service metadata', async () => {
    const response = await fetch(`${baseUrl}/`);
    assert.equal(response.status, 200);

    const body = await response.json();
    assert.equal(body.service, '${{ values.name }}');
    assert.equal(body.language, 'nodejs');
    assert.ok(Array.isArray(body.endpoints));
  });

{% if values.monitoringEnabled %}
  it('GET /metrics exposes Prometheus text exposition format', async () => {
    await fetch(`${baseUrl}/health`);

    const response = await fetch(`${baseUrl}/metrics`);
    assert.equal(response.status, 200);

    const contentType = response.headers.get('content-type') || '';
    assert.match(contentType, /text\/plain/i);

    const metricsText = await response.text();
    assert.match(metricsText, /http_requests_total/);
  });

{% endif %}
  it('returns 404 JSON for unknown routes', async () => {
    const response = await fetch(`${baseUrl}/unknown-route`);
    assert.equal(response.status, 404);

    const body = await response.json();
    assert.equal(body.error, 'Not Found');
  });
});
