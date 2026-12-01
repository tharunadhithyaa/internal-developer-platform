import { ReactNode } from 'react';
import {
  CodeSnippet,
  InfoCard,
  LinkButton,
  StatusOK,
  StatusPending,
} from '@backstage/core-components';
import {
  Box,
  Grid,
  List,
  ListItem,
  ListItemText,
  Typography,
} from '@material-ui/core';

export interface PortalListItem {
  primary: string;
  secondary: string;
}

export interface PortalInfoListCardProps {
  title: string;
  subheader?: string;
  items: PortalListItem[];
}

/** Displays structured key-value platform facts inside a standard InfoCard. */
export function PortalInfoListCard({
  title,
  subheader,
  items,
}: PortalInfoListCardProps) {
  return (
    <InfoCard title={title} subheader={subheader}>
      <List dense disablePadding>
        {items.map(item => (
          <ListItem key={item.primary} disableGutters>
            <ListItemText primary={item.primary} secondary={item.secondary} />
          </ListItem>
        ))}
      </List>
    </InfoCard>
  );
}

export interface PortalActionLink {
  label: string;
  to: string;
  variant?: 'contained' | 'outlined' | 'text';
}

export interface PortalAccessCardProps {
  title: string;
  subheader?: string;
  statusText: string;
  statusState: 'ok' | 'pending';
  description: string;
  command?: string;
  actions?: PortalActionLink[];
  footer?: ReactNode;
}

/** Shows runtime status, optional port-forward command, and navigation actions. */
export function PortalAccessCard({
  title,
  subheader,
  statusText,
  statusState,
  description,
  command,
  actions = [],
  footer,
}: PortalAccessCardProps) {
  const StatusBadge = statusState === 'ok' ? StatusOK : StatusPending;

  return (
    <InfoCard title={title} subheader={subheader}>
      <Box mb={1.5} display="flex" alignItems="center">
        <StatusBadge>{statusText}</StatusBadge>
      </Box>
      <Typography variant="body2" color="textSecondary" paragraph>
        {description}
      </Typography>
      {command && (
        <Box mb={2}>
          <CodeSnippet text={command} language="bash" showCopyCodeButton />
        </Box>
      )}
      {actions.length > 0 && (
        <Grid container spacing={1}>
          {actions.map(action => (
            <Grid item key={`${action.label}-${action.to}`}>
              <LinkButton
                to={action.to}
                color="primary"
                variant={action.variant ?? 'outlined'}
              >
                {action.label}
              </LinkButton>
            </Grid>
          ))}
        </Grid>
      )}
      {footer}
    </InfoCard>
  );
}
