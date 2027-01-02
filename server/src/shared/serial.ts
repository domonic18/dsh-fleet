// 同队列任务串行执行：前一个失败不断后续任务，但本次调用方如实拿到 reject。
// 不可在任务内部再 enqueue 同一个队列（会自等死锁）
export type SerialTask = <T>(task: () => Promise<T> | T) => Promise<T>;

export function createSerialQueue(): SerialTask {
  let tail: Promise<unknown> = Promise.resolve();
  return function serial<T>(task: () => Promise<T> | T): Promise<T> {
    const run = tail.then(task, task);
    tail = run.catch(() => undefined);
    return run;
  };
}
