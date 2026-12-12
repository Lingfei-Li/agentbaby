const byId = id => document.getElementById(id);
const form = byId("composer");
const chat = byId("chat");
const care = byId("care");
const message = byId("message");
const provider = byId("provider");
const endpoint = byId("endpoint");
const reset = byId("reset");
const undo = byId("undo");
const status = byId("status");
const controls = [...form.elements, provider, endpoint, reset, undo];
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
  for (const [key, title] of [["tools", "Tools"], ["skills", "Skills"]]) {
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
  byId("mcps-count").textContent = bundled ? "MCP servers · 0" : mcps ? "MCP servers · " + mcps.length : "MCP servers";
  let rows;
  if (bundled) rows = [element("li", "No MCP servers connected to bundled Pip.", "empty")];
  else if (mcps?.length) rows = mcps.map(name => element("li", name));
  else rows = [element("li", mcps ? "The candidate reports no MCP servers." : "The candidate has not reported its MCP servers.", "empty")];
  byId("mcps").replaceChildren(...rows);
}

function renderContext() {
  if (!state) return;
  const history = state.nextContext;
  const draft = message.value.trim();
  const rows = history.map(turn => {
    const row = element("li", "");
    row.append(element("strong", turn.role === "caregiver" ? "Caregiver" : "Pip"), document.createTextNode(turn.text));
    return row;
  });
  if (!rows.length) rows.push(element("li", "No earlier messages in the next request.", "empty"));
  if (draft) {
    const row = element("li", "");
    row.append(element("strong", "Draft · caregiver"), document.createTextNode(draft));
    if (selections.length) row.append(element("p", "Selected chips: " + selections.join(", "), "section-note"));
    rows.push(row);
  }
  const notes = [history.length + " earlier " + (history.length === 1 ? "message" : "messages") + " in the next app request."];
  if (provider.value === "bundled") {
    if (selections.includes("Log a feed")) notes.push("The composer routing stage uses the draft and selected chips.");
    else notes.push("The first model stage uses up to three of these messages plus the draft.");
  }
  if (state.lastEntryKind) notes.push("Most recent correctable record: " + state.lastEntryKind + ".");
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
  const source = turn.provider === "bundled" ? "Bundled Pip · SmolLM2" : "Local candidate";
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
  focused.replaceChildren(element("h3", "System prompt"));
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
      turn.provider === "candidate" ? "The candidate did not report its system prompt." : "No model stage was captured.";
    focused.append(element("p", detail, "section-note"));
  }
  if (turn.incompleteTrace) focused.append(element("p", "Some model stages exceeded the capture budget.", "section-note"));
  if (turn.candidateInspection?.toolCalls?.length) {
    focused.append(disclosure("Tool calls reported by the candidate", code(turn.candidateInspection.toolCalls.join("\n"))));
  }
  byId("trace-data").textContent = JSON.stringify(turn, null, 2);
  renderMode();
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
  renderCapabilities();
  renderContext();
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
  byId("candidate-fields").hidden = provider.value !== "candidate";
  renderCapabilities();
  renderContext();
});
form.addEventListener("submit", async event => {
  event.preventDefault();
  if (!message.value.trim()) return;
  const submitted = await command({
    action: "send", text: message.value.trim(),
    provider: provider.value, endpoint: endpoint.value,
    composerSelections: selections
  });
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
