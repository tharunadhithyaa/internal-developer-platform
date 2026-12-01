import { Content } from '@backstage/core-components';
import { Grid } from '@material-ui/core';
import { PortalAccessCard, PortalInfoListCard } from './PortalCards';

const PROMETHEUS_TARGETS = [
  {
    primary: 'Shared kube-prometheus-stack (monitoring namespace)',
    secondary:
      'Auto-discovers additive devhub-* ServiceMonitor resources across namespaces (serviceMonitorSelector: {}).',
  },
  {
    primary: 'Grafana dashboard sidecar',
    secondary:
      'Automatically loads ConfigMaps labeled grafana_dashboard=1 into shared Grafana without duplicating workloads.',
  },
  {
    primary: 'Strict civicpulse separation',
    secondary:
      'All DevHub metrics and dashboards use dedicated devhub-* names and never modify civicpulse resources.',
  },
];

const PLANNED_DASHBOARDS = [
  {
    primary: 'DevHub Platform & Automation API Metrics (Week 9)',
    secondary:
      'Request rate, error ratio, latency (RED metrics), and Terraform job outcomes exported from devhub-automation-api.',
  },
  {
    primary: 'Microservice Health & Saturation (Week 9)',
    secondary:
      'Golden-path /metrics scraping for Node.js (Express) and Python (FastAPI) scaffolded services.',
  },
  {
    primary: 'Portal Telemetry Isolation',
    secondary:
      'Access Grafana strictly over localhost:3001 port-forward so Backstage remains uninterrupted on port 3000.',
  },
];

export function MonitoringPage() {
  return (
    <Content>
      <Grid container spacing={3}>
        <Grid item xs={12}>
          <PortalAccessCard
            title="Shared Prometheus & Grafana Observability"
            subheader="Cluster draken (monitoring namespace) -> localhost:3001 via port-forward"
            statusState="ok"
            statusText="Shared Monitoring Stack Ready (Week 9 Dashboards Pending)"
            description="DevHub reuses the cluster's kube-prometheus-stack via additive-only devhub-* ServiceMonitors and Grafana dashboards. Run the port-forward command on port 3001 (avoiding Backstage on 3000) to open Grafana."
            command="kubectl port-forward svc/kube-prometheus-stack-grafana -n monitoring 3001:80"
            actions={[
              {
                label: 'Open Grafana (:3001)',
                to: 'http://localhost:3001',
                variant: 'contained',
              },
              {
                label: 'Inspect DevHub Portal Entity',
                to: '/catalog/default/component/devhub-portal',
                variant: 'outlined',
              },
            ]}
          />
        </Grid>
        <Grid item xs={12} md={6}>
          <PortalInfoListCard
            title="Metrics & Dashboard Discovery"
            subheader="Shared monitoring namespace configuration"
            items={PROMETHEUS_TARGETS}
          />
        </Grid>
        <Grid item xs={12} md={6}>
          <PortalInfoListCard
            title="Week 9 Observability Deliverables"
            subheader="Additive devhub-* instrumentation"
            items={PLANNED_DASHBOARDS}
          />
        </Grid>
      </Grid>
    </Content>
  );
}
