import type { DiffInfo } from "./types.js";
import { truncate } from "./text.js";

export const MAX_DIFF_TEXT = 20000;

function str(value: unknown): string {
  return typeof value === "string" ? value : "";
}

function cap(diff: DiffInfo): DiffInfo {
  return {
    path: truncate(diff.path, 500),
    oldText: truncate(diff.oldText, MAX_DIFF_TEXT),
    newText: truncate(diff.newText, MAX_DIFF_TEXT),
  };
}

// Claude 工具入参 → 变更摘要：Write=全文新增，Edit=替换，MultiEdit=按序拼接；形状不符返回 undefined
export function extractDiff(toolName: string, input: unknown): DiffInfo | undefined {
  if (input === null || typeof input !== "object") return undefined;
  const record = input as Record<string, unknown>;
  const path = str(record.file_path);
  if (path.length === 0) return undefined;
  switch (toolName) {
    case "Write": {
      const content = str(record.content);
      return content.length === 0 ? undefined : cap({ path, oldText: "", newText: content });
    }
    case "Edit": {
      const oldText = str(record.old_string);
      const newText = str(record.new_string);
      return oldText.length === 0 && newText.length === 0 ? undefined : cap({ path, oldText, newText });
    }
    case "MultiEdit": {
      const edits = Array.isArray(record.edits) ? record.edits : [];
      const oldParts: string[] = [];
      const newParts: string[] = [];
      for (const raw of edits) {
        if (raw === null || typeof raw !== "object") continue;
        const edit = raw as Record<string, unknown>;
        oldParts.push(str(edit.old_string));
        newParts.push(str(edit.new_string));
      }
      return oldParts.length === 0 ? undefined : cap({ path, oldText: oldParts.join("\n"), newText: newParts.join("\n") });
    }
    default:
      return undefined;
  }
}

// ACP content 块 {type:'diff', path, oldText?, newText?}，形状可识别才透传
export function normalizeDiffBlock(block: unknown): DiffInfo | undefined {
  if (block === null || typeof block !== "object") return undefined;
  const record = block as Record<string, unknown>;
  if (record.type !== "diff") return undefined;
  const path = str(record.path);
  const oldText = str(record.oldText);
  const newText = str(record.newText);
  if (path.length === 0 || (oldText.length === 0 && newText.length === 0)) return undefined;
  return cap({ path, oldText, newText });
}

export function firstDiffBlock(content: unknown): DiffInfo | undefined {
  if (!Array.isArray(content)) return undefined;
  for (const block of content) {
    const diff = normalizeDiffBlock(block);
    if (diff !== undefined) return diff;
  }
  return undefined;
}
