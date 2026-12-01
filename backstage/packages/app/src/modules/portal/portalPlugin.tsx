import {
  createFrontendPlugin,
  createRouteRef,
  PageBlueprint,
} from '@backstage/frontend-plugin-api';
import StorageIcon from '@material-ui/icons/Storage';
import LayersIcon from '@material-ui/icons/Layers';
import TimelineIcon from '@material-ui/icons/Timeline';

export const infrastructureRouteRef = createRouteRef();
export const deploymentsRouteRef = createRouteRef();
export const monitoringRouteRef = createRouteRef();

const infrastructurePage = PageBlueprint.make({
  name: 'infrastructure',
  params: {
    path: '/infrastructure',
    title: 'Infrastructure',
    icon: <StorageIcon fontSize="inherit" />,
    routeRef: infrastructureRouteRef,
    loader: () =>
      import('./components/InfrastructurePage').then(m => (
        <m.InfrastructurePage />
      )),
  },
});

const deploymentsPage = PageBlueprint.make({
  name: 'deployments',
  params: {
    path: '/deployments',
    title: 'Deployments',
    icon: <LayersIcon fontSize="inherit" />,
    routeRef: deploymentsRouteRef,
    loader: () =>
      import('./components/DeploymentsPage').then(m => <m.DeploymentsPage />),
  },
});

const monitoringPage = PageBlueprint.make({
  name: 'monitoring',
  params: {
    path: '/monitoring',
    title: 'Monitoring',
    icon: <TimelineIcon fontSize="inherit" />,
    routeRef: monitoringRouteRef,
    loader: () =>
      import('./components/MonitoringPage').then(m => <m.MonitoringPage />),
  },
});

export const devhubPortalPlugin = createFrontendPlugin({
  pluginId: 'devhub',
  extensions: [infrastructurePage, deploymentsPage, monitoringPage],
});
