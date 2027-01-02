export const SSH_CONNECT_TIMEOUT_S = "10";
import { mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import type { DeviceRecord } from "./types.js";

// ssh 连接参数的唯一出处：隧道与 ssh-exec（安装 / 探测）共用，目标与认证选项不散落拼接
export function sshConnectionArgs(device: DeviceRecord): string[] {
  const auth = device.authMethod ?? "agent";
  // 密钥认证：accept-new 首次连接自动记录主机指纹（等价于手动 ssh 接受一次），之后指纹变化仍严格拒绝。
  // 密码认证：askpass 会被强制用于所有提示，指纹未确认前送出的任何输入都会是密码本身，故要求 known_hosts 已有记录
  const args: string[] = ["-o", auth === "password" ? "StrictHostKeyChecking=yes" : "StrictHostKeyChecking=accept-new"];
  if (device.port !== undefined) args.push("-p", String(device.port));
  if (auth === "password") {
    args.push("-o", "BatchMode=no", "-o", "NumberOfPasswordPrompts=1", "-o", "PubkeyAuthentication=no", "-o", "PreferredAuthentications=password,keyboard-interactive");
  } else {
    args.push("-o", "BatchMode=yes");
    if (auth === "identity" && device.identityFile !== undefined) args.push("-i", device.identityFile, "-o", "IdentitiesOnly=yes");
  }
  args.push(device.username === undefined ? device.sshHost : `${device.username}@${device.sshHost}`);
  return args;
}

// 密码经环境变量交给 SSH_ASKPASS 助手：不进命令行、不进日志；OpenSSH ≥ 8.4 的 REQUIRE=force 不需要 tty
export function sshConnectionEnv(device: DeviceRecord): NodeJS.ProcessEnv {
  if ((device.authMethod ?? "agent") !== "password" || device.password === undefined) return {};
  return { SSH_ASKPASS: askpassHelper(), SSH_ASKPASS_REQUIRE: "force", FLEET_DEVICE_PASSWORD: device.password };
}

let helperPath: string | undefined;

function askpassHelper(): string {
  if (helperPath === undefined) {
    const dir = mkdtempSync(join(tmpdir(), "fleet-askpass-"));
    helperPath = join(dir, "askpass.sh");
    writeFileSync(helperPath, '#!/bin/sh\nprintf "%s" "$FLEET_DEVICE_PASSWORD"\n', { mode: 0o700 });
  }
  return helperPath;
}
