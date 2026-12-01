import { makeStyles } from '@material-ui/core';
import { DevHubMarkPaths } from './LogoMark';

const useStyles = makeStyles({
  svg: {
    width: 'auto',
    height: 28,
    display: 'block',
  },
});

export const LogoIcon = () => {
  const classes = useStyles();

  return (
    <svg
      className={classes.svg}
      xmlns="http://www.w3.org/2000/svg"
      viewBox="0 0 36 36"
      role="img"
      aria-label="DevHub icon"
    >
      <DevHubMarkPaths />
    </svg>
  );
};
