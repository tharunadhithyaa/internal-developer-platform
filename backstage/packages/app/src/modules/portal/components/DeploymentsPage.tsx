import { Content } from '@backstage/core-components';
import { Grid } from '@material-ui/core';
import { PortalAccessCard, PortalInfoListCard } from './PortalCards';

const GITOPS_ARCHITECTURE = [
  {
    primary: 'Single cluster workload mutator',
    secondary:
      'Argo CD (argocd namespace on K3s node draken) reconciles declarative Kubernetes manifests continuously.',
  },
  {
    primary: 'GitOps repository source of truth',
    secondary:
      'github.com/tharunadhithyaa/devhub-gitops-config stores per-service Deployment, Service, and Application manifests.',
  },
  {
    primary: 'Registered sample workloads',
    secondary:
      'payment-api, inventory-api, and customer-api carry backstage.io/kubernetes-id annotations ready for Week 8 sync.',
  },
];

const MANAGED_SERVICES = [
  {
    primary: 'payment-api (commerce-services)',
    secondary: 'Owned by backend-developers — see /catalog/default/component/payment-api.',
  },
  {
    primary: 'inventory-api (commerce-services)',
    secondary: 'Owned by backend-developers — see /catalog/default/component/inventory-api.',
  },
  {
    primary: 'customer-api (commerce-services)',
    secondary: 'Owned by backend-developers — see /catalog/default/component/customer-api.',
  },
];

export function DeploymentsPage() {
  return (
    <Content>
      <Grid container spacing={3}>
        <Grid item xs={12}>
          <PortalAccessCard
            title="Argo CD GitOps Delivery"
            subheader="Cluster draken (argocd namespace) -> localhost:8081 via port-forward"
            statusState="ok"
            statusText="Argo CD Control Plane Ready (Week 8 Automated Sync)"
            description="Start the local Kubernetes port-forward below before opening Argo CD in your browser. Automated App-of-Apps manifest commits from devhub-automation-api will wire into this view in Week 8."
            command="kubectl port-forward svc/argocd-server -n argocd 8081:443"
            actions={[
              {
                label: 'Open Argo CD (:8081)',
                to: 'https://localhost:8081',
                variant: 'contained',
              },
              {
                label: 'GitOps Config Repo',
                to: 'https://github.com/tharunadhithyaa/devhub-gitops-config',
                variant: 'outlined',
              },
              {
                label: 'Browse Catalog Services',
                to: '/catalog',
                variant: 'outlined',
              },
            ]}
          />
        </Grid>
        <Grid item xs={12} md={6}>
          <PortalInfoListCard
            title="GitOps Pipeline Design"
            subheader="Declarative continuous delivery"
            items={GITOPS_ARCHITECTURE}
          />
        </Grid>
        <Grid item xs={12} md={6}>
          <PortalInfoListCard
            title="Tracked Application Entities"
            subheader="Pre-registered in DevHub Software Catalog"
            items={MANAGED_SERVICES}
          />
        </Grid>
      </Grid>
    </Content>
  );
}
