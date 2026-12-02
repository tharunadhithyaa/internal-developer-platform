import { createFrontendModule } from '@backstage/frontend-plugin-api';
import { HomePageWidgetBlueprint } from '@backstage/plugin-home-react/alpha';
import { MarkdownContent } from '@backstage/core-components';

const content = `
### Welcome to DevHub

DevHub is your self-service Internal Developer Platform — unifying software catalog discovery, golden-path scaffolding, Terraform infrastructure provisioning, GitOps delivery, and observability.

#### Core Workflows

- **Explore the Catalog** — Browse services (\`payment-api\`, \`inventory-api\`, \`customer-api\`, \`devhub-portal\`, \`devhub-automation-api\`), APIs, and team ownership in the [Software Catalog](/catalog)
- **Create Something New** — Scaffold a standardized Node.js or Python microservice from [Create Application](/create)
- **Inspect Platform Docs** — View architecture and engineering documentation in [TechDocs](/docs)
- **Portal Workspaces** — Dedicated views for [Infrastructure](/infrastructure), [Deployments (Argo CD)](/deployments), and [Monitoring (Grafana)](/monitoring)

#### Platform Repositories

- [DevHub Portal & Automation Repo](https://github.com/tharunadhithyaa/internal-developer-platform)
- [DevHub GitOps Config Repo](https://github.com/tharunadhithyaa/devhub-gitops-config)
- [DevHub Platform System Entity](/catalog/default/system/devhub-platform)
`;

export function DevHubGettingStartedContent() {
  return <MarkdownContent content={content} />;
}

export const gettingStartedWidget = HomePageWidgetBlueprint.make({
  name: 'getting-started',
  params: {
    name: 'GettingStarted',
    title: 'Getting Started with DevHub',
    description:
      'Quick-start workflows and links for the DevHub Internal Developer Platform',
    components: async () => ({
      Content: DevHubGettingStartedContent,
    }),
  },
});

export const homeModule = createFrontendModule({
  pluginId: 'home',
  extensions: [gettingStartedWidget],
});
