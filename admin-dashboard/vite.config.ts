import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";

// Pharma pages live in ../pharma/dashboard (outside this folder). `dedupe` makes their imports of
// these packages resolve from this folder's node_modules, so there is one copy of React and the router.
export default defineConfig({
  plugins: [react()],
  resolve: { dedupe: ["react", "react-dom", "react-router-dom", "lucide-react"] },
  server: { port: 5173, fs: { allow: [".", "../pharma/dashboard"] } },
});
