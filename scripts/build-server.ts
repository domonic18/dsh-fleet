// 桌面完整服务端单文件打包：esbuild 打 main.ts（非 runner 形态，含静态页 / 设备 / IM），版本经 define 注入
import { mkdirSync, readFileSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { build } from "esbuild";

export async function buildServerBundle(outfile = "dist/server/fleet-server.mjs"): Promise<string> {
  const version = JSON.parse(readFileSync(new URL("../package.json", import.meta.url), "utf8")) as { version: string };
  mkdirSync(dirname(outfile), { recursive: true });
  await build({
    entryPoints: [fileURLToPath(new URL("../server/src/main.ts", import.meta.url))],
    bundle: true,
    platform: "node",
    format: "esm",
    target: "node22",
    outfile,
    define: { __FLEET_BUNDLED_VERSION__: JSON.stringify(version.version) },
    logLevel: "warning",
  });
  return outfile;
}

if (process.argv[1] !== undefined && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const outfile = process.argv[2] ?? "dist/server/fleet-server.mjs";
  const version = (JSON.parse(readFileSync(new URL("../package.json", import.meta.url), "utf8")) as { version: string }).version;
  const out = await buildServerBundle(outfile);
  console.log(`server bundle: ${out} (${version})`);
}
