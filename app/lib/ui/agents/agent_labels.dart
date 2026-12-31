/// Agent 类型名的展示文案（类型 id 与目录在 client/dto_catalog.dart）
const agentKindLabels = {'claude-code': 'Claude Code', 'codex': 'Codex', 'workbuddy': 'WorkBuddy', 'acp': 'ACP'};

String agentKindLabel(String kind) => agentKindLabels[kind] ?? kind;
