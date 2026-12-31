import { randomUUID } from "node:crypto";
import type { Table } from "../agents/types.js";
import { StatusError } from "../shared/errors.js";
import { deviceProblems, validSshAlias } from "./types.js";
import type { DeviceRecord } from "./types.js";

export interface AddDeviceInput {
  name?: string;
  sshHost: string;
  remoteDir?: string;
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
      if (!validSshAlias(input.sshHost)) throw new StatusError(400, "SSH 别名须为 ~/.ssh/config 的 Host 名（字母数字开头，可含 . _ -）");
      if (options.table.list("").some((record) => record.sshHost === input.sshHost)) {
        throw new StatusError(409, "该 SSH 别名已添加过设备");
      }
      const name = input.name?.trim() ?? "";
      if (name.length > 64) throw new StatusError(400, "设备名称最长 64 字符");
      const remoteDir = input.remoteDir?.trim() ?? "";
      if (remoteDir.length > 200) throw new StatusError(400, "远端工作目录最长 200 字符");
      const record: DeviceRecord = {
        id: newId(),
        name: name.length > 0 ? name : input.sshHost,
        sshHost: input.sshHost,
        remoteDir: remoteDir.length > 0 ? remoteDir : "~/work",
        addedAt: now().toISOString(),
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
