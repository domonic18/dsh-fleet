import { execFileSync } from "node:child_process";
import { existsSync, mkdirSync } from "node:fs";
import { homedir } from "node:os";
import { join, resolve } from "node:path";

export const DEFAULT_DSH_HOME = join(homedir(), ".dsh-fleet", "dsh-home");
export const FLEET_PROFILE = "fleet";
// 引擎 spawn、profile 初始化与版本/路径探测共用同一个命令名
export const DSH_COMMAND = "dsh";

export interface EngineHomeOptions {
  dshHome?: string;
  profile?: string;
}

export class EngineHome {
  readonly dir: string;
  readonly profile: string;

  constructor(options: EngineHomeOptions = {}) {
    this.dir = resolve(options.dshHome ?? DEFAULT_DSH_HOME);
    this.profile = options.profile ?? FLEET_PROFILE;
  }

  ensureProfile(): void {
    mkdirSync(this.dir, { recursive: true });
    if (existsSync(join(this.dir, "profiles", this.profile))) return;
    execFileSync(
      DSH_COMMAND,
      ["--profile", this.profile, "--from-default-profile", "web", "--dump-config"],
      { env: this.engineEnv(), stdio: "ignore" },
    );
  }

  engineEnv(): NodeJS.ProcessEnv {
    return { ...process.env, DSH_HOME: this.dir };
  }
}
