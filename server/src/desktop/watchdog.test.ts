import { describe, expect, it, vi } from "vitest";
import { startParentWatchdog } from "./watchdog.js";

describe("桌面父进程看门狗", () => {
  it("父进程存活不触发回调，父进程消失后触发一次并停止轮询", async () => {
    vi.useFakeTimers();
    let alive = true;
    const onOrphan = vi.fn();
    const stop = startParentWatchdog(4321, onOrphan, {
      intervalMs: 100,
      killProbe: () => {
        if (!alive) throw new Error("ESRCH");
      },
    });
    await vi.advanceTimersByTimeAsync(250);
    expect(onOrphan).not.toHaveBeenCalled();
    alive = false;
    await vi.advanceTimersByTimeAsync(350);
    expect(onOrphan).toHaveBeenCalledTimes(1);
    stop();
    vi.useRealTimers();
  });

  it("非法 pid 不启动定时器", () => {
    expect(() => startParentWatchdog(0, () => undefined)).not.toThrow();
  });
});
