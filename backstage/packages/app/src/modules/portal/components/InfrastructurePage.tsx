import { Content } from '@backstage/core-components';
import { Grid } from '@material-ui/core';
import { PortalAccessCard, PortalInfoListCard } from './PortalCards';

const ENVIRONMENT_PROFILES = [
  {
    primary: 'dev profile (default sandbox)',
    secondary:
      'K3s namespace per service with conservative CPU/memory requests & limits and locked ResourceQuota.',
  },
  {
    primary: 'staging profile',
    secondary:
      'Isolated K3s namespace with standard service requests/limits for pre-release validation.',
  },
  {
    primary: 'Terraform runtime',
    secondary:
      'Containerized hashicorp/terraform:1.17.2 executed with per-service state locking — no raw host Terraform binary required.',
  },
];

const SECURITY_GUARDRAILS = [
  {
    primary: 'Least-privilege cluster access',
    secondary:
      'DevHub Automation API avoids cluster-admin and validates all payloads through Pydantic schemas.',
  },
  {
    primary: 'Namespace isolation',
    secondary:
      'Existing civicpulse namespace workloads and dashboards are never touched, modified, or deleted.',
  },
  {
    primary: 'Automation API endpoints (Week 5–6)',
    secondary:
      'POST /api/v1/infrastructure and DELETE /api/v1/infrastructure/{service_name} with ownership verification.',
  },
];

export function InfrastructurePage() {
  return (
    <Content>
      <Grid container spacing={3}>
        <Grid item xs={12}>
          <PortalAccessCard
            title="Self-Service Infrastructure Provisioning"
            subheader="K3s namespaces, resource quotas & containerized Terraform runner"
            statusState="pending"
            statusText="Week 5–6 Integration Pending (Portal Shell Ready)"
            description="Infrastructure provisioning flows from Backstage templates to the FastAPI Automation API (devhub-automation-api), which runs containerized Terraform against allowed K3s dev and staging profiles."
            actions={[
              {
                label: 'Open Create Application',
                to: '/create',
                variant: 'contained',
              },
              {
                label: 'View Automation API Entity',
                to: '/catalog/default/component/devhub-automation-api',
                variant: 'outlined',
              },
              {
                label: 'View REST API Spec',
                to: '/catalog/default/api/devhub-automation-rest-api',
                variant: 'outlined',
              },
            ]}
          />
        </Grid>
        <Grid item xs={12} md={6}>
          <PortalInfoListCard
            title="Environment Profiles"
            subheader="Pre-approved K3s resource templates"
            items={ENVIRONMENT_PROFILES}
          />
        </Grid>
        <Grid item xs={12} md={6}>
          <PortalInfoListCard
            title="Security & Isolation Controls"
            subheader="Guardrails enforced by devhub-automation-api"
            items={SECURITY_GUARDRAILS}
          />
        </Grid>
      </Grid>
    </Content>
  );
}
