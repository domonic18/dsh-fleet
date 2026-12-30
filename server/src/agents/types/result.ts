// 业务层的结果信封：成功连带载荷键（原样进 HTTP 200 响应）；
// 失败按 notFound / conflict 落 404 / 409，其余 400
export interface Failure {
  ok: false;
  error: string;
  notFound?: boolean;
  conflict?: boolean;
}

export type Result<T extends object = object> = ({ ok: true } & T) | Failure;

export type MutationResult = Result<{ queued?: boolean; cleared?: number }>;
