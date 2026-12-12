const byId = id => document.getElementById(id);
const form = byId("composer");
const chat = byId("chat");
const care = byId("care");
const message = byId("message");
const provider = byId("provider");
const endpoint = byId("endpoint");
const apiModel = byId("api-model");
const apiToken = byId("api-token");
const reset = byId("reset");
const undo = byId("undo");
const status = byId("status");
const controls = [...form.elements, provider, endpoint, apiModel, apiToken, reset, undo];
let state;
let selections = [];
let complete = false;

function element(tag, text, className) {
  const node = document.createElement(tag);
  node.textContent = text;
  if (className) node.className = className;
  return node;
}

function recordLabel(entry) {
  const fields = [entry.kind];
  if (entry.amount != null) fields.push([entry.amount, entry.unit].filter(Boolean).join(" "));
  if (entry.diaper) fields.push(entry.diaper);
  if (entry.side) fields.push(entry.side);
  if (entry.nursingMinutes) fields.push(entry.nursingMinutes + " min");
  if (entry.milk) fields.push(entry.milk);
  return fields.join(" · ");
}

function renderCapabilities() {
  if (!state) return;
  const gateway = provider.value === "devAPI";
  for (const [key, title] of [["tools", "Tools"], ["skills", "Skills"]]) {
    if (gateway) {
      byId(key + "-count").textContent = title + " · 0";
      byId(key).replaceChildren(element("li", "The Dev API turn does not send a " + key + " catalog.", "empty"));
      continue;
    }
    const entries = state.catalog?.[key] ?? [];
    byId(key + "-count").textContent = state.catalog ? title + " · " + entries.length : title;
    const rows = entries.map(entry => {
      const row = element("li", "");
      row.append(element("strong", entry.name), element("p", entry.id + " · " + entry.description));
      return row;
    });
    byId(key).replaceChildren(...(rows.length ? rows : [element("li", "Catalog unavailable.", "empty")]));
  }
  const bundled = provider.value === "bundled";
  const mcps = state.turn?.candidateEndpoint === endpoint.value.trim()
    ? state.turn.candidateInspection?.mcps : undefined;
  byId("mcps-count").textContent = bundled || gateway ? "MCP servers · 0" : mcps ? "MCP servers · " + mcps.length : "MCP servers";
  let rows;
  if (bundled || gateway) rows = [element("li", "No MCP servers connected to this provider.", "empty")];
  else if (mcps?.length) rows = mcps.map(name => element("li", name));
  else rows = [element("li", mcps ? "The candidate reports no MCP servers." : "The candidate has not reported its MCP servers.", "empty")];
  byId("mcps").replaceChildren(...rows);
}

function renderContext() {
  if (!state) return;
  const gateway = provider.value === "devAPI";
  const history = gateway ? [] : state.nextContext;
  const draft = message.value.trim();
  const rows = history.map(turn => {
    const row = element("li", "");
    row.append(element("strong", turn.role === "caregiver" ? "Caregiver" : "Pip"), document.createTextNode(turn.text));
    return row;
  });
  if (!rows.length && !gateway) rows.push(element("li", "No earlier messages in the next request.", "empty"));
  if (draft) {
    const row = element("li", "");
    row.append(element("strong", "Draft · caregiver"), document.createTextNode(draft));
    if (!gateway && selections.length) row.append(element("p", "Selected chips: " + selections.join(", "), "section-note"));
    rows.push(row);
  }
  const notes = [gateway ? "Dev API receives only the current synthetic draft." :
    history.length + " earlier " + (history.length === 1 ? "message" : "messages") + " in the next app request."];
  if (provider.value === "bundled") {
    if (selections.includes("Log a feed")) notes.push("The composer routing stage uses the draft and selected chips.");
    else notes.push("The first model stage uses up to the three most recent messages plus the draft.");
  }
  if (!gateway && state.lastEntryKind) notes.push("Most recent correctable record: " + state.lastEntryKind + ".");
  byId("context-note").textContent = notes.join(" ");
  byId("context-messages").replaceChildren(...rows);
}

function renderMode() {
  byId("show-focused").setAttribute("aria-pressed", String(!complete));
  byId("show-complete").setAttribute("aria-pressed", String(complete));
  byId("focused-request").hidden = complete;
  byId("complete-request").hidden = !complete;
}

function disclosure(title, content, expanded = false) {
  const details = element("details", "");
  details.open = expanded;
  details.append(element("summary", title), content);
  return details;
}

function code(text) {
  const pre = element("pre", text);
  pre.tabIndex = 0;
  return pre;
}

