import { FormEvent, useCallback, useEffect, useRef, useState } from 'react';
import { Content, InfoCard } from '@backstage/core-components';
import { discoveryApiRef, fetchApiRef, useApi } from '@backstage/core-plugin-api';
import {
  Box,
  Button,
  Grid,
  List,
  ListItem,
  ListItemText,
  MenuItem,
  TextField,
  Typography,
} from '@material-ui/core';
import { PortalAccessCard, PortalInfoListCard } from './PortalCards';

interface AutomationHealth {
  status: string;
  service: string;
  version: string;
  terraformImage: string;
  terraformMode: string;
}

interface AutomationJob {
  job_id: string;
  action: 'provision' | 'destroy';
  status: string;
  application: string;
  environment: 'development' | 'testing';
  namespace: string;
  resource_profile: 'small' | 'medium' | 'large';
  owner: string;
  message: string;
}

const ENVIRONMENT_PROFILES = [
  {
    primary: 'development profile (default sandbox)',
    secondary:
      'Isolated <app>-dev K3s namespace with bounded CPU/memory requests & limits and ResourceQuota guardrails.',
  },
  {
    primary: 'testing profile',
    secondary:
      'Isolated <app>-testing K3s namespace for integration validation with strict quota isolation.',
  },
  {
    primary: 'Terraform runtime',
    secondary:
      'Containerized hashicorp/terraform:1.17.2 executed with POSIX flock state locking — dry-run in Week 5, live HCL in Week 6.',
  },
];

const SECURITY_GUARDRAILS = [
  {
    primary: 'Least-privilege cluster access',
    secondary:
      'DevHub Automation API rejects unknown payload keys (extra="forbid") and never exposes cluster-admin credentials.',
  },
  {
    primary: 'Namespace isolation',
    secondary:
      'Reserved cluster names (civicpulse, argocd, monitoring, kube-system, devhub, postgres) and production are blocked.',
  },
  {
    primary: 'Automation API endpoints (Week 5)',
    secondary:
      'POST /api/v1/environments, GET /api/v1/environments, and ownership-verified DELETE /api/v1/environments/{app}/{env}.',
  },
];

const DEFAULT_OWNER = 'group:default/backend-developers';

