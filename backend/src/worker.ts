import { handleRequest } from "./handler.ts";

export default {
  async fetch(request: Request): Promise<Response> {
    return handleRequest(request);
  },
};
