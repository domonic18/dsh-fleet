// VM 单测不落盘：导出格式用 conversation_export 单测覆盖，下载本身由 L3 浏览器验证
void downloadText(String name, String text, {String mime = 'text/plain;charset=utf-8'}) =>
    throw UnsupportedError('下载仅 Web 平台可用');
