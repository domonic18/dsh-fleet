// 桌面壳把宿主 App 的 pid 经 FLEET_PARENT_PID 传给服务端：宿主被强退（来不及发 SIGTERM）时服务端仍能自行停机收尾
export function startParentWatchdog(
  parentPid: number,
  onOrphan: () => void,
  options: { intervalMs?: number; killProbe?: (pid: number) => void } = {},
): () => void {
  if (!Number.isInteger(parentPid) || parentPid <= 0) return () => undefined;
  const probe = options.killProbe ?? ((pid: number) => process.kill(pid, 0));
  const timer = setInterval(() => {
    try {
      probe(parentPid);
    } catch {
      clearInterval(timer);
      onOrphan();
    }
  }, options.intervalMs ?? 3000);
  timer.unref();
  return () => clearInterval(timer);
}
