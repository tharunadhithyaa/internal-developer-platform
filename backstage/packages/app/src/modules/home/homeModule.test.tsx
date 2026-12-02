import { HomePageWidgetBlueprint } from '@backstage/plugin-home-react/alpha';
import {
  createExtensionTester,
  renderInTestApp,
} from '@backstage/frontend-test-utils';
import { screen } from '@testing-library/react';
import {
  DevHubGettingStartedContent,
  gettingStartedWidget,
  homeModule,
} from './homeModule';

jest.setTimeout(30000);

describe('DevHub Home Module', () => {
  it('targets the built-in home plugin', () => {
    expect(homeModule.pluginId).toBe('home');
  });

  it('registers GettingStarted widget metadata cleanly', () => {
    const tester = createExtensionTester(gettingStartedWidget);
    const widget = tester.get(HomePageWidgetBlueprint.dataRefs.widget);

    expect(widget.name).toBe('GettingStarted');
    expect(widget.title).toBe('Getting Started with DevHub');
  });

  it('renders DevHub onboarding workflows and portal workspace links', async () => {
    renderInTestApp(<DevHubGettingStartedContent />);

    expect(
      await screen.findByText('Welcome to DevHub', {}, { timeout: 15000 }),
    ).toBeInTheDocument();
    expect(
      screen.getByRole('link', { name: 'Software Catalog' }),
    ).toHaveAttribute('href', '/catalog');
    expect(
      screen.getByRole('link', { name: 'Create Application' }),
    ).toHaveAttribute('href', '/create');
    expect(
      screen.getByRole('link', { name: 'Infrastructure' }),
    ).toHaveAttribute('href', '/infrastructure');
    expect(
      screen.getByRole('link', { name: 'Deployments (Argo CD)' }),
    ).toHaveAttribute('href', '/deployments');
    expect(
      screen.getByRole('link', { name: 'Monitoring (Grafana)' }),
    ).toHaveAttribute('href', '/monitoring');
  });
});
