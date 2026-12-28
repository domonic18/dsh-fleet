// npm 诊断行脱敏与失败分类：安装输出会原样进 UI，凭据一律不落地不出站
// eslint-disable-next-line no-control-regex -- 匹配 ANSI 转义序列必须写 ESC 控制字符
const ANSI = /\x1b\[[0-9;?]*[ -/]*[@-~]/g;
const URL_LIKE = /https?:\/\/[^\s"'<>]+/g;
const BEARER = /\bBearer\s+[A-Za-z0-9._~+/=-]+/gi;
const BASIC = /\bBasic\s+[A-Za-z0-9+/=]+/g;
const SECRET_ASSIGNMENT = /\b(api[_-]?key|access[_-]?token|token|secret|password|passwd|authorization)\s*[:=]\s*["']?[^\s"',;)]+/gi;
const KEY_LIKE = /\bsk-[A-Za-z0-9_-]{6,}/g;
const NPM_TOKEN = /\bnpm_[A-Za-z0-9]{6,}/g;
const MAX_LINE = 400;

const NETWORK_CODES = new Set(["ETIMEDOUT", "ESOCKETTIMEDOUT", "ECONNRESET", "ECONNREFUSED", "ENOTFOUND", "EAI_AGAIN", "ENETUNREACH"]);
const DOWNLOAD_CODES = new Set([...NETWORK_CODES, "E502", "E503", "E504"]);
const CODE_LINE = /^npm (?:ERR!|error) code ([A-Z0-9_]+)/;
const SCRIPT_FAILURE = /^npm (?:ERR!|error) command\b|\bELIFECYCLE\b/;

const TRAILING_PUNCTUATION = /[)\]|.,;:!?]+$/;

// 只留 origin；url 末尾跟的标点（括号、逗号）不属于 url，原样保留
function originOf(match: string): string {
  const url = match.replace(TRAILING_PUNCTUATION, "");
  const rest = match.slice(url.length);
  try {
    return `${new URL(url).origin}${rest}`;
  } catch {
    return `[url]${rest}`;
  }
}

export function cleanDiagnostic(raw: string): string {
  return raw
    .replace(ANSI, "")
    .replace(URL_LIKE, originOf)
    .replace(BEARER, "Bearer [redacted]")
    .replace(BASIC, "Basic [redacted]")
    .replace(SECRET_ASSIGNMENT, "$1=[redacted]")
    .replace(KEY_LIKE, "sk-[redacted]")
    .replace(NPM_TOKEN, "npm_[redacted]")
    .slice(0, MAX_LINE);
}

// 首个显式 `npm ERR! code X` 为准，后续行不覆盖
export function failureCodeOf(line: string): string | undefined {
  return CODE_LINE.exec(line)?.[1];
}

export function isScriptFailure(line: string): boolean {
  return SCRIPT_FAILURE.test(line);
}

// 只有网络/网关类失败才值得换镜像重试；依赖缺失、鉴权失败、安装脚本失败重试无意义
export function isDownloadFailure(code: string | undefined): boolean {
  return code !== undefined && DOWNLOAD_CODES.has(code);
}
