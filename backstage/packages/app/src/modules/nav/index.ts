import { createFrontendModule } from '@backstage/frontend-plugin-api';
import { SidebarContent } from './Sidebar';
import { devhubIconBundle } from './icons';

export const navModule = createFrontendModule({
  pluginId: 'app',
  extensions: [SidebarContent, devhubIconBundle],
});
