// Builds the React app (app/frontend) into app/assets/builds/journal.js, which
// Propshaft serves like any other asset.
//
//   npm run build   one-off (Docker image build, CI)
//   npm run watch   rebuild on change (the `js` service in docker-compose.yml)
import * as esbuild from "esbuild"

const watch = process.argv.includes("--watch")
const options = {
  entryPoints: ["app/frontend/index.tsx"],
  bundle: true,
  outfile: "app/assets/builds/journal.js",
  format: "esm",
  target: ["es2022", "safari16"],
  jsx: "automatic",
  sourcemap: "linked",
  minify: !watch,
  legalComments: "none",
  define: { "process.env.NODE_ENV": JSON.stringify(watch ? "development" : "production") },
  logLevel: "info",
}

if (watch) {
  const ctx = await esbuild.context(options)
  await ctx.watch()
} else {
  await esbuild.build(options)
}
