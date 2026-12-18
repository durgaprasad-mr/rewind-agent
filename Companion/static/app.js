"use strict";

const $ = (selector) => document.querySelector(selector);
const page = $("#page");
const editor = $("#editor");
const form = $("#change-form");
const views = {
  queue: ["Overview", "Review proposed edits before they change your workspace."],
  agent: ["Local agent", "Chat with an Ollama model and stage proposed workspace edits."],
  files: ["Files", "Open a workspace file or stage a new one."],
  snapshots: ["Snapshots", "Restore an earlier file version through the review queue."],
  activity: ["Activity", "Track staged, applied, and rejected changes."],
  studio: ["Media Studio", "Render images and short videos from text with local ComfyUI."],
  reference: ["Media gallery", "See how to review an edit and restore a snapshot."],
};

let state;
let selected;
let filter = "pending";
let renderVersion = 0;
let noticeTimer;
let chartDays = 7;
let stopMediaPolling;
const chat = {
  model: "", models: null, modelError: "", loading: false, busy: false, prompt: "",
  messages: [], paths: new Set(), error: "",
};
// Media Studio draft lives outside the view so navigating away and back
// (which rebuilds the form) does not lose an unfinished prompt.
const studioDraft = {prompt: "", kind: "image", aspect: "wide", seed: "", model: ""};

function element(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined) node.textContent = text;
  return node;
}

function button(text, action, kind = "quiet") {
  const node = element("button", "button " + kind, text);
  node.type = "button";
  node.addEventListener("click", async () => {
    node.disabled = true;
    try {
      await action();
    } catch (error) {
      notify(error.message);
    } finally {
      node.disabled = false;
    }
  });
  return node;
}

function link(text, url) {
  const node = element("a", "button quiet", text);
  node.href = url;
  return node;
}

function panel(title, action) {
  const node = element("section", "panel");
  const header = element("div", "panel-head");
  header.append(element("h2", "", title));
  if (action) header.append(action);
  node.append(header);
  return node;
}

function notify(message) {
  const notice = $("#notice");
  notice.textContent = message;
  notice.classList.add("show");
  clearTimeout(noticeTimer);
  noticeTimer = setTimeout(() => notice.classList.remove("show"), 6500);
}

async function api(route, payload) {
  const options = payload === undefined ? {} : {
    method: "POST",
    headers: {"Content-Type": "application/json", "X-Rewind-Token": state.token},
    body: JSON.stringify(payload),
  };
  const response = await fetch("/api/" + route, options);
  const result = await response.json();
  if (!response.ok) throw new Error(result.error || "Request failed.");
  return result;
}

function route() {
  const value = location.hash.slice(1);
  return Object.hasOwn(views, value) ? value : "queue";
}

function date(text) {
  return new Intl.DateTimeFormat(undefined, {dateStyle: "medium", timeStyle: "short"}).format(new Date(text));
}

async function refresh() {
  state = await api("state");
  render();
}

async function openQueueChange(id, status) {
  state = await api("state");
  selected = id;
  filter = status;
  if (route() === "queue") render();
  else location.hash = "queue";
}

function render() {
  if (!state) return;
  stopMediaPolling?.();
  stopMediaPolling = undefined;
  const version = ++renderVersion;
  const view = route();
  const [title, intro] = views[view];
  $("#heading").textContent = title;
  $("#intro").textContent = intro;
  const count = state.changes.filter((change) => change.status === "pending").length;
  const existing = new Set(state.files.map((file) => file.path));
  for (const path of chat.paths) if (!existing.has(path)) chat.paths.delete(path);
  $("#queue-badge").textContent = count || "";
  $("#pending-count").textContent = count;
  $("#file-count").textContent = state.files.length;
  $("#snapshot-count").textContent = state.snapshots.length;
  $("#overview").hidden = view !== "queue";
  if (view === "queue") drawActivity();
  document.querySelectorAll("[data-view]").forEach((node) => {
    if (node.dataset.view === view) node.setAttribute("aria-current", "page");
    else node.removeAttribute("aria-current");
  });
  page.replaceChildren();
  if (view === "queue") queue(version);
  if (view === "files") files();
  if (view === "agent") agent();
  if (view === "snapshots") snapshots();
  if (view === "activity") activity();
  if (view === "reference") gallery();
  if (view === "studio") studio();
}

