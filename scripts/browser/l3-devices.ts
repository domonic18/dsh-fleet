import { has, nodes, open, clickText, clickWhere, reporter, shot, sleep, typeIntoField } from "./lib.js";

// M5 设备页走查（无需真实 SSH 目标）：设备页渲染、添加设备表单（orca/codex 式认证方式切换）、
// 客户端校验不发请求。手动、永不进 CI；前置：隔离实例已起（见 lib.ts 顶注）。
async function main(): Promise<number> {
  const rig = await open();
  const report = reporter("l3-devices");
  let failed: number;
  try {
    // 图标栏「设备」（rail 40 宽内）
    await clickWhere(rig.page, (node) => has(node, "设备") && node.x < 41);
    report.check("设备页：本机卡与添加设备入口", (await nodes(rig.page)).some((node) => has(node, "这台电脑")));
    await shot(rig.page, "devices-page");

    await clickText(rig.page, "添加设备");
    let all = await nodes(rig.page);
    report.check(
      "表单字段：主机或别名 / 用户名 / SSH 端口 / 认证方式 / 远端工作目录",
      ["主机或别名", "用户名", "SSH 端口", "认证方式", "远端工作目录"].every((label) => all.some((node) => has(node, label))),
    );
    report.check("默认密钥：身份文件可选、无登录密码字段", all.some((node) => has(node, "身份文件路径（可选）")) && all.every((node) => !has(node, "登录密码")));
    await shot(rig.page, "devices-add");

    await clickText(rig.page, "密码", (node) => node.h < 40);
    all = await nodes(rig.page);
    report.check("选密码：出现登录密码字段", all.some((node) => has(node, "登录密码")));
    await shot(rig.page, "devices-add-password");

    await typeIntoField(rig.page, rig.page.locator('input[aria-label*="server"], textarea[aria-label*="server"]'), "deploy@builder.example:2222");
    await clickText(rig.page, "添加并连接");
    await sleep(400);
    report.check("空密码本地校验拦截（不发请求）", (await nodes(rig.page)).some((node) => has(node, "请选择密码登录时填写密码")));

    await clickText(rig.page, "密钥", (node) => node.h < 40);
    all = await nodes(rig.page);
    report.check("切回密钥：密码字段撤下、身份文件（可选）回来", all.some((node) => has(node, "身份文件路径（可选）")) && all.every((node) => !has(node, "登录密码")));
    await shot(rig.page, "devices-add-key");

    await rig.page.keyboard.press("Escape");
    await sleep(500);
    report.check("关闭对话框回到设备页", (await nodes(rig.page)).every((node) => !has(node, "认证方式")));
  } catch (error) {
    console.log("SCENARIO ERROR", String(error).slice(0, 400));
    report.check("场景执行无异常", false);
  } finally {
    failed = await report.done(rig);
    await rig.browser.close();
  }
  return failed;
}

process.exitCode = await main();