function renderTrace(turn) {
  byId("trace").hidden = !turn;
  byId("request-modes").hidden = !turn;
  if (!turn) {
    byId("turn-status").textContent = "Send a message to inspect the model request and action.";
    return;
  }
  const names = { bundled: "Bundled Pip · SmolLM2", candidate: "Local candidate", devAPI: "Dev API" };
  const source = names[turn.provider] ?? "Provider";
  byId("turn-status").textContent = [source, turn.milliseconds + " ms", turn.error].filter(Boolean).join(" · ");
  const statusLabels = {
    applied: "Applied",
    localReply: "Answered locally",
    rejected: "Rejected before writing",
    failed: "Failed"
  };
  const result = byId("action-result");
  result.dataset.outcome = turn.outcome ?? "";
  result.replaceChildren(element("h3", "Action / tool call"), element("p",
    (turn.action ?? "No action") + " · " + (statusLabels[turn.outcome] ?? "Unknown outcome")));
  if (turn.visibleReply) result.append(element("p", turn.visibleReply));
  for (const entry of turn.confirmedChanges) result.append(element("p", "Confirmed: " + recordLabel(entry)));
  if (turn.reply) result.append(disclosure("Provider proposal", code(JSON.stringify(turn.reply, null, 2))));

  const focused = byId("focused-request");
  focused.replaceChildren(element("h3", "Decision summary"), element("p", decisionSummary(turn), "section-note"));
  if (turn.gatewayRequest) {
    focused.append(disclosure("API request", code(JSON.stringify(turn.gatewayRequest, null, 2))));
  }
  focused.append(element("h3", "System prompt", "prompt-title"));
  if (turn.generations.length) {
    turn.generations.forEach((stage, index) => {
      const usage = stage.promptTokens == null ? "" : " · " + stage.promptTokens + " tokens";
      const contents = element("div", "");
      contents.append(code(stage.systemPrompt));
      if (stage.output) contents.append(disclosure("Stage output", code(stage.output)));
      focused.append(disclosure(stage.stage + usage, contents, index === 0));
    });
  } else if (turn.candidateInspection?.systemPrompt) {
    focused.append(disclosure("Reported by the candidate", code(turn.candidateInspection.systemPrompt), true));
  } else {
    const detail = turn.outcome === "localReply" ? "This turn was answered without model inference." :
      turn.provider === "candidate" ? "The candidate did not report its system prompt." :
      turn.provider === "devAPI" ? "The gateway manages its system prompt and returns a text response." : "No model stage was captured.";
    focused.append(element("p", detail, "section-note"));
  }
  if (turn.incompleteTrace) focused.append(element("p", "Some model stages exceeded the capture budget.", "section-note"));
  if (turn.candidateInspection?.toolCalls?.length) {
    focused.append(disclosure("Tool calls reported by the candidate", code(turn.candidateInspection.toolCalls.join("\n"))));
  }
  byId("trace-data").textContent = JSON.stringify(turn, null, 2);
  renderMode();
}

function decisionSummary(turn) {
  if (turn.provider === "devAPI") {
    const model = turn.gatewayRequest?.model ?? "the server default";
    return "Sent the current synthetic draft to " + model + ". The gateway returns text and does not expose model reasoning or tool calls.";
  }
  if (turn.outcome === "localReply") return "The app used a local tracking rule and answered without calling a model.";
  if (turn.provider === "candidate") {
    const summary = turn.candidateInspection?.decisionSummary;
    if (summary) return "Reported by the candidate. " + summary;
    if (!turn.reply) return "No usable proposal was returned by the candidate.";
    return "The candidate returned a proposal. The action result shows how the app handled it.";
  }
  const route = turn.generations.find(stage => stage.stage === "Route" || stage.stage === "Composer route");
  const skills = turn.events.filter(event => event.kind === "skill" && event.status === "Used in routing");
  const parts = [];
  if (skills.length) parts.push("Routing used examples from " + skills.map(skill => skill.name).join(", ") + ".");
  if (route?.output) parts.push(route.stage + " selected " + route.output.trim() + ".");
  if (turn.generations.some(stage => stage.stage === "Care extraction")) parts.push("The model extracted typed care fields.");
  if (turn.outcome === "rejected") parts.push("The app rejected the proposed action during validation.");
  else if (turn.outcome === "applied") parts.push("The app applied the validated action.");
  return parts.join(" ") || "The model returned no recorded routing decision.";
}

