import { cliFailure } from "./cli.js";
import type { LarkCli } from "./cli.js";
import type { Region } from "./register.js";

export function profileNameFor(appId: string): string {
  return `fleet-${appId}`;
}

export interface ProfileEntry {
  name: string;
  appId?: string;
}

// profile list 是 JSON 数组；解析失败按空表处理（会走 add，失败再报）
export async function listProfiles(cli: LarkCli): Promise<ProfileEntry[]> {
  const result = await cli.run(["profile", "list"]);
  if (result.code !== 0) return [];
  try {
    const parsed: unknown = JSON.parse(result.stdout);
    if (!Array.isArray(parsed)) return [];
    return parsed.flatMap((entry: unknown) => {
      if (entry === null || typeof entry !== "object") return [];
      const record = entry as Record<string, unknown>;
      return typeof record.name === "string" ? [{ name: record.name, ...(typeof record.appId === "string" ? { appId: record.appId } : {}) }] : [];
    });
  } catch {
    return [];
  }
}

// App Secret 只经 stdin 交给 lark-cli 自己的独立 profile：不进 argv、不进日志、fleet 不落盘
export async function ensureProfile(cli: LarkCli, input: { appId: string; appSecret: string; brand: Region }): Promise<string> {
  const name = profileNameFor(input.appId);
  if ((await listProfiles(cli)).some((profile) => profile.name === name)) {
    await cli.run(["profile", "remove", name]);
  }
  // 不加 --use：不切换用户当前 profile
  const result = await cli.run(
    ["profile", "add", "--name", name, "--app-id", input.appId, "--app-secret-stdin", "--brand", input.brand],
    { input: input.appSecret.endsWith("\n") ? input.appSecret : `${input.appSecret}\n` },
  );
  if (result.code !== 0) throw cliFailure("注册 lark-cli profile", result);
  return name;
}

export async function removeProfile(cli: LarkCli, name: string): Promise<void> {
  if (!name.startsWith("fleet-")) throw new Error("只移除 fleet 自己创建的 profile");
  await cli.run(["profile", "remove", name]);
}
