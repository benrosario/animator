// Drag or click a palette shape onto the drawing. The palette buttons carry
// data-place-shape. Drops and clicks anywhere in the drawing pane (not only on
// the square canvas) count, and the edit of the source is a single left-to-right
// scan so a click cannot stall the page.

const PLACED = "// @placed";

let handler = null;
let armed = "";
let listening = false;
let ignoreClickUntil = 0;
// Preview drawn under the pointer: armed shape, its size in world units, and
// how a drop there is coloured. `dragging` overrides the armed name during a drag.
let cursor = {
  kind: "",
  size: 40,
  picked: "#ff4d4d",
};
let dragging = "";
let lastPointer = null;

export function setArmed(name) {
  armed = name || "";
}

export function setCursor(kind, size, picked) {
  cursor = {
    kind: kind || "",
    size: clampSize(size),
    picked: /^#[0-9a-fA-F]{6}$/.test(picked) ? picked : "#ff4d4d",
  };
  if (lastPointer) showGhost(lastPointer.x, lastPointer.y);
}

export function listen(onPlace) {
  handler = onPlace;
  if (listening) return;
  listening = true;

  document.addEventListener("dragstart", (event) => {
    const el = event.target?.closest?.("[data-place-shape]");
    if (!el || !event.dataTransfer) return;
    const shape = el.dataset.placeShape ?? "";
    event.dataTransfer.setData("text/plain", shape);
    event.dataTransfer.effectAllowed = "copy";
    // The ghost is the cursor. A blank drag image keeps the button's snapshot
    // from riding along beside it.
    const blank = document.createElement("canvas");
    blank.width = 1;
    blank.height = 1;
    event.dataTransfer.setDragImage(blank, 0, 0);
    dragging = isShape(shape) ? shape : "";
  });

  document.addEventListener("dragover", (event) => {
    const canvas = drawingCanvas(event);
    if (!canvas) {
      hideGhost();
      return;
    }
    event.preventDefault();
    if (event.dataTransfer) event.dataTransfer.dropEffect = "copy";
    canvas.classList.add("canvas-drop");
    showGhost(event.clientX, event.clientY);
  });

  document.addEventListener("dragleave", (event) => {
    const stage = document.querySelector(".stage");
    const canvas = document.getElementById("animation-canvas");
    if (!canvas || !stage) return;
    const next = event.relatedTarget;
    if (next && stage.contains(next)) return;
    canvas.classList.remove("canvas-drop");
  });

  document.addEventListener("dragend", () => {
    dragging = "";
    hideGhost();
  });

  document.addEventListener("pointermove", (event) => {
    if (dragging) return;
    const canvas = drawingCanvas(event);
    if (!canvas || !cursor.kind) {
      hideGhost();
      return;
    }
    showGhost(event.clientX, event.clientY);
  });

  document.addEventListener("drop", (event) => {
    const canvas = drawingCanvas(event);
    if (!canvas || !handler) return;
    event.preventDefault();
    canvas.classList.remove("canvas-drop");
    // A drop is also a click. Swallow that click so it does not place twice.
    ignoreClickUntil = performance.now() + 400;
    const shape = event.dataTransfer?.getData("text/plain") ?? "";
    if (!isShape(shape)) return;
    const [x, y] = pointOn(canvas, event.clientX, event.clientY);
    handler(shape, x, y);
  });

  document.addEventListener("click", (event) => {
    if (!armed || !handler) return;
    if (performance.now() < ignoreClickUntil) return;
    const canvas = drawingCanvas(event);
    if (!canvas) return;
    const [x, y] = pointOn(canvas, event.clientX, event.clientY);
    handler(armed, x, y);
  });
}

function isShape(shape) {
  return (
    shape === "line" ||
    shape === "circle" ||
    shape === "disk" ||
    shape === "rect" ||
    shape === "box" ||
    shape === "triangle" ||
    shape === "diamond" ||
    shape === "star"
  );
}

// The canvas when the pointer is actually on it. The margin around the square
// is a dead zone: those events are ignored.
function drawingCanvas(event) {
  const canvas = document.getElementById("animation-canvas");
  const target = event.target;
  if (!canvas || !(target instanceof Node)) return null;
  if (target !== canvas && !canvas.contains(target)) return null;
  return canvas;
}

export function worldPoint(clientX, clientY) {
  const canvas = document.getElementById("animation-canvas");
  if (!canvas) return [0, 0];
  return pointOn(canvas, clientX, clientY);
}

