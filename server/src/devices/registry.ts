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

export interface DeviceRegistry {
  list(): DeviceRecord[];
  get(id: string): DeviceRecord;
  add(input: AddDeviceInput): Promise<DeviceRecord>;
  remove(id: string): Promise<void>;
  rename(id: string, name: string): Promise<DeviceRecord>;
}

export function createDeviceRegistry(options: { table: Table<DeviceRecord>; newId?: () => string; now?: () => Date }): DeviceRegistry {
  const newId = options.newId ?? ((): string => randomUUID());
  const now = options.now ?? ((): Date => new Date());

  function get(id: string): DeviceRecord {
    const record = options.table.get(id);
    if (record === undefined) throw new StatusError(404, "设备不存在");
    return record;
  }

  return {
    list: () => options.table.list(""),
    get,
    async add(input) {
      const parsed = parseSshDestination(input.sshHost);
      if (parsed === undefined) throw new StatusError(400, "主机或别名格式不正确：支持 alias、user@host、host:port、user@host:port、ssh://user@host:port");
      const username = input.username?.trim() || parsed.username;
      const port = input.port ?? parsed.port;
      if (options.table.list("").some((record) => record.sshHost === parsed.host && record.username === username && record.port === port)) {
        throw new StatusError(409, "该主机已添加过设备");
      }
      const name = input.name?.trim() ?? "";
      if (name.length > 64) throw new StatusError(400, "设备名称最长 64 字符");
      const remoteDir = input.remoteDir?.trim() ?? "";
      if (remoteDir.length > 200) throw new StatusError(400, "远端工作目录最长 200 字符");
      const identityFile = input.identityFile?.trim() ?? "";
      const record: DeviceRecord = {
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
      };
      const problems = deviceProblems(record);
      if (problems.length > 0) throw new StatusError(400, problems.join("；"));
      await options.table.put(record.id, record);
      return record;
    },
    async remove(id) {
      get(id);
      await options.table.delete(id);
    },
    async rename(id, name) {
      const trimmed = name.trim();
      if (trimmed.length === 0 || trimmed.length > 64) throw new StatusError(400, "设备名称须为 1–64 字符");
      const record = { ...get(id), name: trimmed };
      await options.table.put(record.id, record);
      return record;
    },
  };
}
