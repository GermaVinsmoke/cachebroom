import { icon } from "./icons.js";

const { invoke } = window.__TAURI__.core;
const { listen } = window.__TAURI__.event;

const find = (id) => document.getElementById(id);
let view = { groups: [], total: 0, scanning: true, lastScan: null };
let phase = "browsing"; // then "confirming", then "clearing"
let runningApps = [];
let outcome = null;
const selection = new Set();
const expanded = new Set();

// MARK: Helpers

/** Builds an element. Text is always set as text, never parsed as HTML. */
function element(tag, properties = {}, ...children) {
  const node = Object.assign(document.createElement(tag), properties);
  node.append(...children.filter((child) => child != null));
  return node;
}

function formatSize(bytes) {
  const units = ["B", "KB", "MB", "GB", "TB"];
  let value = bytes;
  let unit = 0;
  while (value >= 999.5 && unit < units.length - 1) {
    value /= 1000;
    unit += 1;
  }
  const digits = unit >= 3 ? 2 : unit === 2 ? 1 : 0;
  return `${value.toLocaleString(undefined, { maximumFractionDigits: digits })} ${units[unit]}`;
}

function formatAge(time) {
  const minutes = Math.floor((Date.now() - time) / 60_000);
  if (minutes < 1) return "just now";
  const format = new Intl.RelativeTimeFormat(undefined, { numeric: "always" });
  return minutes < 60 ? format.format(-minutes, "minute") : format.format(-Math.floor(minutes / 60), "hour");
}

const formatList = (names) => new Intl.ListFormat("en", { type: "conjunction" }).format(names);
const allItems = () => view.groups.flatMap((group) => group.items);
const selectedItems = () => allItems().filter((item) => selection.has(item.id));

function setSelected(items, selected) {
  for (const item of items) selected ? selection.add(item.id) : selection.delete(item.id);
  render();
}

// MARK: Rendering

function render() {
  find("total").textContent = formatSize(view.total);
  find("status").textContent = view.scanning
    ? "Scanning caches…"
    : view.lastScan ? `in caches, scanned ${formatAge(view.lastScan)}` : "";
  find("rescan").classList.toggle("spinning", view.scanning);
  find("rescan").disabled = view.scanning || phase === "clearing";
  renderList();
  find("footer").replaceChildren(...{ browsing, confirming, clearing }[phase]());
}

function renderList() {
  const list = find("list");
  // Rebuilding the rows loses keyboard focus, so put it back on the same control.
  const focused = document.activeElement?.dataset.key;
  const largest = view.groups[0]?.size ?? 1;
  list.classList.toggle("locked", phase !== "browsing");
  list.inert = phase !== "browsing";
  list.replaceChildren(
    ...(view.groups.length
      ? view.groups.flatMap((group) => [
          groupRow(group, largest),
          ...(expanded.has(group.id) ? group.items.map(itemRow) : []),
        ])
      : [element("p", { className: "empty", textContent: view.scanning ? "Looking for caches" : "No caches found" })]),
  );
  if (focused) list.querySelector(`[data-key="${CSS.escape(focused)}"]`)?.focus();
}

function groupRow(group, largest) {
  const chosen = group.items.filter((item) => selection.has(item.id)).length;
  const checkbox = element("input", {
    type: "checkbox",
    checked: chosen === group.items.length,
    indeterminate: chosen > 0 && chosen < group.items.length,
    ariaLabel: `Select ${group.name}`,
    onchange: () => setSelected(group.items, chosen < group.items.length),
  });
  checkbox.dataset.key = `select ${group.id}`;
  const button = element(
    "button",
    {
      ariaExpanded: String(expanded.has(group.id)),
      onclick: () => {
        expanded.has(group.id) ? expanded.delete(group.id) : expanded.add(group.id);
        render();
      },
    },
    icon(group.icon),
    element(
      "span",
      { className: "body" },
      element(
        "span",
        { className: "row" },
        element("span", { textContent: group.name }),
        element("span", { className: "size", textContent: formatSize(group.size) }),
      ),
      element("progress", { max: largest, value: group.size, ariaHidden: "true" }),
    ),
    icon("chevron", "chevron"),
  );
  button.dataset.key = `expand ${group.id}`;
  return element("div", { className: "group" }, checkbox, button);
}

function itemRow(item) {
  const checkbox = element("input", {
    type: "checkbox",
    id: `item ${item.id}`,
    checked: selection.has(item.id),
    onchange: () => setSelected([item], !selection.has(item.id)),
  });
  checkbox.dataset.key = item.id;
  const label = element(
    "label",
    { htmlFor: checkbox.id, title: item.paths.join("\n") },
    element(
      "span",
      { className: "row" },
      element("span", { textContent: item.name }),
      element("span", { className: "size", textContent: formatSize(item.size) }),
    ),
    item.note ? element("span", { className: "note", textContent: item.note }) : null,
  );
  const reveal = element(
    "button",
    { className: "icon", title: "Show folder", ariaLabel: `Show folder of ${item.name}`,
      onclick: () => invoke("reveal", { id: item.id }) },
    icon("folder"),
  );
  return element("div", { className: "item" }, checkbox, label, reveal);
}

