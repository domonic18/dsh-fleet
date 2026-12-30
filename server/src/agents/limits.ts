// 跨模块共用的上限值（单一出处）：模型名长度在 Agent 目录校验与对话配置解析两处用，
// 安装输出尾部行数在 npm 运行器（失败分类）与安装任务（进度展示）两处用
export const MAX_MODEL = 120;
export const INSTALL_TAIL_LINES = 20;
