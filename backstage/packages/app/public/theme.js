// Applies a stored or system light/dark color scheme before the app loads,
// preventing a flash of mismatched background while DevHub initializes.
(function applyStoredColorScheme() {
  try {
    document.documentElement.setAttribute('data-brand', 'devhub');
    const stored = window.localStorage.getItem('theme');
    if (stored === 'light' || stored === 'dark') {
      document.documentElement.style.colorScheme = stored;
      return;
    }
    if (
      window.matchMedia &&
      window.matchMedia('(prefers-color-scheme: dark)').matches
    ) {
      document.documentElement.style.colorScheme = 'dark';
    }
  } catch {
    // localStorage or matchMedia can be unavailable in restricted contexts
  }
})();
