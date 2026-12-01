import { createFrontendModule } from '@backstage/frontend-plugin-api';
import { devhubSignInPage } from './signInPage';

export const authModule = createFrontendModule({
  pluginId: 'app',
  extensions: [devhubSignInPage],
});
