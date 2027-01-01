import { readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";

const MAX_LINES = 350;

function dartFiles(dir: string): string[] {
  return readdirSync(dir).flatMap((name) => {
    const full = join(dir, name);
    if (statSync(full).isDirectory()) return dartFiles(full);
    return name.endsWith(".dart") ? [full] : [];
  });
}

const overlong: string[] = [];
for (const dir of ["app/lib", "app/test"]) {
  for (const file of dartFiles(dir)) {
    const text = readFileSync(file, "utf8");
    const rawCount = text.split(/\r?\n/).length;
    const count = text.endsWith("\n") ? rawCount - 1 : rawCount;
    if (count > MAX_LINES) overlong.push(`${file}: ${count} 行`);
  }
}

if (overlong.length > 0) {
  console.error(`Dart 文件超过 ${MAX_LINES} 行上限（含注释与空行）：\n${overlong.join("\n")}`);
  process.exit(1);
}
