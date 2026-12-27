export function createLineBuffer(onLine: (line: string) => void): { push(chunk: string): void; flush(): void } {
  let buffer = "";
  function emit(line: string): void {
    const value = line.replace(/\r$/, "");
    if (value.trim().length > 0) onLine(value);
  }
  return {
    push(chunk: string): void {
      buffer += chunk;
      let index = buffer.indexOf("\n");
      while (index >= 0) {
        emit(buffer.slice(0, index));
        buffer = buffer.slice(index + 1);
        index = buffer.indexOf("\n");
      }
    },
    flush(): void {
      if (buffer.length > 0) emit(buffer);
      buffer = "";
    },
  };
}
