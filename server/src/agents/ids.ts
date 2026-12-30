// id 兼作存储里的文件名 / 路径段（Agent 表文件名、附件目录、转录 key 前缀）：字符集与长度先卡死防路径穿越
export const ID_MAX_LENGTH = 64;
const SAFE_ID = /^[A-Za-z0-9_-]+$/;

export function isSafeId(value: unknown): value is string {
  return typeof value === "string" && value.length > 0 && value.length <= ID_MAX_LENGTH && SAFE_ID.test(value);
}
