import { randomUUID } from "node:crypto";
import type { Table } from "../agents/types.js";
import { StatusError } from "../shared/errors.js";
import { deviceProblems, parseSshDestination } from "./types.js";
import type { DeviceAuthMethod, DeviceRecord } from "./types.js";

export interface AddDeviceInput {
  name?: string;
  // alias / user@host / host:port / user@host:port / ssh://user@host:port；显式 username / port 字段优先于解析结果
  sshHost: string;
  remoteDir?: string;
  username?: string;
  port?: number;
  authMethod?: DeviceAuthMethod;
  identityFile?: string;
  password?: string;
}

// 编辑连接：字段缺省 = 不改，null = 清空；密码传空串 = 保留原密码（DeviceView 不下发密码，界面无法回填）
export interface UpdateDeviceInput {
  name?: string;
  sshHost?: string;
  remoteDir?: string;
  username?: string | null;
  port?: number | null;
  authMethod?: DeviceAuthMethod;
  identityFile?: string | null;
  password?: string | null;
}

export interface DeviceRegistry {
  list(): DeviceRecord[];
  get(id: string): DeviceRecord;
  add(input: AddDeviceInput): Promise<DeviceRecord>;
  update(id: string, input: UpdateDeviceInput): Promise<DeviceRecord>;
  setPaused(id: string, paused: boolean): Promise<DeviceRecord>;
  remove(id: string): Promise<void>;
  rename(id: string, name: string): Promise<DeviceRecord>;
}

const DESTINATION_HINT = "主机或别名格式不正确：支持 alias、user@host、host:port、user@host:port、ssh://user@host:port";

export function createDeviceRegistry(options: { table: Table<DeviceRecord>; newId?: () => string; now?: () => Date; warn?: (message: string) => void }): DeviceRegistry {
  const newId = options.newId ?? ((): string => randomUUID());
  const now = options.now ?? ((): Date => new Date());

  // 写操作串行：重复判定是读-改-写，并发请求不能交错
  let tail: Promise<unknown> = Promise.resolve();
  function serial<T>(task: () => Promise<T>): Promise<T> {
    const run = tail.then(task, task);
    tail = run.catch(() => undefined);
    return run;
  }

  // 落盘记录也要过校验：手工改坏的记录绝不能流到 ssh argv
  function problems(record: DeviceRecord): string[] {
    return deviceProblems(record);
  }

  function get(id: string): DeviceRecord {
    const record = options.table.get(id);
    if (record === undefined) throw new StatusError(404, "设备不存在");
    const found = problems(record);
    if (found.length > 0) throw new StatusError(409, `设备记录损坏，请移除后重新添加：${found.join("；")}`);
    return record;
  }

  function withPaused(record: DeviceRecord, paused: boolean): DeviceRecord {
    const { paused: _paused, ...rest } = record;
    void _paused;
    return paused ? { ...rest, paused: true } : rest;
  }

  async function put(record: DeviceRecord): Promise<DeviceRecord> {
    const found = problems(record);
    if (found.length > 0) throw new StatusError(400, found.join("；"));
    await options.table.put(record.id, record);
    return record;
  }

  function duplicate(host: string, username: string | undefined, port: number | undefined, exceptId?: string): boolean {
    return options.table.list("").some((record) => record.id !== exceptId && record.sshHost === host && record.username === username && record.port === port);
  }

  return {
    // 损坏的记录不进列表（连接流程只认列表），只留一条告警；按 id 仍可移除
    list: () =>
      options.table.list("").filter((record) => {
        const found = problems(record);
        if (found.length === 0) return true;
        options.warn?.(`设备记录 ${String(record.id)} 损坏，已跳过：${found.join("；")}`);
        return false;
      }),
    get,
    add(input) {
      return serial(async () => {
        const parsed = parseSshDestination(input.sshHost);
        if (parsed === undefined) throw new StatusError(400, DESTINATION_HINT);
        const username = input.username?.trim() || parsed.username;
        const port = input.port ?? parsed.port;
        if (duplicate(parsed.host, username, port)) throw new StatusError(409, "该主机已添加过设备");
        const name = input.name?.trim() ?? "";
        if (name.length > 64) throw new StatusError(400, "设备名称最长 64 字符");
        const remoteDir = input.remoteDir?.trim() ?? "";
        if (remoteDir.length > 200) throw new StatusError(400, "远端工作目录最长 200 字符");
        const identityFile = input.identityFile?.trim() ?? "";
        return put({
          id: newId(),
          name: name.length > 0 ? name : username === undefined ? parsed.host : `${username}@${parsed.host}`,
          sshHost: parsed.host,
          remoteDir: remoteDir.length > 0 ? remoteDir : "~/work",
          addedAt: now().toISOString(),
          ...(username === undefined ? {} : { username }),
          ...(port === undefined ? {} : { port }),
          authMethod: input.authMethod ?? "agent",
          ...(identityFile.length === 0 ? {} : { identityFile }),
          ...(input.password === undefined || input.password.length === 0 ? {} : { password: input.password }),
        });
      });
    },
    update(id, input) {
      return serial(async () => {
        const current = get(id);
        const parsed = input.sshHost === undefined ? undefined : parseSshDestination(input.sshHost);
        if (input.sshHost !== undefined && parsed === undefined) throw new StatusError(400, DESTINATION_HINT);
        const host = parsed?.host ?? current.sshHost;
        const username = input.username === undefined ? (parsed?.username ?? current.username) : (input.username ?? undefined);
        const port = input.port === undefined ? (parsed?.port ?? current.port) : (input.port ?? undefined);
        const auth = input.authMethod ?? current.authMethod ?? "agent";
        const identityFile = auth === "identity" ? (input.identityFile === undefined ? current.identityFile : (input.identityFile ?? undefined)) : undefined;
        // 密码：空串 / null / 缺省都保留原密码（DeviceView 不下发密码，界面无法回填），换认证方式才清掉
        const nextPassword = input.password ?? "";
        const password = auth === "password" ? (nextPassword.length === 0 ? current.password : nextPassword) : undefined;
        if (duplicate(host, username, port, id)) throw new StatusError(409, "该主机已添加过设备");
        return put({
          id,
          name: input.name === undefined ? current.name : input.name.trim(),
          sshHost: host,
          remoteDir: input.remoteDir === undefined ? current.remoteDir : input.remoteDir.trim(),
          addedAt: current.addedAt,
          ...(username === undefined ? {} : { username }),
          ...(port === undefined ? {} : { port }),
          authMethod: auth,
          ...(identityFile === undefined ? {} : { identityFile }),
          ...(password === undefined ? {} : { password }),
          ...(current.paused === true ? { paused: true } : {}),
        });
      });
    },
    setPaused(id, paused) {
      return serial(async () => {
        const record = withPaused(get(id), paused);
        await options.table.put(record.id, record);
        return record;
      });
    },
    remove(id) {
      return serial(async () => {
        if (options.table.get(id) === undefined) throw new StatusError(404, "设备不存在");
        await options.table.delete(id);
      });
    },
    rename(id, name) {
      return serial(async () => {
        const trimmed = name.trim();
        if (trimmed.length === 0 || trimmed.length > 64) throw new StatusError(400, "设备名称须为 1–64 字符");
        const record = { ...get(id), name: trimmed };
        await options.table.put(record.id, record);
        return record;
      });
    },
  };
}