function drawActivity() {
  const canvas = $("#activity-chart");
  const end = new Date();
  end.setUTCHours(0, 0, 0, 0);
  const counts = new Map(state.activity_days.map(({day, events}) => [day, events]));
  const days = Array.from({length: chartDays}, (_, index) => {
    const day = new Date(end);
    day.setUTCDate(day.getUTCDate() - chartDays + index + 1);
    return day;
  });
  const values = days.map((day) => counts.get(day.toISOString().slice(0, 10)) || 0);
  const total = values.reduce((sum, value) => sum + value, 0);
  $("#activity-count").textContent = total;
  $("#activity-period").textContent = (total === 1 ? "Event" : "Events") + " in the last " + chartDays + " days";
  canvas.setAttribute("aria-label", total + " workspace events in the last " + chartDays + " days");

  const format = new Intl.DateTimeFormat(undefined, {month: "short", day: "numeric", timeZone: "UTC"});
  $("#chart-labels").replaceChildren(...[days[0], days[Math.floor(days.length / 2)], days.at(-1)]
    .map((day) => element("span", "", format.format(day))));
  document.querySelectorAll("[data-chart-days]").forEach((button) => {
    button.setAttribute("aria-pressed", String(Number(button.dataset.chartDays) === chartDays));
  });

  const width = canvas.clientWidth;
  const height = canvas.clientHeight;
  if (!width || !height) return;
  const density = window.devicePixelRatio || 1;
  canvas.width = Math.round(width * density);
  canvas.height = Math.round(height * density);
  const ctx = canvas.getContext("2d");
  ctx.scale(density, density);

  const baseline = height - 8;
  ctx.strokeStyle = "#afc8e2";
  ctx.setLineDash([3, 4]);
  for (const y of [12, height / 2, baseline]) {
    ctx.beginPath();
    ctx.moveTo(0, y);
    ctx.lineTo(width, y);
    ctx.stroke();
  }
  ctx.setLineDash([]);
  const max = Math.max(1, ...values);
  const points = values.map((value, i) => ({
    x: 5 + i * (width - 10) / (values.length - 1),
    y: baseline - value * (baseline - 12) / max,
  }));
  const line = new Path2D();
  line.moveTo(points[0].x, points[0].y);
  for (const point of points.slice(1)) line.lineTo(point.x, point.y);
  const last = points.at(-1);
  const area = new Path2D(line);
  area.lineTo(last.x, baseline);
  area.lineTo(points[0].x, baseline);
  area.closePath();
  const gradient = ctx.createLinearGradient(0, 0, 0, height);
  gradient.addColorStop(0, "#98bee766");
  gradient.addColorStop(1, "#98bee70a");
  ctx.fillStyle = gradient;
  ctx.fill(area);
  ctx.strokeStyle = "#4e80b2";
  ctx.lineWidth = 2;
  ctx.stroke(line);
  ctx.beginPath();
  ctx.arc(last.x, last.y, 4, 0, 2 * Math.PI);
  ctx.fillStyle = "#4e80b2";
  ctx.fill();
}

document.querySelectorAll("[data-chart-days]").forEach((button) => {
  button.addEventListener("click", () => {
    chartDays = Number(button.dataset.chartDays);
    if (state) drawActivity();
  });
});
window.addEventListener("resize", () => {
  if (state && route() === "queue") drawActivity();
});

function row(title, detail) {
  const text = element("div");
  text.append(element("strong", "", title), element("small", "", detail));
  return text;
}

function queue(version) {
  const grid = element("div", "workspace-grid");
  const select = element("select");
  select.setAttribute("aria-label", "Filter changes");
  for (const [value, label] of [["pending", "Pending"], ["all", "All changes"], ["applied", "Applied"], ["rejected", "Rejected"]]) {
    const option = element("option", "", label);
    option.value = value;
    select.append(option);
  }
  select.value = filter;
  select.addEventListener("change", () => {
    filter = select.value;
    render();
  });
  const list = panel("Review queue", select);
  list.classList.add("queue-panel");
  const items = state.changes.filter((change) => filter === "all" || change.status === filter);
  if (!items.some((change) => change.id === selected)) selected = items[0]?.id;
  const group = element("div", "list");
  for (const change of items) {
    const entry = element("button", "item" + (selected === change.id ? " selected" : ""));
    entry.type = "button";
    entry.append(row(change.title, change.path), element("span", "tag " + change.status, change.status));
    entry.addEventListener("click", () => { selected = change.id; render(); });
    group.append(entry);
  }
  list.append(items.length ? group : element("p", "empty", "No changes in this view."));
  const preview = panel("Diff preview");
  preview.classList.add("diff-panel");
  preview.append(element("p", "empty", selected ? "Loading diff…" : "Stage a change to preview its diff here."));
  grid.append(list, preview);
  page.append(grid);
  if (selected) showDiff(preview, selected, version);
}

