import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";

// Pharma pages live in ../pharma/dashboard (outside this folder). `dedupe` makes their imports of
// these packages resolve from this folder's node_modules, so there is one copy of React and the router.
//
// In development the dashboard calls /api on its own address and Vite passes it on to the
// live API, because the API does not accept browser calls from localhost.
const API_ORIGIN = "https://moment-tracking.onrender.com";

export default defineConfig({
  plugins: [react()],
  resolve: { dedupe: ["react", "react-dom", "react-router-dom", "lucide-react"] },
  server: {
    port: 5173,
    // The API URL names this port, so do not silently move to another one.
    strictPort: true,
    fs: { allow: [".", "../pharma/dashboard"] },
    proxy: {
      "/api": {
        target: API_ORIGIN,
        changeOrigin: true,
        configure: (proxy) => {
          // The API refuses calls that carry a browser Origin, so drop it on the way through.
          const server = proxy as unknown as { on(event: string, handler: (req: { removeHeader(name: string): void }) => void): void };
          server.on("proxyReq", (req) => req.removeHeader("origin"));
        },
      },
    },
  },
});
