import { makeStyles } from '@material-ui/core';
import { DevHubMarkPaths } from './LogoMark';

const useStyles = makeStyles({
  svg: {
    width: 'auto',
    height: 30,
    display: 'block',
  },
});

export const LogoFull = () => {
  const classes = useStyles();

  return (
    <svg
      className={classes.svg}
      xmlns="http://www.w3.org/2000/svg"
      viewBox="0 0 184 36"
      role="img"
      aria-label="DevHub"
    >
      <DevHubMarkPaths />
      <text
        x="44"
        y="24"
        fontFamily="Inter, 'Helvetica Neue', Arial, sans-serif"
        fontSize="20"
        fontWeight="700"
        letterSpacing="-0.4"
        fill="#ffffff"
      >
        Dev
        <tspan fill="#7df3e1">Hub</tspan>
      </text>
      <rect
        x="132"
        y="9"
        width="34"
        height="18"
        rx="4"
        fill="#133a4a"
        stroke="#36BAA2"
        strokeWidth="1.2"
      />
      <text
        x="149"
        y="21.5"
        textAnchor="middle"
        fontFamily="Inter, 'Helvetica Neue', Arial, sans-serif"
        fontSize="10"
        fontWeight="700"
        letterSpacing="0.8"
        fill="#7df3e1"
      >
        IDP
      </text>
    </svg>
  );
};