export function InfrastructurePage() {
  const discoveryApi = useApi(discoveryApiRef);
  const fetchApi = useApi(fetchApiRef);

  const [health, setHealth] = useState<AutomationHealth | null>(null);
  const [jobs, setJobs] = useState<AutomationJob[]>([]);
  const [statusError, setStatusError] = useState<string | null>(null);
  const [submitting, setSubmitting] = useState(false);
  const [feedback, setFeedback] = useState<string | null>(null);

  const [application, setApplication] = useState('');
  const [environment, setEnvironment] = useState<'development' | 'testing'>('development');
  const [resourceProfile, setResourceProfile] = useState<'small' | 'medium' | 'large'>('small');
  const [owner, setOwner] = useState(DEFAULT_OWNER);
  const mountedRef = useRef(true);

  useEffect(() => {
    mountedRef.current = true;
    return () => {
      mountedRef.current = false;
    };
  }, []);

  const loadAutomationState = useCallback(async () => {
    try {
      const proxyBase = await discoveryApi.getBaseUrl('proxy');
      const healthRes = await fetchApi.fetch(`${proxyBase}/automation-api/health`);
      if (!healthRes.ok) {
        throw new Error(`HTTP ${healthRes.status}`);
      }
      const healthJson = (await healthRes.json()) as AutomationHealth;
      if (!mountedRef.current) return;
      setHealth(healthJson);

      const jobsRes = await fetchApi.fetch(
        `${proxyBase}/automation-api/api/v1/environments?limit=10`,
      );
      if (jobsRes.ok && mountedRef.current) {
        const jobsJson = (await jobsRes.json()) as { items?: AutomationJob[] };
        setJobs(jobsJson.items ?? []);
      }
      if (mountedRef.current) {
        setStatusError(null);
      }
    } catch {
      if (!mountedRef.current) return;
      setHealth(null);
      setStatusError(
        'Automation API offline on :8000 — start it with: bash scripts/start-automation-api.sh',
      );
    }
  }, [discoveryApi, fetchApi]);

  useEffect(() => {
    void loadAutomationState();
  }, [loadAutomationState]);

  const handleProvision = async (event: FormEvent) => {
    event.preventDefault();
    setSubmitting(true);
    setFeedback(null);
    try {
      const proxyBase = await discoveryApi.getBaseUrl('proxy');
      const res = await fetchApi.fetch(`${proxyBase}/automation-api/api/v1/environments`, {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'X-DevHub-Owner': owner,
        },
        body: JSON.stringify({
          application: application.trim(),
          environment,
          resource_profile: resourceProfile,
          owner: owner.trim(),
        }),
      });
      const body = (await res.json()) as Partial<AutomationJob> & { detail?: unknown };
      if (!res.ok) {
        setFeedback(`Rejected (${res.status}): ${JSON.stringify(body.detail ?? body)}`);
      } else {
        setFeedback(`Job ${body.job_id} (${body.status}): ${body.namespace}`);
        setApplication('');
        await loadAutomationState();
      }
    } catch (err) {
      setFeedback(`Request failed: ${String(err)}`);
    } finally {
      setSubmitting(false);
    }
  };

  const handleDestroy = async (job: AutomationJob) => {
    setFeedback(null);
    try {
      const proxyBase = await discoveryApi.getBaseUrl('proxy');
      const res = await fetchApi.fetch(
        `${proxyBase}/automation-api/api/v1/environments/${encodeURIComponent(job.application)}/${encodeURIComponent(job.environment)}`,
        {
          method: 'DELETE',
          headers: { 'X-DevHub-Owner': job.owner },
        },
      );
      const body = (await res.json()) as Partial<AutomationJob> & { detail?: unknown };
      if (!res.ok) {
        setFeedback(`Delete rejected (${res.status}): ${JSON.stringify(body.detail ?? body)}`);
      } else {
        setFeedback(`Destroyed ${job.namespace} (job ${body.job_id})`);
        await loadAutomationState();
      }
    } catch (err) {
      setFeedback(`Delete failed: ${String(err)}`);
    }
  };

  const isOnline = health?.status === 'ok';
  const statusText = isOnline
    ? `Automation API Online (${health.terraformMode} · ${health.terraformImage})`
    : statusError ?? 'Checking Automation API status...';

  return (
    <Content>
      <Grid container spacing={3}>
        <Grid item xs={12}>
          <PortalAccessCard
            title="Self-Service Infrastructure Provisioning"
            subheader="K3s namespaces, resource quotas & containerized Terraform runner"
            statusState={isOnline ? 'ok' : 'pending'}
            statusText={statusText}
            description="Infrastructure provisioning flows through the FastAPI Automation API (devhub-automation-api) behind Backstage's /api/proxy/automation-api route using Pydantic guardrails and serialized locking."
            command="bash scripts/start-automation-api.sh"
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
          <InfoCard
            title="Provision Sandbox Environment (Dry-Run)"
            subheader="Enforces DNS naming, reserved-namespace blocks, and quota profiles"
          >
            <form onSubmit={handleProvision}>
              <Grid container spacing={2}>
                <Grid item xs={12}>
                  <TextField
                    fullWidth
                    required
                    size="small"
                    variant="outlined"
                    label="Application Name"
                    placeholder="e.g. orders-api"
                    value={application}
                    onChange={e => setApplication(e.target.value)}
                  />
                </Grid>
                <Grid item xs={12} sm={6}>
                  <TextField
                    fullWidth
                    select
                    size="small"
                    variant="outlined"
                    label="Environment"
                    value={environment}
                    onChange={e =>
                      setEnvironment(e.target.value as 'development' | 'testing')
                    }
                  >
                    <MenuItem value="development">development</MenuItem>
                    <MenuItem value="testing">testing</MenuItem>
                  </TextField>
                </Grid>
                <Grid item xs={12} sm={6}>
                  <TextField
                    fullWidth
                    select
                    size="small"
                    variant="outlined"
                    label="Resource Profile"
                    value={resourceProfile}
                    onChange={e =>
                      setResourceProfile(e.target.value as 'small' | 'medium' | 'large')
                    }
                  >
                    <MenuItem value="small">small (100m / 128Mi)</MenuItem>
                    <MenuItem value="medium">medium (250m / 256Mi)</MenuItem>
                    <MenuItem value="large">large (500m / 512Mi)</MenuItem>
                  </TextField>
                </Grid>
                <Grid item xs={12}>
                  <TextField
                    fullWidth
                    required
                    size="small"
                    variant="outlined"
                    label="Owner Entity Ref"
                    value={owner}
                    onChange={e => setOwner(e.target.value)}
                  />
                </Grid>
                <Grid item xs={12}>
                  <Box display="flex">
                    <Button
                      type="submit"
                      color="primary"
                      variant="contained"
                      style={{ marginRight: 8 }}
                      disabled={submitting || !isOnline}
                    >
                      {submitting ? 'Submitting...' : 'Provision Environment'}
                    </Button>
                    <Button variant="outlined" onClick={() => void loadAutomationState()}>
                      Refresh Status
                    </Button>
                  </Box>
                </Grid>
                {feedback && (
                  <Grid item xs={12}>
                    <Typography variant="body2" color="textSecondary">
                      {feedback}
                    </Typography>
                  </Grid>
                )}
              </Grid>
            </form>
          </InfoCard>
        </Grid>

        <Grid item xs={12} md={6}>
          <InfoCard
            title="Recent Provisioning Jobs"
            subheader="Audit history from devhub-automation-api"
          >
            {jobs.length === 0 ? (
              <Typography variant="body2" color="textSecondary">
                No environment jobs recorded yet.
              </Typography>
            ) : (
              <List dense disablePadding>
                {jobs.map(job => (
                  <ListItem key={job.job_id} disableGutters>
                    <ListItemText
                      primary={`${job.namespace} (${job.action} · ${job.status})`}
                      secondary={`${job.resource_profile} · ${job.owner}`}
                    />
                    {job.action === 'provision' && job.status === 'succeeded' && (
                      <Button
                        size="small"
                        color="secondary"
                        variant="outlined"
                        onClick={() => void handleDestroy(job)}
                      >
                        Destroy
                      </Button>
                    )}
                  </ListItem>
                ))}
              </List>
            )}
          </InfoCard>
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
