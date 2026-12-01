/** Shared SVG paths for the DevHub hexagonal hub-and-spokes emblem. */
export function DevHubMarkPaths() {
  return (
    <g fill="none">
      <polygon
        points="18,2 32,10 32,26 18,34 4,26 4,10"
        fill="#0e2433"
        stroke="#7df3e1"
        strokeWidth="2.4"
        strokeLinejoin="round"
      />
      <line
        x1="18"
        y1="18"
        x2="18"
        y2="8"
        stroke="#36BAA2"
        strokeWidth="2.2"
        strokeLinecap="round"
      />
      <line
        x1="18"
        y1="18"
        x2="9.5"
        y2="23"
        stroke="#36BAA2"
        strokeWidth="2.2"
        strokeLinecap="round"
      />
      <line
        x1="18"
        y1="18"
        x2="26.5"
        y2="23"
        stroke="#36BAA2"
        strokeWidth="2.2"
        strokeLinecap="round"
      />
      <circle cx="18" cy="8" r="2.2" fill="#7df3e1" />
      <circle cx="9.5" cy="23" r="2.2" fill="#7df3e1" />
      <circle cx="26.5" cy="23" r="2.2" fill="#7df3e1" />
      <circle cx="18" cy="18" r="3.4" fill="#7df3e1" />
    </g>
  );
}
