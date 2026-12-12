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

function element(tag, text, className) {
  const node = document.createElement(tag);
  node.textContent = text;
  if (className) node.className = className;
  return node;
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

  const records = state.care.map(entry => {
    const fields = [entry.kind];
    if (entry.amount != null) fields.push([entry.amount, entry.unit].filter(Boolean).join(" "));
    if (entry.diaper) fields.push(entry.diaper);
    if (entry.side) fields.push(entry.side);
    if (entry.nursingMinutes) fields.push(`${entry.nursingMinutes} min`);
    if (entry.milk) fields.push(entry.milk);
    return element("li", fields.join(" · "));
  });
  care.replaceChildren(...(records.length ? records : [element("li", "No confirmed records.", "empty")]));

  const turn = state.turn;
  byId("trace").hidden = !turn;
  byId("trace-data").textContent = turn ? JSON.stringify(turn, null, 2) : "";
  byId("turn-status").textContent = turn
    ? [
      turn.action,
      turn.error,
      turn.milliseconds != null ? `${turn.milliseconds} ms` : ""
    ].filter(Boolean).join(" · ")
    : "Send a message to inspect its request and result.";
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

message.addEventListener("input", () => { selections = []; });
for (const button of form.querySelectorAll("[data-example]")) {
  button.addEventListener("click", () => {
    message.value = button.dataset.example;
    selections = button.dataset.chips?.split("|") ?? [];
    message.focus();
  });
}
provider.addEventListener("change", () => {
  byId("candidate-fields").hidden = provider.value !== "candidate";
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
  }
  message.focus();
});
reset.addEventListener("click", async () => {
  if (window.confirm("Reset the synthetic conversation and confirmed care records?") && await command({ action: "reset" })) {
    message.value = "";
    selections = [];
  }
});
undo.addEventListener("click", () => command({ action: "undo" }));
command({ action: "state" });
