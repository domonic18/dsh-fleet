// VM 没有 DOM 焦点：输入框的焦点只由 Flutter 自己管
void installBrowserTextFocusGuard() {}

bool consumeFieldRefocus() => false;
