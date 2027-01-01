// 桌面 DMG 真安装冒烟（macOS CI）：挂只读 DMG → ditto 安装到独立临时目录 → 空 PATH（无 node）+ 独立 HOME 启动
// → 校验后端来自包内内置 Node、token 鉴权与无 CORS → SIGKILL 强杀宿主后靠看门狗确认服务端自停且无残留。
import { execFileSync, spawn, type ChildProcess } from "node:child_process";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, readdirSync, rmSync, statSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { machCpuArch, parseLipoArchs, type DesktopArch } from "./desktop-package-utils.js";

const rootDir = fileURLToPath(new URL("..", import.meta.url));

function run(command: string, args: string[]): string {
  return execFileSync(command, args, { encoding: "utf8" }).trim();
}

// 用 ps 判活并把僵尸态（Z）视作已退出，避免 launchd 尚未回收僵尸时误判进程仍存活
function pidRunning(pid: number): boolean {
  try {
    const stat = run("ps", ["-p", String(pid), "-o", "stat="]);
    return stat.length > 0 && !stat.startsWith("Z");
  } catch {
    return false;
  }
}

async function waitUntil(check: () => boolean, timeoutMs: number, label: string): Promise<void> {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    if (check()) return;
    await new Promise((r) => setTimeout(r, 200));
  }
  throw new Error(`超时（${Math.round(timeoutMs / 1000)}s）：${label}`);
}

function assertNoLeftoverUnder(scopeDir: string): void {
  const lines = run("ps", ["-axo", "pid=,stat=,command="]).split("\n");
  const leftovers = lines.filter((line) => {
    if (!line.includes(scopeDir) || line.includes("ps -axo")) return false;
    const columns = line.trim().split(/\s+/);
    return !columns[1]?.startsWith("Z");
  });
  if (leftovers.length > 0) throw new Error(`存在残留子进程：\n${leftovers.join("\n")}`);
}

