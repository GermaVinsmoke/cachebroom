// Line icons on a 24 by 24 grid. Group icons are named in catalog.json.
const shapes = {
  package: "M12 3l8 4.5v9L12 21l-8-4.5v-9zM4 7.5l8 4.5 8-4.5M12 12v9",
  tool: "M4 7l4-4 6 2v4l-2 2-4-2-2 1zM11 10l9 9-2 2-9-9",
  browser: "M3 5h18v14H3zM3 9h18M9 14l2 2 4-4",
  code: "M8 7l-5 5 5 5M16 7l5 5-5 5M14 4l-4 16",
  model: "M12 4v16M12 6a3 3 0 0 0-6 0 4 4 0 0 0-2 7 4 4 0 0 0 4 6 3 3 0 0 0 4-1M12 6a3 3 0 0 1 6 0 4 4 0 0 1 2 7 4 4 0 0 1-4 6 3 3 0 0 1-4-1",
  spark: "M10 4l2 6 6 2-6 2-2 6-2-6-6-2 6-2zM19 3v4M17 5h4",
  snow: "M12 3v18M4.2 7.5l15.6 9M19.800 7.500l-15.600 9M9.500 4.500L12 7l2.500-2.500M9.500 19.500L12 17l2.500 2.500",
  branch: "M6 8v8M6 8a2 2 0 1 0 0-4 2 2 0 0 0 0 4zM6 20a2 2 0 1 0 0-4 2 2 0 0 0 0 4zM18 10a2 2 0 1 0 0-4 2 2 0 0 0 0 4zM18 10c0 4-12 2-12 6",
  editor: "M9 4c-3 0-3 2-3 4s0 4-3 4c3 0 3 2 3 4s0 4 3 4M15 4c3 0 3 2 3 4s0 4 3 4c-3 0-3 2-3 4s0 4-3 4",
  globe: "M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM3 12h18M12 3c-5 5-5 13 0 18M12 3c5 5 5 13 0 18",
  app: "M3 5h18v14H3zM3 9h18M6 7h.01M9 7h.01",
  display: "M3 4h18v12H3zM8 20h8M12 16v4",
  unknown: "M3 6h6l2 2h10v11H3zM10.500 12a1.500 1.500 0 1 1 2 1.400c-.4.2-.5.4-.5 1M12 16.500h.01",
  refresh: "M20 12a8 8 0 1 1-2.500-5.800M20 3v4.500h-4.500",
  settings: "M4 7h9M17 7h3M4 17h3M11 17h9M15 9a2 2 0 1 0 0-4 2 2 0 0 0 0 4zM9 19a2 2 0 1 0 0-4 2 2 0 0 0 0 4z",
  chevron: "M8 4l8 8-8 8",
  folder: "M3 6h6l2 2h10v11H3z",
  warning: "M12 4l9 16H3zM12 10v5M12 17.500h.01",
  close: "M6 6l12 12M18 6L6 18",
};

export function icon(name, className = "") {
  const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
  svg.setAttribute("viewBox", "0 0 24 24");
  svg.setAttribute("aria-hidden", "true");
  if (className) svg.setAttribute("class", className);
  const path = document.createElementNS("http://www.w3.org/2000/svg", "path");
  path.setAttribute("d", shapes[name] ?? shapes.folder);
  svg.append(path);
  return svg;
}
