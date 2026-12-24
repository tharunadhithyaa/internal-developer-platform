import { renderInTestApp, renderTestApp } from '@backstage/frontend-test-utils';
import { FetchApi, fetchApiRef } from '@backstage/core-plugin-api';
import { screen } from '@testing-library/react';
import { InfrastructurePage } from './components/InfrastructurePage';
import { DeploymentsPage } from './components/DeploymentsPage';
import { MonitoringPage } from './components/MonitoringPage';
import { devhubPortalPlugin } from './portalPlugin';

jest.setTimeout(30000);

const WAIT_OPTS = { timeout: 15000 };

function createMockFetchApi(online: boolean): FetchApi {
  return {
    fetch: jest.fn(async (input: URL | RequestInfo) => {
      const url = typeof input === 'string' ? input : input.toString();
      if (!online) {
        throw new Error('ECONNREFUSED');
      }
      if (url.endsWith('/health')) {
        return {
          ok: true,
          status: 200,
          json: async () => ({
            status: 'ok',
            service: 'devhub-automation-api',
            version: '0.1.0',
            terraformImage: 'hashicorp/terraform:1.17.2',
            terraformMode: 'dry-run',
          }),
        } as unknown as Response;
      }
      return {
        ok: true,
        status: 200,
        json: async () => ({ items: [], total: 0 }),
      } as unknown as Response;
    }),
  };
}

describe('DevHub Portal Plugin & Pages', () => {
  it('renders Infrastructure page with live Automation API status and profiles', async () => {
    renderInTestApp(<InfrastructurePage />, {
      apis: [[fetchApiRef, createMockFetchApi(true)]],
    });

    expect(
      await screen.findByText(
        /Automation API Online \(dry-run · hashicorp\/terraform:1\.17\.2\)/,
        {},
        WAIT_OPTS,
      ),
    ).toBeInTheDocument();
    expect(
      screen.getByText('Self-Service Infrastructure Provisioning'),
    ).toBeInTheDocument();
    expect(screen.getByText('Environment Profiles')).toBeInTheDocument();
    expect(
      screen.getByText('development profile (default sandbox)'),
    ).toBeInTheDocument();
    expect(
      screen.getByRole('button', { name: 'Open Create Application' }),
    ).toHaveAttribute('href', '/create');
  });

  it('shows graceful offline message when Automation API is unreachable', async () => {
    renderInTestApp(<InfrastructurePage />, {
      apis: [[fetchApiRef, createMockFetchApi(false)]],
    });

    expect(
      await screen.findByText(
        /Automation API offline on :8000/,
        {},
        WAIT_OPTS,
      ),
    ).toBeInTheDocument();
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
