import fs from "node:fs";
const dir = process.argv[2];
Bun.serve({ hostname: "127.0.0.1", port: 18777, async fetch(req) {
  if (!req.url.includes("chat/completions")) return Response.json({ data: [] });
  const body = await req.json();
  const last = body.messages.at(-1);
  const bash = (body.tools || []).find(t => t.function.name === "bash");
  fs.appendFileSync(dir + "/requests.log", JSON.stringify({ role: last.role, bashParams: bash && Object.keys(bash.function.parameters.properties), content: JSON.stringify(last.content).slice(0, 600) }) + "\n");
  let delta = { role: "assistant", content: "ok" }, finish = "stop";
  if (bash && last.role === "user" && fs.existsSync(dir + "/call.json")) {
    const args = fs.readFileSync(dir + "/call.json", "utf8");
    delta = { role: "assistant", tool_calls: [{ index: 0, id: "call_" + Date.now(), type: "function", function: { name: "bash", arguments: args } }] };
    finish = "tool_calls";
  }
  const chunk = (d, f) => "data: " + JSON.stringify({ id: "x", object: "chat.completion.chunk", created: 0, model: "m", choices: [{ index: 0, delta: d, finish_reason: f }] }) + "\n\n";
  return new Response(chunk(delta, null) + chunk({}, finish) + "data: [DONE]\n\n", { headers: { "content-type": "text/event-stream" } });
}});
