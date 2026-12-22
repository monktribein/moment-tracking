import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";

// The live API. In development the dashboard calls /api on its own address and
// Vite passes it on, because the API does not accept browser calls from localhost.
const API_ORIGIN = "https://moment-tracking.onrender.com";

export default defineConfig({
  plugins: [react()],
  server: {
    port: 5173,
    // The URL below names this port, so do not silently move to another one.
    strictPort: true,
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
