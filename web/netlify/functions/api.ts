import app from "../../server.js";

export const config = { path: "/api/*" };

export default async function handler(request: Request, context: { ip: string }): Promise<Response> {
  const headers = new Headers(request.headers);
  for (const name of ["x-vercel-forwarded-for", "x-forwarded-for", "x-real-ip"]) headers.delete(name);
  if (context.ip) headers.set("x-real-ip", context.ip);
  const response = await app.fetch(new Request(request, { headers }));
  const result = new Response(response.body, response);
  result.headers.set("X-Robots-Tag", "noindex");
  return result;
}
