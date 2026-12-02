# ${{ values.name }}

${{ values.description }}

Generated from the **DevHub Node.js Microservice (Express)** golden-path template.

## Metadata

- **Service Name:** `${{ values.name }}`
- **Owner:** `${{ values.owner }}`
- **Target Environment:** `${{ values.environment }}` (`${{ values.kubernetesNamespace }}`)
- **Runtime:** Node.js 24 (`node:24-alpine`) · Express · Port `8080`
- **Prometheus Metrics:** `${{ values.monitoringEnabled }}`
- **Database Required:** `${{ values.databaseRequired }}`

## Endpoints

| Path | Method | Description |
| --- | --- | --- |
| `/health` | `GET` | Liveness/readiness JSON (`{"status":"ok","service":"${{ values.name }}"}`) |
| `/` | `GET` | Service metadata and endpoint list |
{% if values.monitoringEnabled %}
| `/metrics` | `GET` | Prometheus metrics (`http_requests_total`, `http_request_duration_seconds`, Node.js process metrics) |
{% endif %}

## Local Development

```bash
npm install
npm test
npm start
```

Verify locally:

```bash
curl -s http://localhost:8080/health
{% if values.monitoringEnabled %}
curl -s http://localhost:8080/metrics | head -n 20
{% endif %}
```

## Docker Build & Run

```bash
docker build -t devhub/${{ values.name }}:local .
docker run --rm -p 8080:8080 devhub/${{ values.name }}:local
```

## Kubernetes & CI

- `kubernetes/deployment.yaml` & `kubernetes/service.yaml`: baseline deployment with `/health` probes, non-root `node` UID `1000`, CPU/memory requests & limits.
- `.github/workflows/ci.yaml`: runs syntax checks, `node --test`, and `docker build` on every push/PR to `main`.
- `catalog-info.yaml`: keeps this service indexed in the DevHub Software Catalog.