async function showDiff(preview, id, version) {
  try {
    const item = await api("changes/" + id);
    if (version !== renderVersion) return;
    preview.replaceChildren();
    const heading = element("div", "panel-head");
    heading.append(element("h2", "", "Diff preview"), element("span", "path", item.path));
    const diff = element("pre", "diff");
    diff.setAttribute("aria-label", "Unified line diff");
    for (const line of item.diff) {
      const kind = line.startsWith("@@") || line.startsWith("+++ ") || line.startsWith("--- ")
        ? "hunk" : line.startsWith("+") ? "plus" : line.startsWith("-") ? "minus" : "";
      diff.append(element("span", kind, line || " "));
    }
    preview.append(heading, diff);
    if (item.status === "pending") {
      const actions = element("div", "actions");
      for (const [action, label] of [["reject", "Reject"], ["apply", "Apply change"]]) {
        actions.append(button(label, async () => {
          await api("changes/" + id + "/" + action, {});
          await refresh();
          notify(action === "apply" ? "Change applied. Snapshot saved." : "Change rejected.");
        }, action === "apply" ? "primary" : "quiet"));
      }
      preview.append(actions);
    }
  } catch (error) {
    if (version === renderVersion) preview.replaceChildren(element("p", "empty", error.message));
  }
}

async function loadModels() {
  chat.loading = true;
  chat.modelError = "";
  try {
    const result = await api("agent/models");
    chat.models = result.models;
    if (!chat.models.includes(chat.model)) chat.model = chat.models[0] || "";
  } catch (error) {
    chat.models = [];
    chat.model = "";
    chat.modelError = error.message;
  } finally {
    chat.loading = false;
    if (route() === "agent") render();
  }
}

