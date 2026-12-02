import type { SignInProviderConfig } from '@backstage/core-components';
import { githubAuthApiRef } from '@backstage/core-plugin-api';
import { SignInPageBlueprint } from '@backstage/plugin-app-react';

const GITHUB_PROVIDER: SignInProviderConfig = {
  id: 'github-auth-provider',
  title: 'GitHub',
  message: 'Sign in using your GitHub account',
  apiRef: githubAuthApiRef,
};

export const SIGN_IN_PROVIDERS: ('guest' | SignInProviderConfig)[] = [
  GITHUB_PROVIDER,
  'guest',
];

export const devhubSignInPage = SignInPageBlueprint.make({
  params: {
    loader: async () => {
      const { SignInPage } = await import('@backstage/core-components');
      return props => (
        <SignInPage
          {...props}
          title="Sign in to DevHub"
          align="center"
          providers={SIGN_IN_PROVIDERS}
        />
      );
    },
  },
});