function pointOn(canvas, clientX, clientY) {
  const rect = canvas.getBoundingClientRect();
  const w = rect.width || 1;
  const h = rect.height || 1;
  const x = Math.round(((clientX - rect.left) / w) * 1000 - 500);
  const y = Math.round(((clientY - rect.top) / h) * 1000 - 500);
  return [clamp(x), clamp(y)];
}

function clamp(n) {
  return n < -500 ? -500 : n > 500 ? 500 : n;
}

function clampSize(n) {
  const size = Number(n);
  if (!Number.isFinite(size)) return 40;
  return size < 8 ? 8 : size > 400 ? 400 : Math.round(size);
}

// A preview of the shape about to be placed, anchored on the drop point and
// sized in the canvas's own pixels. The real cursor is hidden while it shows.
function showGhost(clientX, clientY) {
  const canvas = document.getElementById("animation-canvas");
  const kind = dragging || cursor.kind;
  if (!canvas || !kind) {
    hideGhost();
    return;
  }
  lastPointer = { x: clientX, y: clientY };
  const rect = canvas.getBoundingClientRect();
  const scale = rect.width / 1000;
  const [wx, wy] = pointOn(canvas, clientX, clientY);
  const ghost = ensureGhost();
  ghost.innerHTML = shapeSvg(kind, cursor.size, scale, wx, cursor.picked);
  ghost.style.display = "block";
  ghost.style.transform = `translate(${clientX}px, ${clientY}px)`;
  canvas.classList.add("placing");
}

function hideGhost() {
  lastPointer = null;
  const ghost = document.getElementById("place-ghost");
  if (ghost) ghost.style.display = "none";
  document.getElementById("animation-canvas")?.classList.remove("placing");
}

function ensureGhost() {
  let ghost = document.getElementById("place-ghost");
  if (ghost) return ghost;
  ghost = document.createElement("div");
  ghost.id = "place-ghost";
  ghost.setAttribute("aria-hidden", "true");
  document.body.appendChild(ghost);
  return ghost;
}

// SVG centred on the drop point (the line's start). Lengths are in canvas pixels.
function shapeSvg(kind, size, scale, worldX, color) {
  const sw = Math.max(1.5, 3 * scale);
  const stroke = `stroke="${color}" stroke-width="${sw}" stroke-linejoin="round" stroke-linecap="round"`;
  let body = "";
  if (kind === "line") {
    const x2 = worldX > 420 ? worldX - size : worldX + size;
    const dx = (Math.max(-500, Math.min(500, x2)) - worldX) * scale;
    body = `<line x1="0" y1="0" x2="${dx}" y2="0" fill="none" ${stroke}/>`;
  } else if (kind === "circle" || kind === "disk") {
    const fill = kind === "disk" ? color : "none";
    body = `<circle cx="0" cy="0" r="${size * scale}" fill="${fill}" ${stroke}/>`;
  } else if (kind === "rect" || kind === "box") {
    const w = size * scale;
    const h = Math.max(Math.floor((size * 2) / 3), 1) * scale;
    const fill = kind === "box" ? color : "none";
    body = `<rect x="${-w / 2}" y="${-h / 2}" width="${w}" height="${h}" fill="${fill}" ${stroke}/>`;
  } else if (kind === "triangle") {
    body = polygon(3, size * scale, color, true, sw);
  } else if (kind === "diamond") {
    body = polygon(4, size * scale, color, true, sw);
  } else if (kind === "star") {
    body = starPolygon(size * scale, color, sw);
  }
  return `<svg xmlns="http://www.w3.org/2000/svg" width="1" height="1" overflow="visible">${body}</svg>`;
}

function polygon(n, radius, color, filled, sw) {
  const pts = [];
  for (let i = 0; i < n; i++) {
    const t = -Math.PI / 2 + (i / n) * Math.PI * 2;
    pts.push(`${(Math.cos(t) * radius).toFixed(2)},${(Math.sin(t) * radius).toFixed(2)}`);
  }
  const fill = filled ? color : "none";
  return `<polygon points="${pts.join(" ")}" fill="${fill}" stroke="${color}" stroke-width="${sw}" stroke-linejoin="round"/>`;
}

