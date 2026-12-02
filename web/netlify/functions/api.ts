import app from "../../server.js";

export const config = { path: "/api/*" };

export default async function handler(request: Request): Promise<Response> {
  const response = await app.fetch(request);
  const result = new Response(response.body, response);
  result.headers.set("X-Robots-Tag", "noindex");
  return result;
}
