const BACKOFF_MAX_MS = 30_000;
const BACKOFF_JITTER_MS = 1_000;

// 退避重连：1s → 30s（设备隧道与 IM 事件消费共用，抖动由调用方叠加）
export function reconnectBackoffMs(attempt: number): number {
  return Math.min(1000 * 2 ** attempt, BACKOFF_MAX_MS);
}

// 退避 + [0, 1s) 抖动：attempt 从 0 计（首次失败传 0），设备隧道与 IM 事件消费共用同一公式
export function backoffDelayMs(attempt: number, random: () => number = Math.random): number {
  return reconnectBackoffMs(attempt) + Math.floor(random() * BACKOFF_JITTER_MS);
}