function starPolygon(radius, color, sw) {
  const pts = [];
  for (let i = 0; i < 10; i++) {
    const t = -Math.PI / 2 + i * 0.6283185307179586;
    const r = i % 2 === 0 ? radius : radius * 0.4;
    pts.push(`${(Math.cos(t) * r).toFixed(2)},${(Math.sin(t) * r).toFixed(2)}`);
  }
  return `<polygon points="${pts.join(" ")}" fill="${color}" stroke="${color}" stroke-width="${sw}" stroke-linejoin="round"/>`;
}

// Insert `expr` (an InkLine, Circle, or Disk call) into the first draw function.
// Returns [true, source] or [false, message]. One pass, no recursion.
export function splice(source, expr) {
  const fnAt = indexOfCode(source, "fn draw(", 0);
  if (fnAt < 0) {
    return [false, "This drawing has no draw function to add a shape to."];
  }
  const open = indexOfCode(source, "{", fnAt);
  if (open < 0) {
    return [false, "The draw function has no body to add a shape to."];
  }
  const close = matchFrom(source, open + 1, 1, "{", "}");
  if (close < 0) {
    return [false, "The draw function's braces don't match, so a shape can't be added."];
  }
  const inner = source.slice(open + 1, close);
  if (inner.includes(PLACED)) return insertIntoPlaced(source, open + 1, expr);
  return [true, wrapBody(source, open + 1, close, inner, expr)];
}

function insertIntoPlaced(source, innerStart, expr) {
  const mark = source.indexOf(PLACED, innerStart);
  if (mark < 0) {
    return [false, "The placed-shape list is missing. Remove the // @placed line, or add the list back."];
  }
  const close = matchFrom(source, mark + PLACED.length, 1, "[", "]");
  if (close < 0) {
    return [false, "The placed-shape list is missing. Remove the // @placed line, or add the list back."];
  }
  const already = countOf(source.slice(mark, close), "Path(");
  const line = "      " + pathSource(expr, already) + ",\n";
  const at = lineStart(source, close);
  return [true, source.slice(0, at) + line + source.slice(at)];
}

function wrapBody(source, innerStart, innerEnd, inner, expr) {
  const wrapped =
    "\n  list.append(\n    {\n" +
    indent(inner.trim(), "      ") +
    "\n    },\n    [\n      " +
    PLACED +
    "\n      " +
    pathSource(expr, 0) +
    ",\n    ]\n  )\n";
  return source.slice(0, innerStart) + wrapped + source.slice(innerEnd);
}

function pathSource(expr, index) {
  const start = index * 4;
  // Two seconds of pen travel, so the outline is visibly traced.
  const end = start + 20;
  return "Path(" + expr + ", " + start + ", " + end + ", 3)";
}

function indent(text, pad) {
  return text
    .split("\n")
    .map((line) => (line.trim() === "" ? "" : pad + line.trim()))
    .join("\n");
}

function countOf(haystack, needle) {
  let n = 0;
  let i = 0;
  while (i <= haystack.length) {
    const at = haystack.indexOf(needle, i);
    if (at < 0) return n;
    n += 1;
    i = at + needle.length;
  }
  return n;
}

function lineStart(source, index) {
  const nl = source.lastIndexOf("\n", index - 1);
  return nl < 0 ? 0 : nl + 1;
}

function indexOfCode(source, needle, from) {
  let i = from;
  while (i < source.length) {
    if (source[i] === '"') {
      i = skipString(source, i + 1);
      continue;
    }
    if (source[i] === "/" && source[i + 1] === "/") {
      const nl = source.indexOf("\n", i);
      i = nl < 0 ? source.length : nl + 1;
      continue;
    }
    if (source.startsWith(needle, i)) return i;
    i += 1;
  }
  return -1;
}

function matchFrom(source, i, depth, openCh, closeCh) {
  while (i < source.length) {
    const c = source[i];
    if (c === '"') {
      i = skipString(source, i + 1);
      continue;
    }
    if (c === "/" && source[i + 1] === "/") {
      const nl = source.indexOf("\n", i);
      i = nl < 0 ? source.length : nl + 1;
      continue;
    }
    if (c === closeCh) {
      depth -= 1;
      if (depth === 0) return i;
    } else if (c === openCh) {
      depth += 1;
    }
    i += 1;
  }
  return -1;
}

function skipString(source, i) {
  while (i < source.length) {
    if (source[i] === "\\") {
      i += 2;
      continue;
    }
    if (source[i] === '"') return i + 1;
    i += 1;
  }
  return i;
}