function agent() {
  const grid = element("div", "agent-grid");
  const modelSelect = element("select");
  modelSelect.id = "model-select";
  modelSelect.setAttribute("aria-label", "Ollama model");
  for (const name of chat.models || []) {
    const option = element("option", "", name);
    option.value = name;
    modelSelect.append(option);
  }
  modelSelect.value = chat.model;
  modelSelect.disabled = chat.busy || !chat.models?.length;
  modelSelect.addEventListener("change", () => { chat.model = modelSelect.value; });

  const settings = panel("Ollama model");
  const controls = element("div", "agent-settings");
  const statusText = chat.loading ? "Checking Ollama…" : chat.modelError
    || (chat.models?.length ? "Connected to Ollama on this computer."
      : "No local models found. Install a model in Ollama, then refresh.");
  controls.append(modelSelect, button("Refresh models", loadModels), element("p", "muted", statusText));
  settings.append(controls);

  const sources = panel("File context");
  const sourceList = element("div", "agent-sources");
  if (!state.files.length) sourceList.append(element("p", "muted", "Add files to the workspace to use them as context."));
  for (const file of state.files) {
    const label = element("label", "context-file");
    const checkbox = element("input");
    checkbox.type = "checkbox";
    checkbox.checked = chat.paths.has(file.path);
    checkbox.addEventListener("change", () => {
      if (checkbox.checked && chat.paths.size >= 8) {
        checkbox.checked = false;
        notify("Select up to eight files.");
        return;
      }
      if (checkbox.checked) chat.paths.add(file.path);
      else chat.paths.delete(file.path);
    });
    label.append(checkbox, element("span", "", file.path));
    sourceList.append(label);
  }
  sources.append(sourceList);

  const reset = button("New chat", () => {
    chat.messages = [];
    chat.prompt = "";
    chat.error = "";
    render();
  });
  reset.disabled = chat.busy;
  const conversation = panel("Conversation", reset);
  const messages = element("div", "chat-log");
  messages.setAttribute("aria-live", "polite");
  if (!chat.messages.length) messages.append(element("p", "empty", "Ask a question about your project or request a file edit."));
  for (const message of chat.messages) {
    const card = element("article", "chat-message " + message.role);
    card.append(element("strong", "", message.role === "user" ? "You" : "Local agent"));
    card.append(element("p", "", message.content));
    if (message.proposalRequested) {
      const count = message.changes?.length || 0;
      const outcome = count
        ? `Staged ${count} edit${count === 1 ? "" : "s"} for review. A proposal changes no files until approved.`
        : "No file edits were staged. Try a more specific request or another local model.";
      card.append(element("p", "muted proposal-outcome", outcome));
    }
    for (const change of message.changes || []) {
      card.append(button("Review " + change.path, () => openQueueChange(change.id, "all")));
    }
    messages.append(card);
  }
  if (chat.busy) messages.append(element("p", "empty", "Working locally…"));
  const composer = element("form", "chat-composer");
  const prompt = element("textarea");
  prompt.name = "prompt";
  prompt.value = chat.prompt;
  prompt.required = true;
  prompt.maxLength = 8000;
  prompt.rows = 4;
  prompt.placeholder = "Ask a question or describe a change…";
  prompt.setAttribute("aria-label", "Message to local agent");
  prompt.addEventListener("input", () => { chat.prompt = prompt.value; });
  const footer = element("div", "chat-actions");
  for (const [mode, label, kind] of [["ask", "Ask", "quiet"], ["propose", "Propose edits", "primary"]]) {
    const submit = element("button", "button " + kind, label);
    submit.type = "submit";
    submit.value = mode;
    submit.disabled = chat.busy || !chat.model;
    footer.append(submit);
  }
  const error = element("p", "form-error", chat.error);
  error.setAttribute("role", "alert");
  composer.append(prompt, error, footer);
  composer.addEventListener("submit", async (event) => {
    event.preventDefault();
    if (chat.busy || !chat.model || !chat.prompt.trim()) return;
    const text = chat.prompt.trim();
    const propose = event.submitter?.value === "propose";
    const history = chat.messages.slice(-8).map(({role, content}) => ({role, content}));
    const files = new Set(state.files.map((file) => file.path));
    const paths = [...chat.paths].filter((path) => files.has(path));
    chat.busy = true;
    chat.prompt = "";
    chat.error = "";
    chat.messages.push({role: "user", content: text});
    render();
    try {
      const result = await api("agent/chat", {model: chat.model, prompt: text, history, paths, propose});
      chat.messages.push({role: "assistant", content: result.reply, changes: result.changes, proposalRequested: propose});
      if (result.changes.length) await refresh();
    } catch (error) {
      chat.messages.pop();
      if (!chat.prompt) chat.prompt = text;
      chat.error = error.message;
    } finally {
      chat.busy = false;
      if (route() === "agent") render();
    }
  });
  conversation.append(messages, composer);

  const sidebar = element("div", "agent-sidebar");
  sidebar.append(settings, sources);
  grid.append(conversation, sidebar);
  page.append(grid);
  if (!chat.models && !chat.loading) loadModels();
  messages.scrollTop = messages.scrollHeight;
}

function files() {
  const searchPanel = panel("Search workspace");
  const searchForm = element("form", "studio-form");
  const searchInput = element("input");
  searchInput.type = "search";
  searchInput.placeholder = "Search file names and contents…";
  searchInput.setAttribute("aria-label", "Search workspace");
  const searchResults = element("div", "list");
  const searchButton = element("button", "button primary", "Search");
  searchButton.type = "submit";
  searchForm.append(searchInput, searchButton);
  searchPanel.append(searchForm, searchResults);
  searchForm.addEventListener("submit", async (event) => {
    event.preventDefault();
    const query = searchInput.value.trim();
    if (!query) return;
    try {
      const {matches, truncated} = await api("search?q=" + encodeURIComponent(query));
      searchResults.replaceChildren();
      if (!matches.length) {
        searchResults.append(element("p", "empty", "No matches for \u201c" + query + "\u201d."));
      }
      for (const match of matches) {
        const entry = element("div", "item");
        const where = match.line ? match.path + ":" + match.line : match.path;
        entry.append(row(where, match.snippet), button("Edit", async () => {
          const path = match.path.split("/").map(encodeURIComponent).join("/");
          openEditor(await api("file/" + path));
        }));
        searchResults.append(entry);
      }
      if (truncated) searchResults.append(element("p", "empty", "Showing the first 50 matches."));
    } catch (failure) {
      notify(failure.message);
    }
  });
  page.append(searchPanel);

  const list = panel("Workspace files");
  const group = element("div", "list");
  for (const file of state.files) {
    const entry = element("div", "item");
    entry.append(element("code", "path", file.path), button("Edit", async () => {
      const path = file.path.split("/").map(encodeURIComponent).join("/");
      const result = await api("file/" + path);
      openEditor(result);
    }));
    group.append(entry);
  }
  list.append(state.files.length ? group : element("p", "empty", "Stage a new file to start your workspace."));
  page.append(list);
}

