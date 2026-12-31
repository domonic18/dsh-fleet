import { describe, expect, it } from "vitest";
import { parseSshConfig } from "./ssh-config.js";

describe("~/.ssh/config 只读解析", () => {
  it("Host 块提取别名 / HostName / User / Port / IdentityFile，支持 key=value 与引号", () => {
    const entries = parseSshConfig([
      "Host nas",
      "  HostName nas.lan",
      "  User deploy",
      "  Port 2222",
      '  IdentityFile "~/.ssh/id_ed25519"',
      "",
      "Host gpu-box",
      "  User=admin",
      "  Port=22",
    ].join("\n"));
    expect(entries).toEqual([
      { alias: "nas", host: "nas.lan", username: "deploy", port: 2222, identityFile: "~/.ssh/id_ed25519" },
      { alias: "gpu-box", host: "gpu-box", username: "admin", port: 22 },
    ]);
  });

  it("通配符 / 取反 Host 块跳过；同一块首次出现的值生效；重复别名只留首个", () => {
    const entries = parseSshConfig([
      "Host *",
      "  User ignored",
      "Host !bad *.wild",
      "  User ignored",
      "Host nas backup",
      "  User first",
      "  User second",
      "  Port 70000",
      "Host nas",
      "  User duplicate",
    ].join("\n"));
    expect(entries).toHaveLength(1);
    expect(entries[0]).toEqual({ alias: "nas", host: "nas", username: "first" });
  });

  it("注释与空行忽略；无 Host 的全局块不产生条目", () => {
    expect(parseSshConfig("# comment\n\nUser global\n")).toEqual([]);
    expect(parseSshConfig("")).toEqual([]);
  });
});
