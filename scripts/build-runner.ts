// 远端 runner 单文件打包：esbuild 把 server 打成一个 .mjs，版本经 define 注入（包里没有仓库根 package.json）
import { readFileSync } from "node:fs";
import { build } from "esbuild";

const { version } = JSON.parse(readFileSync(new URL("../package.json", import.meta.url), "utf8"));

await build({
  entryPoints: [new URL("../server/src/main.ts", import.meta.url).pathname],
  bundle: true,
  platform: "node",
  format: "esm",
  target: "node22",
  outfile: "dist/runner/fleet-runner.mjs",
  define: { __FLEET_BUNDLED_VERSION__: JSON.stringify(version) },
  logLevel: "warning",
});
console.log(`runner bundle: dist/runner/fleet-runner.mjs (v${version})`);