function snapshots() {
  const list = panel("Saved versions");
  const group = element("div", "list");
  for (const snapshot of state.snapshots) {
    const entry = element("div", "item");
    const detail = snapshot.missing ? "File did not exist yet" : date(snapshot.created);
    entry.append(row(snapshot.path, detail), button("Stage restore", async () => {
      const result = await api("snapshots/" + snapshot.id + "/restore", {});
      await openQueueChange(result.id, "pending");
      notify("Restore staged for review.");
    }));
    group.append(entry);
  }
  list.append(state.snapshots.length ? group : element("p", "empty", "Apply a change to save the previous file version."));
  page.append(list);
}

function activity() {
  const list = panel("Activity log", link("↓ Export JSON", "/api/export/activity"));
  const group = element("div", "list");
  for (const event of state.activity) {
    const entry = element("div", "item");
    entry.append(row(event.action, event.detail), element("small", "", date(event.created)));
    group.append(entry);
  }
  list.append(state.activity.length ? group : element("p", "empty", "Workspace activity will appear here."));
  page.append(list);
}

function studio() {
  const grid = element("div", "agent-grid studio-grid");
  const composer = panel("Create media");
  const form = element("form", "studio-form");
  const type = element("select");
  const model = element("select");
  const ratio = element("select");
  const seed = element("input");
  const prompt = element("textarea");
  const error = element("p", "form-error");
  error.setAttribute("role", "alert");
  const status = element("p", "studio-status", "Checking ComfyUI…");
  status.setAttribute("role", "status");
  const submit = element("button", "button primary", "Queue render");
  submit.type = "submit";
  submit.disabled = true;

  function option(value, text) {
    const item = element("option", "", text);
    item.value = value;
    return item;
  }
  function field(text, input) {
    const label = element("label");
    label.append(element("span", "", text), input);
    return label;
  }

  type.append(option("image", "Image"), option("video", "Short video"));
  ratio.append(option("wide", "Landscape"), option("square", "Square"), option("portrait", "Portrait"));
  type.value = studioDraft.kind;
  ratio.value = studioDraft.aspect;
  seed.value = studioDraft.seed;
  prompt.value = studioDraft.prompt;

  function saveDraft() {
    studioDraft.kind = type.value;
    studioDraft.aspect = ratio.value;
    studioDraft.seed = seed.value;
    studioDraft.prompt = prompt.value;
    if (model.value) studioDraft.model = model.value;
  }
  for (const control of [prompt, seed]) control.addEventListener("input", saveDraft);
  for (const control of [type, ratio, model]) control.addEventListener("change", saveDraft);
  seed.type = "number";
  seed.min = "0";
  seed.max = "4294967295";
  seed.step = "1";
  seed.placeholder = "Random";
  prompt.rows = 5;
  prompt.maxLength = 1500;
  prompt.required = true;
  prompt.placeholder = "Describe what you want to see…";
  const modelField = field("Image checkpoint", model);
  const details = element("div", "studio-fields");
  details.append(field("Media type", type), field("Aspect ratio", ratio), field("Seed (optional)", seed));
  form.append(field("Prompt", prompt), details, modelField, status, error, submit);
  composer.append(form);

  const activityPanel = panel("Recent renders");
  const renders = element("div", "media-renders");
  activityPanel.append(renders);
  grid.append(composer, activityPanel);
  page.append(grid);

  let closed = false;
  let submitting = false;
  let timer;
  let caps;
  stopMediaPolling = () => { closed = true; clearTimeout(timer); };

  function updateAvailability() {
    const isImage = type.value === "image";
    modelField.hidden = !isImage;
    const choices = isImage ? caps?.checkpoints : caps?.video_missing;
    submit.disabled = submitting || !caps || (isImage ? !choices.length : Boolean(choices.length));
    if (!caps) return;
    if (isImage) {
      status.textContent = choices.length ? "ComfyUI connected" : "Install a compatible ComfyUI checkpoint to render images.";
    } else {
      status.textContent = choices.length ? "Required in ComfyUI: " + choices.join(", ") : "Wan video available · 33 frames at 16 fps";
    }
  }

  const cards = new Map();
  function renderJob(job, result) {
    let card = cards.get(job.id);
    if (!card) {
      card = element("article", "render-card");
      cards.set(job.id, card);
      renders.prepend(card);
    }
    const signature = JSON.stringify(result);
    if (card.dataset.signature === signature) return;
    card.dataset.signature = signature;
    card.replaceChildren();
    const heading = element("div", "render-heading");
    heading.append(element("strong", "", job.kind === "video" ? "Video" : "Image"), element("span", "tag", result.status));
    card.append(heading, element("p", "", job.prompt), element("small", "muted", "Seed " + job.seed));
    if (result.message) card.append(element("p", "muted", result.message));
    if (result.status === "queued" || result.status === "rendering") {
      card.append(button("Cancel render", async () => {
        const cancelled = await api("media/jobs/" + job.id + "/cancel", {});
        notify("Render cancelled.");
        renderJob(job, cancelled);
      }));
    }
    if (result.status === "complete") {
      const url = "/api/media/jobs/" + job.id + "/output";
      const output = element(job.kind === "image" ? "img" : "video");
      output.src = url;
      if (job.kind === "image") {
        output.alt = job.prompt;
        output.loading = "lazy";
      } else {
        output.controls = true;
        output.playsInline = true;
        output.preload = "metadata";
      }
      const download = link("Download", url);
      download.download = "rewind-" + job.id.slice(0, 8) + (job.kind === "image" ? ".png" : ".mp4");
      card.append(output, download);
    }
  }

  async function poll() {
    if (closed) return;
    try {
      const {jobs} = await api("media/jobs");
      if (closed) return;
      if (!jobs.length) renders.replaceChildren(element("p", "empty", "Your generated images and clips will appear here."));
      else renders.querySelector(".empty")?.remove();
      const visible = new Set(jobs.map((job) => job.id));
      for (const [id, card] of cards) {
        if (!visible.has(id)) { card.remove(); cards.delete(id); }
      }
      for (const job of jobs.slice().reverse()) {
        let result = {status: "complete", output: job.output};
        if (job.status === "cancelled") result = {status: "cancelled"};
        if (!job.output && cards.get(job.id)?.dataset.signature) {
          const previous = JSON.parse(cards.get(job.id).dataset.signature);
          if (previous.status === "failed" || previous.status === "cancelled") continue;
        }
        if (!job.output && job.status !== "cancelled") {
          try {
            result = await api("media/jobs/" + job.id);
          } catch (failure) {
            result = {status: "unavailable", message: failure.message};
          }
        }
        if (closed) return;
        renderJob(job, result);
      }
    } catch (failure) {
      if (!closed && !cards.size) renders.replaceChildren(element("p", "empty", failure.message));
    } finally {
      if (!closed) timer = setTimeout(poll, 2500);
    }
  }

  async function refreshComfy() {
    status.textContent = "Checking ComfyUI…";
    try {
      caps = await api("media/capabilities");
      model.replaceChildren(...caps.checkpoints.map((name) => option(name, name)));
      if (caps.checkpoints.includes(studioDraft.model)) {
        model.value = studioDraft.model;
      } else if (caps.checkpoints.length) {
        if (studioDraft.model) {
          error.textContent = "The previously selected checkpoint is no longer available; "
            + "your draft prompt was kept.";
        }
        model.value = caps.checkpoints[0];
        studioDraft.model = model.value;
      }
    } catch (failure) {
      caps = undefined;
      status.textContent = failure.message;
    }
    updateAvailability();
  }
  const clearDraft = button("Clear draft", async () => {
    Object.assign(studioDraft, {prompt: "", kind: "image", aspect: "wide", seed: "", model: model.value});
    prompt.value = "";
    seed.value = "";
    type.value = "image";
    ratio.value = "wide";
    error.textContent = "";
    updateAvailability();
    notify("Draft cleared.");
  });
  composer.querySelector(".panel-head").append(clearDraft, button("Refresh models", refreshComfy));
  type.addEventListener("change", updateAvailability);
  prompt.addEventListener("keydown", (event) => {
    if ((event.ctrlKey || event.metaKey) && event.key === "Enter" && !submit.disabled) {
      event.preventDefault();
      form.requestSubmit();
    }
  });
  form.addEventListener("submit", async (event) => {
    event.preventDefault();
    if (submit.disabled) return;
    submitting = true;
    updateAvailability();
    error.textContent = "";
    try {
      await api("media/jobs", {
        kind: type.value, prompt: prompt.value, model: model.value, aspect: ratio.value,
        seed: seed.value === "" ? null : Number(seed.value),
      });
      notify("Render queued in ComfyUI.");
    } catch (failure) {
      error.textContent = failure.message;
    } finally {
      submitting = false;
      updateAvailability();
    }
  });
  refreshComfy();
  poll();
}

