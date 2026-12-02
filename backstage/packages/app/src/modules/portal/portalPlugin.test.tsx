import { renderInTestApp, renderTestApp } from '@backstage/frontend-test-utils';
import { screen } from '@testing-library/react';
import { InfrastructurePage } from './components/InfrastructurePage';
import { DeploymentsPage } from './components/DeploymentsPage';
import { MonitoringPage } from './components/MonitoringPage';
import { devhubPortalPlugin } from './portalPlugin';

jest.setTimeout(30000);

const WAIT_OPTS = { timeout: 15000 };

describe('DevHub Portal Plugin & Pages', () => {
  it('renders Infrastructure page with environment profiles and guardrails', async () => {
    renderInTestApp(<InfrastructurePage />);

    expect(
      await screen.findByText(
        'Self-Service Infrastructure Provisioning',
        {},
        WAIT_OPTS,
      ),
    ).toBeInTheDocument();
    expect(screen.getByText('Environment Profiles')).toBeInTheDocument();
    expect(
      screen.getByText('dev profile (default sandbox)'),
    ).toBeInTheDocument();
    expect(
      screen.getByRole('button', { name: 'Open Create Application' }),
    ).toHaveAttribute('href', '/create');
  });

  it('renders Deployments page with Argo CD port-forward command and services', async () => {
    renderInTestApp(<DeploymentsPage />);

    expect(
      await screen.findByText('Argo CD GitOps Delivery', {}, WAIT_OPTS),
    ).toBeInTheDocument();
    expect(
      await screen.findByText(
        /kubectl port-forward svc\/argocd-server -n argocd/,
        {},
        WAIT_OPTS,
      ),
    ).toBeInTheDocument();
    expect(
      screen.getByText('payment-api (commerce-services)'),
    ).toBeInTheDocument();
  });

  it('renders Monitoring page with Grafana port-forward command and roadmap', async () => {
    renderInTestApp(<MonitoringPage />);

    expect(
      await screen.findByText(
        'Shared Prometheus & Grafana Observability',
        {},
        WAIT_OPTS,
      ),
    ).toBeInTheDocument();
    expect(
      await screen.findByText(
        /kubectl port-forward svc\/kube-prometheus-stack-grafana -n monitoring/,
        {},
        WAIT_OPTS,
      ),
    ).toBeInTheDocument();
  });

  it('mounts Infrastructure route cleanly via ReactRouterV6PageRouter', async () => {
    renderTestApp({
      features: [devhubPortalPlugin],
      initialRouteEntries: ['/infrastructure'],
    });

    expect(
      await screen.findByText(
        'Self-Service Infrastructure Provisioning',
        {},
        WAIT_OPTS,
      ),
    ).toBeInTheDocument();
  });
});
