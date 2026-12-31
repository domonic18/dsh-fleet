// 子进程收尾的宽限期：SIGTERM（或关 stdin）之后多久 SIGKILL。
// 四类子进程的生命周期模型不同（长驻会话 / 一次性命令 / 进程组 / 探测），宽限期按「收尾时可能还要写东西」定：
// 会话 Agent 最长（要落盘会话状态），npm 进程组次之（要回收安装脚本起的孙进程），git 与探测命令最短。
export const AGENT_KILL_GRACE_MS = 2000;
export const NPM_KILL_GRACE_MS = 1000;
export const SHORT_KILL_GRACE_MS = 500;