function gallery() {
  const grid = element("div", "gallery");
  const video = element("video");
  video.src = "/static/media/workbench-walkthrough.mp4";
  video.poster = "/static/media/review-queue.png";
  video.controls = true;
  video.preload = "metadata";
  video.playsInline = true;
  const walkthrough = element("figure", "panel walkthrough");
  walkthrough.append(video, element("figcaption", "", "Live Rewind Agent capture · Rewind Local 2B through Ollama"));
  grid.append(walkthrough);
  for (const [name, label] of [["local-agent.png", "A live reply from Rewind Local 2B through Ollama"], ["review-queue.png", "Reviewing a proposed edit"], ["snapshots.png", "Restoring an earlier file version"]]) {
    const img = element("img");
    img.src = "/static/media/" + name;
    img.alt = label;
    img.loading = "lazy";
    const figure = element("figure", "panel");
    figure.append(img, element("figcaption", "", label));
    grid.append(figure);
  }
  page.append(grid);
}

function openEditor(file) {
  form.reset();
  $("#editor-error").textContent = "";
  if (file) {
    form.elements.title.value = "Update " + file.path.split("/").at(-1);
    form.elements.path.value = file.path;
    form.elements.content.value = file.content;
  }
  form.elements.content.disabled = false;
  editor.showModal();
}

