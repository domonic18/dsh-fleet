import { createCommandVersionProbe } from "../probe/command-version.js";
import type { CommandVersionProbe } from "../probe/command-version.js";
import { DSH_COMMAND } from "./home.js";

export interface EngineInfo {
  version?: string;
  path?: string;
  source?: string;
}

export interface EngineInfoOptions {
  command?: string;
  // PATH 解析与安装来源推断由组合根注入（FsProbe / installSource 在 agents 层，引擎层不反向依赖）
  commandPath?(command: string): string | undefined;
  installSource?(path: string): string | undefined;
  versionProbe?: CommandVersionProbe;
}

export type EngineInfoProbe = () => Promise<EngineInfo>;

// 只给 PATH 上解析得到的 dsh 补版本（未安装不 spawn）；版本探测失败只少 version，不影响 path / source
export function createEngineInfo(options: EngineInfoOptions = {}): EngineInfoProbe {
  const command = options.command ?? DSH_COMMAND;
  const commandPath = options.commandPath;
  const installSource = options.installSource;
  const versionProbe = options.versionProbe ?? createCommandVersionProbe();
  return async () => {
    const path = commandPath?.(command);
    if (path === undefined) return {};
    const info: EngineInfo = { path };
    const source = installSource?.(path);
    if (source !== undefined) info.source = source;
    try {
      info.version = await versionProbe.version(command);
    } catch {
      /* 探测失败不显示版本 */
    }
    return info;
  };
}
