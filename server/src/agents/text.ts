// CSI 颜色 / 光标控制、OSC 标题序列、其余双字符转义；OSC 必须带终止符，截断的输出不至于被整段吞掉
// eslint-disable-next-line no-control-regex -- 要剥的就是 ESC / BEL 控制字符本身
const ANSI_ESCAPES = /\x1B(?:\[[0-?]*[ -/]*[@-~]|\][^\x07\x1B]*(?:\x07|\x1B\\)|[@-Z\\-_])/g;

// 剥掉终端控制序列（工具输出里常见，原样显示就是乱码）
export function stripAnsi(text: string): string {
  return text.includes("\x1B") ? text.replace(ANSI_ESCAPES, "") : text;
}

export function truncate(text: unknown, limit: number): string {
  const value = String(text ?? "");
  return value.length > limit ? `${value.slice(0, limit)}…` : value;
}

export function firstLine(text: unknown, limit = 200): string {
  const value = String(text ?? "").trim();
  const line = value.split(/\r?\n/).find((part) => part.trim().length > 0) ?? "";
  return truncate(line.trim(), limit);
}

export function summarize(value: unknown, limit = 2000): string {
  if (value === undefined || value === null) return "";
  let text;
  if (typeof value === "string") text = value;
  else {
    try {
      text = JSON.stringify(value);
    } catch {
      text = String(value);
    }
  }
  return truncate(text ?? "", limit);
}