function browsing() {
  const items = selectedItems();
  const size = items.reduce((sum, item) => sum + item.size, 0);
  return [
    outcome && outcomeRow(),
    element(
      "div",
      { className: "actions" },
      items.length
        ? element("button", { textContent: "Deselect all", onclick: () => { selection.clear(); render(); } })
        : element("button", {
            textContent: "Select safe",
            title: "Selects caches that tools rebuild on their own",
            onclick: () => setSelected(allItems().filter((item) => item.safety === "safe"), true),
          }),
      element("button", {
        className: "primary push",
        textContent: items.length ? `Clear ${formatSize(size)}` : "Clear",
        disabled: !items.length,
        onclick: askToClear,
      }),
    ),
  ].filter(Boolean);
}

function confirming() {
  const items = selectedItems();
  const size = items.reduce((sum, item) => sum + item.size, 0);
  const careful = items.filter((item) => item.safety === "care")
    .sort((a, b) => b.size - a.size).map((item) => item.name);
  const named = careful.slice(0, 3);
  if (careful.length > 3) named.push(`${careful.length - 3} more`);
  return [
    element("strong", { textContent: `Permanently delete ${formatSize(size)} of caches?` }),
    careful.length ? warning(`Includes ${formatList(named)}. These may be slow or impossible to get back.`) : null,
    runningApps.length ? warning(`Quit ${formatList(runningApps)} first to avoid glitches.`) : null,
    element(
      "div",
      { className: "actions" },
      element("button", { className: "push", textContent: "Cancel", onclick: cancel }),
      element("button", { className: "danger", textContent: "Delete", onclick: confirmClear }),
    ),
  ].filter(Boolean);
}

const clearing = () => [element("p", { textContent: "Clearing…" })];

const warning = (text) => element("p", { className: "warning" }, icon("warning"), element("span", { textContent: text }));

function outcomeRow() {
  const first = outcome.failures[0];
  return element(
    "div",
    { className: "outcome" },
    element(
      "div",
      {},
      element("p", { textContent: outcome.error ?? `Cleared ${formatSize(outcome.freed)}` }),
      first
        ? element("p", {
            className: "note",
            textContent: `${outcome.failures.length} could not be deleted. First: ${first.path} (${first.reason})`,
          })
        : null,
    ),
    element("button", { className: "icon", ariaLabel: "Dismiss", onclick: () => { outcome = null; render(); } }, icon("close")),
  );
}

// MARK: Actions

async function refresh() {
  view = await invoke("view");
  const ids = new Set(allItems().map((item) => item.id));
  // Keep ticks while a scan is still filling the list in.
  if (!view.scanning) for (const id of selection) if (!ids.has(id)) selection.delete(id);
  render();
}

async function askToClear() {
  runningApps = await invoke("running_apps", { ids: selectedItems().map((item) => item.id) });
  outcome = null;
  phase = "confirming";
  render();
}

function cancel() {
  phase = "browsing";
  render();
}

async function confirmClear() {
  const ids = selectedItems().map((item) => item.id);
  phase = "clearing";
  render();
  try {
    outcome = await invoke("clear", { ids });
  } catch (error) {
    outcome = { error: `Clearing stopped: ${error}`, freed: 0, failures: [] };
  }
  selection.clear();
  phase = "browsing";
  await refresh();
}

// MARK: Start

find("rescan").append(icon("refresh"));
find("rescan").onclick = () => invoke("scan");
const settings = find("settings");
settings.querySelector("summary").append(icon("settings"));
settings.ontoggle = async () => {
  if (settings.open) find("login").checked = await invoke("opens_at_login");
};
find("login").onchange = async ({ target }) => {
  try {
    await invoke("set_opens_at_login", { enabled: target.checked });
  } catch (error) {
    outcome = { error: `Could not change the login setting: ${error}`, freed: 0, failures: [] };
    render();
  }
  target.checked = await invoke("opens_at_login");
};
find("quit").onclick = () => invoke("quit");
document.addEventListener("click", ({ target }) => {
  if (!settings.contains(target)) settings.open = false;
});
document.addEventListener("keydown", ({ key }) => {
  if (key !== "Escape") return;
  settings.open = false;
  if (phase === "confirming") cancel();
});

// A scan reports every item, so redraw at most once per frame.
let queued = false;
await listen("changed", () => {
  if (queued) return;
  queued = true;
  requestAnimationFrame(() => {
    queued = false;
    refresh();
  });
});
setInterval(render, 60_000);
await refresh();
