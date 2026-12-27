import type { IncomingMessage, ServerResponse } from "node:http";

export interface RouteHandler {
  handle(request: IncomingMessage, response: ServerResponse, pathname: string, query: URLSearchParams): Promise<void>;
}
