import { SignInPage } from '@backstage/core-components';
import {
  createExtensionTester,
  renderInTestApp,
} from '@backstage/frontend-test-utils';
import { screen } from '@testing-library/react';
import { devhubSignInPage, SIGN_IN_PROVIDERS } from './signInPage';

jest.setTimeout(30000);

describe('DevHub GitHub Sign-In Page', () => {
  it('wires the custom SignInPage extension in the app plugin', () => {
    const tester = createExtensionTester(devhubSignInPage);
    expect(tester.snapshot().id).toBe('sign-in-page:test');
  });

  it('renders GitHub OAuth provider and guest fallback cleanly', async () => {
    renderInTestApp(
      <SignInPage
        title="Sign in to DevHub"
        align="center"
        providers={SIGN_IN_PROVIDERS}
        onSignInSuccess={jest.fn()}
      />,
      {
        config: {
          app: { title: 'DevHub' },
          backend: { baseUrl: 'http://localhost:7007' },
        },
      },
    );

    expect(
      await screen.findByText('Sign in to DevHub', {}, { timeout: 15000 }),
    ).toBeInTheDocument();
    expect(screen.getByText('GitHub')).toBeInTheDocument();
    expect(
      screen.getByText('Sign in using your GitHub account'),
    ).toBeInTheDocument();
    expect(screen.getByText('Guest')).toBeInTheDocument();
  });
});