document.querySelectorAll("[data-view]").forEach((node) => {
  node.addEventListener("click", () => { location.hash = node.dataset.view; });
});
window.addEventListener("hashchange", render);
$("#new-change").addEventListener("click", () => openEditor());
$("#close-editor").addEventListener("click", () => editor.close());
form.elements.remove.addEventListener("change", () => {
  form.elements.content.disabled = form.elements.remove.checked;
});
$("#import-file").addEventListener("change", async (event) => {
  const file = event.target.files[0];
  if (!file) return;
  try {
    if (file.size > 128 * 1024) throw new Error("Choose a text file of up to 128 KiB.");
    const text = new TextDecoder("utf-8", {fatal: true}).decode(await file.arrayBuffer());
    if (text.includes("\x00")) throw new Error("Choose a text file.");
    form.elements.path.value = file.name;
    form.elements.title.value = "Import " + file.name;
    form.elements.content.value = text;
    form.elements.remove.checked = false;
    form.elements.content.disabled = false;
    $("#editor-error").textContent = "";
  } catch (error) {
    $("#editor-error").textContent = error.message;
    event.target.value = "";
  }
});
form.addEventListener("submit", async (event) => {
  event.preventDefault();
  const submit = form.querySelector("[type=submit]");
  submit.disabled = true;
  try {
    const result = await api("changes", {
      path: form.elements.path.value,
      title: form.elements.title.value,
      content: form.elements.remove.checked ? null : form.elements.content.value,
    });
    editor.close();
    await openQueueChange(result.id, "pending");
    notify("Change staged for review.");
  } catch (error) {
    if (editor.open) $("#editor-error").textContent = error.message;
    else notify(error.message);
  } finally {
    submit.disabled = false;
  }
});

refresh().catch((error) => {
  page.replaceChildren(element("p", "empty", "Could not open the workspace. " + error.message));
});
