import { isValidElement } from 'react';
import { IconBundleBlueprint } from '@backstage/plugin-app-react';
import { createExtensionTester } from '@backstage/frontend-test-utils';
import { render, screen } from '@testing-library/react';
import { LogoFull } from './LogoFull';
import { LogoIcon } from './LogoIcon';
import { devhubIconBundle } from './icons';

describe('DevHub Nav Branding & Icons', () => {
  it('renders the full DevHub IDP logo cleanly', () => {
    render(<LogoFull />);

    expect(screen.getByRole('img', { name: 'DevHub' })).toBeInTheDocument();
    expect(screen.getByText('IDP')).toBeInTheDocument();
  });

  it('renders the collapsed DevHub logo icon cleanly', () => {
    render(<LogoIcon />);

    expect(
      screen.getByRole('img', { name: 'DevHub icon' }),
    ).toBeInTheDocument();
  });

  it('registers system icons strictly as JSX IconElements (not IconComponents)', () => {
    const tester = createExtensionTester(devhubIconBundle);
    const registeredIcons = tester.get(IconBundleBlueprint.dataRefs.icons);

    for (const key of [
      'catalog',
      'scaffolder',
      'docs',
      'dashboard',
      'github',
      'kind:resource',
      'kind:system',
    ]) {
      expect(isValidElement(registeredIcons[key])).toBe(true);
    }
  });
});
