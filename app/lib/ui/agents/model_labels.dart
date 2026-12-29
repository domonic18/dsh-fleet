// 模型 id 展示名：去 vendor 前缀和 -YYYYMMDD 发布日期后缀（对齐 dsh-Go agentShortModel 机制）
String modelDisplayName(String id) => id.split('/').last.replaceFirst(RegExp(r'-\d{8}$'), '');

// 英文 default 别名与界面上的「默认」项语义重复，列表里不再单列
bool isDefaultModelAlias(String id) => id.trim().toLowerCase() == 'default';
