// 带 HTTP 状态码的失败：业务层照常抛，HTTP 层在出口统一转成响应，路由里不用逐个 try/catch
export class StatusError extends Error {
  constructor(
    readonly status: number,
    message: string,
    options?: ErrorOptions,
  ) {
    super(message, options);
  }
}
