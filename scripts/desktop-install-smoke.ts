// 桌面 DMG 真安装冒烟（macOS CI）：挂只读 DMG → ditto 安装到独立临时目录 → 校验单架构与内置 Node。
// arm64：最小 PATH（无 node）+ 全新 HOME 直接起 GUI App，端到端验内置服务端与强杀宿主看门狗回收。
// x64：CI 虚拟 GPU 在 Rosetta 下 Metal 初始化会卡死（实测零输出超时），改为验证单架构与用包内 x64 node
//      在 Rosetta 下直接运行服务端 bundle 的鉴权 + 父进程看门狗回收；Intel 硬件上的 x64 GUI 另行真机补验。
import { execFileSync, spawn, type ChildProcess } from "node:child_process";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, realpathSync, rmSync, statSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { machCpuArch, parseLipoArchs, type DesktopArch } from "./desktop-package-utils.js";

const rootDir = fileURLToPath(new URL("..", import.meta.url));

function run(command: string, args: string[]): string {
  return execFileSync(command, args, { encoding: "utf8", timeout: 30_000 }).trim();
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

function readHostFile(file: string): { pid: number; port: number; token: string } {
  return JSON.parse(readFileSync(file, "utf8")) as { pid: number; port: number; token: string };
}

function isHostReady(file: string): boolean {
  if (!existsSync(file)) return false;
  try {
    const parsed = readHostFile(file);
    return typeof parsed.pid === "number" && typeof parsed.port === "number" && typeof parsed.token === "string";
  } catch {
    return false;
  }
}

async function assertApiAuth(port: number, token: string): Promise<void> {
  const base = `http://127.0.0.1:${port}`;
  const health = await fetch(`${base}/api/healthz`);
  if (health.status !== 200) throw new Error(`healthz 非 200：${health.status}`);
  const denied = await fetch(`${base}/api/agents/state`);
  if (denied.status !== 401) throw new Error(`无 token 应 401，实际 ${denied.status}`);
  if (denied.headers.get("access-control-allow-origin") !== null) throw new Error("服务端不得下发 CORS 头");
  const allowed = await fetch(`${base}/api/agents/state`, { headers: { "x-fleet-token": token } });
  if (allowed.status !== 200) throw new Error(`带对 token 应 200，实际 ${allowed.status}`);
}

async function assertWatchdogReaps(serverPid: number, hostFile: string, label: string): Promise<void> {
  await waitUntil(() => !pidRunning(serverPid), 20_000, `${label} 看门狗回收内置 node 服务端`);
  if (existsSync(hostFile)) throw new Error(`${label} 服务端退出后 host.json 未清理`);
}

interface PreparedApp {
  root: string;
  appPath: string;
  nodeBin: string;
  serverBundle: string;
  npmCli: string;
  dataRoot: string;
  hostFile: string;
}

function installDmgToTemp(dmgPath: string, arch: DesktopArch): PreparedApp {
  // macOS /var 是 /private/var 软链，统一 realpath 避免 ps 输出与断言路径前缀不一致
  const root = realpathSync(mkdtempSync(join(tmpdir(), "fleet-install-smoke-")));
  const mountPoint = join(root, "mnt");
  const installDir = join(root, "Applications");
  mkdirSync(mountPoint, { recursive: true });
  mkdirSync(installDir, { recursive: true });

  run("hdiutil", ["attach", dmgPath, "-nobrowse", "-readonly", "-mountpoint", mountPoint]);
  try {
    const mountedApp = join(mountPoint, "dsh-fleet.app");
    if (!statSync(join(mountPoint, "Applications")).isDirectory()) {
      throw new Error("DMG 内缺少指向 /Applications 的软链");
    }
    const installedApp = join(installDir, "dsh-fleet.app");
    run("ditto", [mountedApp, installedApp]);
    return prepareCheckedApp(installedApp, root, arch);
  } finally {
    try { run("hdiutil", ["detach", mountPoint]); } catch { try { run("hdiutil", ["detach", "-force", mountPoint]); } catch { /* 忽略 */ } }
  }
}

function prepareCheckedApp(appPath: string, root: string, arch: DesktopArch): PreparedApp {
  const expectedCpu = machCpuArch(arch);
  const nodeBin = realpathSync(join(appPath, "Contents", "Resources", "node", "bin", "node"));
  const exePath = join(appPath, "Contents", "MacOS", "dsh-fleet");
  for (const machO of [exePath, nodeBin]) {
    const archs = parseLipoArchs(run("lipo", ["-archs", machO]));
    if (archs.join(",") !== expectedCpu) throw new Error(`Mach-O 非预期单架构 ${expectedCpu}：${machO} → ${archs.join(",")}`);
  }
  const dataRoot = join(root, "data");
  return {
    root,
    appPath,
    nodeBin,
    serverBundle: join(appPath, "Contents", "Resources", "server", "fleet-server.mjs"),
    npmCli: join(appPath, "Contents", "Resources", "node", "lib", "node_modules", "npm", "bin", "npm-cli.js"),
    dataRoot,
    hostFile: join(dataRoot, "host.json"),
  };
}

function spawnWithLog(command: string, args: string[], env: NodeJS.ProcessEnv): { child: ChildProcess; tail: () => string } {
  const child = spawn(command, args, { env, stdio: ["ignore", "pipe", "pipe"] });
  let buf = "";
  const append = (chunk: Buffer): void => { buf = (buf + chunk.toString("utf8")).slice(-8000); };
  child.stdout?.on("data", append);
  child.stderr?.on("data", append);
  child.on("exit", (code, signal) => append(Buffer.from(`\n[child exited code=${String(code)} sig=${String(signal)}]\n`)));
  return { child, tail: () => buf };
}

function cleanProcesses(root: string, pids: number[], children: ChildProcess[]): void {
  for (const pid of pids) {
    if (pid > 0 && pidRunning(pid)) try { process.kill(pid, "SIGKILL"); } catch { /* 已退出 */ }
  }
  for (const child of children) child.kill("SIGKILL");
  rmSync(root, { recursive: true, force: true });
}

async function smokeArm64(prep: PreparedApp): Promise<void> {
  const homeDir = join(prep.root, "home");
  mkdirSync(homeDir, { recursive: true });
  // PATH 只给系统目录且 HOME 全新：强制证明服务端跑的是包内内置 Node，外部 CLI / dsh 不触网启动
  const env: NodeJS.ProcessEnv = {
    PATH: "/usr/bin:/bin:/usr/sbin:/sbin",
    HOME: homeDir,
    TMPDIR: `${prep.root}/`,
    FLEET_DESKTOP_DATA_DIR: prep.dataRoot,
    LANG: "en_US.UTF-8",
  };
  const exe = join(prep.appPath, "Contents", "MacOS", "dsh-fleet");
  const { child, tail } = spawnWithLog(exe, [], env);
  const appPid = child.pid ?? -1;
  let serverPid: number | undefined;
  try {
    await waitUntil(() => {
      if (!pidRunning(appPid)) throw new Error(`App 提前退出，日志尾部：\n${tail()}`);
      return isHostReady(prep.hostFile);
    }, 60_000, "arm64 GUI host.json 就绪");

    const host = readHostFile(prep.hostFile);
    serverPid = host.pid;
    const serverCommand = run("ps", ["-p", String(serverPid), "-o", "command="]);
    if (!serverCommand.startsWith(prep.nodeBin) || !serverCommand.includes("fleet-server.mjs")) {
      throw new Error(`服务端未由内置 Node 启动：期望前缀 ${prep.nodeBin}，实际 ${serverCommand}`);
    }
    const npmVersion = run(prep.nodeBin, [prep.npmCli, "--version"]);
    if (!/^\d+\.\d+\.\d+/.test(npmVersion)) throw new Error(`内置 npm 输出异常：${npmVersion}`);

    await assertApiAuth(host.port, host.token);
    await new Promise((r) => setTimeout(r, 2000));
    if (!pidRunning(appPid)) throw new Error(`窗口宿主在就绪后异常退出：\n${tail()}`);

    process.kill(appPid, "SIGKILL");
    await waitUntil(() => !pidRunning(appPid), 15_000, "arm64 宿主进程退出");
    await assertWatchdogReaps(serverPid, prep.hostFile, "arm64");
    assertNoLeftoverUnder(prep.root);
    console.log(`✓ arm64 DMG GUI 真安装冒烟通过（内置 Node + npm ${npmVersion}，强杀宿主看门狗自停）`);
  } catch (error) {
    console.error(`✗ arm64 GUI 冒烟失败，App 输出尾部：\n${tail()}`);
    throw error;
  } finally {
    cleanProcesses(prep.root, [appPid, serverPid ?? -1], [child]);
  }
}

async function smokeX64ServerUnderRosetta(prep: PreparedApp): Promise<void> {
  // 先用短超时验证 x86_64 node 本体确实能在 Rosetta 下运行，失败立刻抛错而非等超时
  const probeArch = run("/usr/bin/arch", ["-x86_64", prep.nodeBin, "-p", "process.arch"]);
  if (probeArch !== "x64") throw new Error(`Rosetta 下内置 node process.arch 异常：${probeArch}`);

  const sacrificialParent = spawn("/bin/sleep", ["60"], { stdio: "ignore" });
  const parentPid = sacrificialParent.pid ?? -1;
  const serverDir = join(prep.dataRoot, "agents");
  mkdirSync(serverDir, { recursive: true });
  const env: NodeJS.ProcessEnv = {
    PATH: "/usr/bin:/bin:/usr/sbin:/sbin",
    HOME: prep.root,
    TMPDIR: `${prep.root}/`,
    PORT: "0",
    FLEET_DESKTOP: "1",
    FLEET_DATA_DIR: serverDir,
    FLEET_HOST_FILE: prep.hostFile,
    FLEET_PARENT_PID: String(parentPid),
    LANG: "en_US.UTF-8",
  };
  const { child, tail } = spawnWithLog("/usr/bin/arch", ["-x86_64", prep.nodeBin, prep.serverBundle], env);
  let serverPid: number | undefined;
  try {
    await waitUntil(() => isHostReady(prep.hostFile), 30_000, "x64 Rosetta 内置 node 服务端 host.json 就绪");
    const host = readHostFile(prep.hostFile);
    serverPid = host.pid;
    await assertApiAuth(host.port, host.token);
    process.kill(parentPid, "SIGKILL");
    await waitUntil(() => !pidRunning(parentPid), 5_000, "x64 模拟父进程退出");
    await assertWatchdogReaps(serverPid, prep.hostFile, "x64");
    assertNoLeftoverUnder(prep.root);
    console.log("✓ x64 DMG 单架构校验 + Rosetta 下内置 Node 服务端鉴权与看门狗冒烟通过（GUI 未在 Rosetta 下验证）");
  } catch (error) {
    console.error(`✗ x64 冒烟失败，服务端输出尾部：\n${tail()}`);
    throw error;
  } finally {
    cleanProcesses(prep.root, [parentPid, serverPid ?? -1], [child]);
  }
}

async function smokeDmg(dmgPath: string, arch: DesktopArch): Promise<void> {
  const prep = installDmgToTemp(dmgPath, arch);
  if (arch === "arm64") await smokeArm64(prep);
  else await smokeX64ServerUnderRosetta(prep);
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
  console.log("全部桌面 DMG 冒烟通过");
}

if (process.argv[1] !== undefined && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  await main();
}
