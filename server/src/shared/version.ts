import { readFileSync } from "node:fs";

// 版本唯一出处：仓库根 package.json（/api/healthz、协议握手 clientInfo 共用）
export const PACKAGE_VERSION: string = (JSON.parse(readFileSync(new URL("../../../package.json", import.meta.url), "utf8")) as { version: string }).version;