async function smokeDmg(dmgPath: string, arch: DesktopArch): Promise<void> {
  // macOS /var 是 /private/var 软链，统一 realpath 避免 ps 输出与断言路径前缀不一致
  const root = realpathSync(mkdtempSync(join(tmpdir(), "fleet-install-smoke-")));
  const mountPoint = join(root, "mnt");
  const installDir = join(root, "Applications");
  const dataRoot = join(root, "data");
  const homeDir = join(root, "home");
  mkdirSync(mountPoint, { recursive: true });
  mkdirSync(installDir, { recursive: true });
  mkdirSync(homeDir, { recursive: true });

  let child: ChildProcess | undefined;
  let serverPid: number | undefined;
  let appPid: number | undefined;
  let logTail = "";
  let attached = false;

  try {
    run("hdiutil", ["attach", dmgPath, "-nobrowse", "-readonly", "-mountpoint", mountPoint]);
    attached = true;
    const mountedApp = join(mountPoint, "dsh-fleet.app");
    if (!statSync(join(mountPoint, "Applications")).isDirectory()) {
      throw new Error("DMG 内缺少指向 /Applications 的软链");
    }
    const installedApp = join(installDir, "dsh-fleet.app");
    run("ditto", [mountedApp, installedApp]);
    run("hdiutil", ["detach", mountPoint]);
    attached = false;

    const expectedCpu = machCpuArch(arch);
    for (const machO of [join(installedApp, "Contents", "MacOS", "dsh-fleet"), join(installedApp, "Contents", "Resources", "node", "bin", "node")]) {
      const archs = parseLipoArchs(run("lipo", ["-archs", machO]));
      if (archs.join(",") !== expectedCpu) throw new Error(`Mach-O 非预期单架构 ${expectedCpu}：${machO} → ${archs.join(",")}`);
    }

    const appExe = join(installedApp, "Contents", "MacOS", "dsh-fleet");
    // PATH 只给系统目录且 HOME 全新：强制证明服务端跑的是包内内置 Node，外部 CLI / dsh 不触网启动
    const env: NodeJS.ProcessEnv = {
      PATH: "/usr/bin:/bin:/usr/sbin:/sbin",
      HOME: homeDir,
      TMPDIR: `${root}/`,
      FLEET_DESKTOP_DATA_DIR: dataRoot,
      LANG: "en_US.UTF-8",
    };
    const spawnTarget = arch === "x64" ? "/usr/bin/arch" : appExe;
    const spawnArgs = arch === "x64" ? ["-x86_64", appExe] : [];
    child = spawn(spawnTarget, spawnArgs, { env, stdio: ["ignore", "pipe", "pipe"] });
    appPid = child.pid;
    const appendLog = (chunk: Buffer): void => {
      logTail = (logTail + chunk.toString("utf8")).slice(-8000);
    };
    child.stdout?.on("data", appendLog);
    child.stderr?.on("data", appendLog);
    child.on("exit", (code) => appendLog(Buffer.from(`\n[app exited code=${String(code)}]\n`)));

    const hostFile = join(dataRoot, "host.json");
    await waitUntil(() => {
      if (appPid !== undefined && !pidRunning(appPid)) throw new Error(`App 提前退出，日志尾部：\n${logTail}`);
      if (!existsSync(hostFile)) return false;
      try {
        const parsed = JSON.parse(readFileSync(hostFile, "utf8")) as { pid?: unknown; port?: unknown; token?: unknown };
        return typeof parsed.pid === "number" && typeof parsed.port === "number" && typeof parsed.token === "string";
      } catch {
        return false;
      }
    }, 60_000, `${arch} host.json 就绪`);

    const host = JSON.parse(readFileSync(hostFile, "utf8")) as { pid: number; port: number; token: string };
    serverPid = host.pid;
    const base = `http://127.0.0.1:${host.port}`;

    const serverCommand = run("ps", ["-p", String(serverPid), "-o", "command="]);
    const expectedNodeBin = realpathSync(join(installedApp, "Contents", "Resources", "node", "bin", "node"));
    if (!serverCommand.startsWith(expectedNodeBin) || !serverCommand.includes("fleet-server.mjs")) {
      throw new Error(`服务端未由内置 Node 启动：期望前缀 ${expectedNodeBin}，实际 ${serverCommand}`);
    }

    const bundledNpmVersion = run(expectedNodeBin, [join(installedApp, "Contents", "Resources", "node", "lib", "node_modules", "npm", "bin", "npm-cli.js"), "--version"]);
    if (!/^\d+\.\d+\.\d+/.test(bundledNpmVersion)) throw new Error(`内置 npm 输出异常：${bundledNpmVersion}`);

    const health = await fetch(`${base}/api/healthz`);
    if (health.status !== 200) throw new Error(`healthz 非 200：${health.status}`);
    const denied = await fetch(`${base}/api/agents/state`);
    if (denied.status !== 401) throw new Error(`无 token 应 401，实际 ${denied.status}`);
    if (denied.headers.get("access-control-allow-origin") !== null) throw new Error("服务端不得下发 CORS 头");
    const allowed = await fetch(`${base}/api/agents/state`, { headers: { "x-fleet-token": host.token } });
    if (allowed.status !== 200) throw new Error(`带对 token 应 200，实际 ${allowed.status}`);

    await new Promise((r) => setTimeout(r, 2000));
    if (appPid !== undefined && !pidRunning(appPid)) throw new Error(`窗口宿主在就绪后异常退出：\n${logTail}`);

    // 强杀宿主模拟崩溃：服务端 3s 父进程看门狗应发现孤儿并优雅自停、清理 host.json
    if (appPid !== undefined) {
      process.kill(appPid, "SIGKILL");
      await waitUntil(() => !pidRunning(appPid!), 15_000, `${arch} 宿主进程退出`);
    }
    await waitUntil(() => serverPid !== undefined && !pidRunning(serverPid), 20_000, `${arch} 看门狗回收内置 node 服务端`);
    if (existsSync(hostFile)) throw new Error("服务端退出后 host.json 未清理");
    assertNoLeftoverUnder(root);
    console.log(`✓ ${arch} DMG 真安装冒烟通过：${dmgPath}（内置 Node ${expectedCpu} + npm ${bundledNpmVersion}）`);
  } catch (error) {
    console.error(`✗ ${arch} 冒烟失败，App 输出尾部：\n${logTail}`);
    throw error;
  } finally {
    if (appPid !== undefined && pidRunning(appPid)) {
      try { process.kill(appPid, "SIGKILL"); } catch { /* 已退出 */ }
    }
    if (serverPid !== undefined && pidRunning(serverPid)) {
      try { process.kill(serverPid, "SIGKILL"); } catch { /* 已退出 */ }
    }
    if (child) child.kill("SIGKILL");
    if (attached) {
      try { run("hdiutil", ["detach", mountPoint]); } catch { try { run("hdiutil", ["detach", "-force", mountPoint]); } catch { /* 忽略 */ } }
    }
    rmSync(root, { recursive: true, force: true });
  }
}

async function main(): Promise<void> {
  if (process.platform !== "darwin") throw new Error("真安装冒烟只能在 macOS 上运行");
  const argDmgs = process.argv.slice(2).filter((a) => a.endsWith(".dmg")).map((p) => resolve(p));
  const resolvedTargets: { path: string; arch: DesktopArch }[] = argDmgs.length > 0
    ? argDmgs.map((p) => ({ path: p, arch: p.includes("-x64.dmg") ? "x64" : "arm64" }))
    : (["arm64", "x64"] as const).map((arch) => {
        const dir = join(rootDir, "dist", "desktop");
        const found = readdirSync(dir).find((f) => f.endsWith(`-macos-${arch}.dmg`));
        if (!found) throw new Error(`dist/desktop 下找不到 ${arch} DMG`);
        return { path: join(dir, found), arch };
      });

  for (const item of resolvedTargets) await smokeDmg(item.path, item.arch);
  console.log("全部桌面 DMG 真安装冒烟通过");
}

if (process.argv[1] !== undefined && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  await main();
}
