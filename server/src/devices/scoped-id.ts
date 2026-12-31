// 远端实体 id 命名空间：`<deviceId>:<原 id>`。代理层「加前缀出、去前缀进」，客户端按 id 路由即可落到正确设备
export function scopeId(deviceId: string, localId: string): string {
  return `${deviceId}:${localId}`;
}

export interface UnscopedId {
  deviceId?: string;
  localId: string;
}

// deviceId 与本地 id 都是 uuid / 安全 id，不含冒号；按第一个冒号切
export function unscopeId(id: string): UnscopedId {
  const index = id.indexOf(":");
  if (index <= 0) return { localId: id };
  return { deviceId: id.slice(0, index), localId: id.slice(index + 1) };
}
