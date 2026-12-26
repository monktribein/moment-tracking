import { StrictMode } from "react";
import { createRoot } from "react-dom/client";
import { BrowserRouter } from "react-router-dom";
import "./fonts.css";
import "./styles.css";
import "./eco/eco.css";
import "./eco/theme.css";
import "./loading.css";
import App from "./App";
import { AuthProvider } from "./auth";
import { FeedbackProvider } from "./components/ui";

// The dashboard used hash addresses (/#/leads, /#/indopride-pharma) before: old links and
// bookmarks still work, they are turned into the plain address (/leads, /indopride-pharma).
if (window.location.hash.startsWith("#/")) window.history.replaceState(null, "", window.location.hash.slice(1));

createRoot(document.getElementById("root")!).render(
  <StrictMode>
    {/* Plain addresses (/leads, /indopride-pharma): the host sends every path to index.html (vercel.json). */}
    <BrowserRouter>
      <AuthProvider>
        <FeedbackProvider>
          <App />
        </FeedbackProvider>
      </AuthProvider>
    </BrowserRouter>
  </StrictMode>,
);