function renderActivity() {
  const labels = { skill: "Skill lookup", model: "Model stage", tool: "Tool", gateway: "Gateway", candidate: "Candidate", app: "App" };
  const list = byId("agent-actions");
  const rows = state.actions.map(event => {
    const row = element("li", "");
    row.append(element("span", (labels[event.kind] ?? event.kind) + " · " + event.status, "activity-status"),
               element("strong", event.name));
    if (event.detail) row.append(element("p", event.detail));
    return row;
  });
  list.replaceChildren(...(rows.length ? rows : [element("li", "Send a turn to see agent actions.", "empty")]));
  list.scrollTop = list.scrollHeight;
}

function renderProvider() {
  const gateway = provider.value === "devAPI";
  byId("candidate-fields").hidden = provider.value !== "candidate";
  byId("dev-api-fields").hidden = !gateway;
  byId("provider-scope").textContent = gateway ? "Dev API · synthetic data" : "Local · synthetic data";
  if (!state) return;
  const models = state.devAPI?.models ?? [];
  const selected = apiModel.value;
  apiModel.replaceChildren(element("option", "Server default"));
  apiModel.options[0].value = "";
  for (const model of models) {
    const option = element("option", model);
    option.value = model;
    apiModel.append(option);
  }
  if (models.includes(selected)) apiModel.value = selected;
  byId("api-token-note").textContent = state.devTokenConfigured
    ? "The launcher supplied a token. Enter one here to override it for this page."
    : "Enter a Cognito access token for your dev account. It stays in this page until it reloads.";
}

function render() {
  if (!state) return;
  const rows = state.chat.filter(line => line.text).map(line => {
    const bubble = element("div", "", line.caregiver ? "bubble user" : "bubble");
    bubble.append(element("strong", line.caregiver ? "Caregiver" : "Pip"), document.createTextNode(line.text));
    return bubble;
  });
  chat.replaceChildren(...(rows.length ? rows : [element("p", "Start with an example or type a message.", "empty")]));
  chat.scrollTop = chat.scrollHeight;

  const records = state.care.map(entry => element("li", recordLabel(entry)));
  care.replaceChildren(...(records.length ? records : [element("li", "No confirmed records.", "empty")]));
  renderProvider();
  renderCapabilities();
  renderContext();
  renderActivity();
  renderTrace(state.turn);
}

async function command(payload) {
  for (const control of controls) control.disabled = true;
  form.setAttribute("aria-busy", "true");
  status.classList.remove("error");
  status.textContent = payload.action === "send" ? "Running the turn…" : "";
  try {
    const response = await fetch("/api/playground", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(payload)
    });
    const result = await response.json();
    if (!response.ok || !result.state) throw new Error(result.error || "The playground could not complete the request.");
    state = result.state;
    render();
    return true;
  } catch (error) {
    status.textContent = error.message;
    status.classList.add("error");
    return false;
  } finally {
    for (const control of controls) control.disabled = false;
    undo.disabled = !state?.canUndo;
    form.setAttribute("aria-busy", "false");
    if (!status.classList.contains("error")) status.textContent = "";
  }
}

message.addEventListener("input", () => { selections = []; renderContext(); });
endpoint.addEventListener("input", renderCapabilities);
byId("show-focused").addEventListener("click", () => { complete = false; renderMode(); });
byId("show-complete").addEventListener("click", () => { complete = true; renderMode(); });
for (const button of form.querySelectorAll("[data-example]")) {
  button.addEventListener("click", () => {
    message.value = button.dataset.example;
    selections = button.dataset.chips?.split("|") ?? [];
    renderContext();
    message.focus();
  });
}
provider.addEventListener("change", () => {
  renderProvider();
  renderCapabilities();
  renderContext();
});
form.addEventListener("submit", async event => {
  event.preventDefault();
  if (!message.value.trim()) return;
  const payload = { action: "send", text: message.value.trim(), provider: provider.value };
  if (provider.value === "devAPI") {
    if (apiModel.value) payload.apiModel = apiModel.value;
    if (apiToken.value) payload.accessToken = apiToken.value.trim();
  } else {
    payload.composerSelections = selections;
    if (provider.value === "candidate") payload.endpoint = endpoint.value;
  }
  const submitted = await command(payload);
  if (submitted) {
    message.value = "";
    selections = [];
    renderContext();
  }
  message.focus();
});
reset.addEventListener("click", async () => {
  if (window.confirm("Reset the synthetic conversation and confirmed care records?") && await command({ action: "reset" })) {
    message.value = "";
    selections = [];
    renderContext();
  }
});
undo.addEventListener("click", () => command({ action: "undo" }));
command({ action: "state" });
