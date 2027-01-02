import type { IncomingMessage, ServerResponse } from "node:http";
import { HttpError } from "./errors.js";

export interface RouteHandler {
  handle(request: IncomingMessage, response: ServerResponse, pathname: string, query: URLSearchParams): Promise<void>;
  // 路由表里的「方法 + 路径」：代理层据此核对每条路由的归属字段分类
  readonly keys: readonly string[];
}

export interface Call {
  request: IncomingMessage;
  response: ServerResponse;
  query: URLSearchParams;
}

export type Handler = (call: Call) => Promise<void>;

// 键是「方法 + 空格 + 路径」，如 "POST /api/agents/workspace/add"
export type RouteTable = readonly (readonly [string, Handler])[];

// keys 含 delegate 子路由全部键，供代理核对归属策略；命中 delegate 的路径先转交子路由，其余按「方法 + 路径」查表
export function createRouteHandler(
  routes: RouteTable,
  delegate?: { matches(pathname: string): boolean; handler: RouteHandler },
): RouteHandler {
  const table = new Map(routes);
  if (table.size !== routes.length) throw new Error("路由表里有重复的「方法 + 路径」");
  return {
    keys: [...new Set([...table.keys(), ...(delegate?.handler.keys ?? [])])],
    async handle(request, response, pathname, query) {
      if (delegate?.matches(pathname) === true) {
        await delegate.handler.handle(request, response, pathname, query);
        return;
      }
      const handler = table.get(`${request.method ?? "GET"} ${pathname}`);
      if (handler === undefined) {
        throw new HttpError(404, "not found");
      }
      await handler({ request, response, query });
    },
  };
}
