import React from "react";
import ReactDOM from "react-dom/client";
import { MantineProvider, createTheme } from '@mantine/core';
import '@mantine/core/styles.css';

import App from "./App";

const theme = createTheme({
  // Gold is the one accent colour: stars, main buttons, the active tab
  primaryColor: 'yellow',
  primaryShade: { light: 6, dark: 5 },
  // Dark text on gold buttons, white text on dark ones
  autoContrast: true,
  colors: {
    // Neutral charcoal greys. dark.0 is text, dark.7 cards and modals,
    // dark.8 the page, dark.9 the top and bottom bars.
    dark: [
      '#E4E4E7', '#C4C4CA', '#9C9CA4', '#75757D', '#4E4E55',
      '#3D3D43', '#2D2D32', '#242428', '#1B1B1E', '#131315',
    ],
  },
  fontFamily: 'Nunito, sans-serif',
  headings: {
    fontFamily: 'Nunito, sans-serif',
  },
});

ReactDOM.createRoot(document.getElementById("root") as HTMLElement).render(
  <React.StrictMode>
    {/* Always dark, whatever the computer's own setting */}
    <MantineProvider theme={theme} forceColorScheme="dark">
      <App />
    </MantineProvider>
  </React.StrictMode>,
);
