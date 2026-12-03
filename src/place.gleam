//// Placing a shape onto the drawing.
////
//// A drop (or a click, once a shape is selected) appends one literal Path to
//// the draw function's source. Every shape uses the colour chosen in the
//// colour selector.

import gleam/int
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import lustre/attribute as attr
import lustre/effect.{type Effect}
import lustre/element.{type Element}
import lustre/element/html
import lustre/event

/// Which palette shape is armed for a click on the canvas.
pub type PlaceShape {
  PlaceLine
  PlaceCircle
  PlaceDisk
  PlaceRect
  PlaceBox
  PlaceTriangle
  PlaceDiamond
  PlaceStar
}

// ── Pointer events (place_ffi.mjs) ────────────────────────────────────────────

@external(javascript, "./place_ffi.mjs", "listen")
fn do_listen(on_place: fn(String, Int, Int) -> Nil) -> Nil

@external(javascript, "./place_ffi.mjs", "setArmed")
fn do_set_armed(name: String) -> Nil

@external(javascript, "./place_ffi.mjs", "splice")
fn do_splice(source: String, expr: String) -> #(Bool, String)

/// Listen for a shape dropped or clicked onto the drawing. The callback receives
/// the palette name ("line", "circle", or "disk") and the point in world
/// coordinates. A click places only the shape passed to set_armed.
pub fn listen(on_place: fn(String, Int, Int) -> msg) -> Effect(msg) {
  effect.from(fn(dispatch) {
    do_listen(fn(kind, x, y) { dispatch(on_place(kind, x, y)) })
  })
}

/// The palette shape a click on the drawing should place, or "" for none.
/// Clicks with no shape armed are ignored, so they do not re-render the page.
pub fn set_armed(name: String) -> Effect(msg) {
  effect.from(fn(_dispatch) { do_set_armed(name) })
}

@external(javascript, "./place_ffi.mjs", "setCursor")
fn do_set_cursor(kind: String, size: Int, picked: String) -> Nil

/// What the canvas cursor previews: the armed shape (or "" for none), its size
/// in world units, and the selected colour.
pub fn set_cursor(kind: String, size: Int, picked: String) -> Effect(msg) {
  effect.from(fn(_dispatch) { do_set_cursor(kind, size, picked) })
}

// ── Source editing ────────────────────────────────────────────────────────────

/// Insert one shape at (x, y) into source, in the selected colour.
pub fn insert(
  source: String,
  kind: String,
  x: Int,
  y: Int,
  picked: String,
  size: Int,
) -> Result(String, String) {
  let x = int.clamp(x, -500, 500)
  let y = int.clamp(y, -500, 500)
  use expr <- result.try(shape_expr(
    kind,
    x,
    y,
    parse_hex(picked),
    int.clamp(size, 8, 400),
  ))
  let #(ok, text) = do_splice(source, expr)
  case ok {
    True -> Ok(text)
    False -> Error(text)
  }
}

// `#rrggbb` from the colour input. Anything else becomes white.
fn parse_hex(hex: String) -> #(Int, Int, Int) {
  let raw = case string.starts_with(hex, "#") {
    True -> string.drop_start(hex, 1)
    False -> hex
  }
  case string.length(raw) == 6 {
    True -> #(
      hex_byte(string.slice(raw, 0, 2)),
      hex_byte(string.slice(raw, 2, 2)),
      hex_byte(string.slice(raw, 4, 2)),
    )
    False -> #(255, 255, 255)
  }
}

fn hex_byte(digits: String) -> Int {
  case int.base_parse(digits, 16) {
    Ok(n) -> int.clamp(n, 0, 255)
    Error(_) -> 255
  }
}

fn shape_expr(
  kind: String,
  x: Int,
  y: Int,
  color: #(Int, Int, Int),
  size: Int,
) -> Result(String, String) {
  let c = color_expr(color)
  let point = "Point(" <> int.to_string(x) <> ", " <> int.to_string(y) <> ")"
  let n = int.to_string(size)
  // Rectangles stay wider than they are tall: height is two thirds of the width.
  let height = int.to_string(int.max(size * 2 / 3, 1))
  case kind {
    "line" -> {
      let x2 = case x > 420 {
        True -> x - size
        False -> x + size
      }
      let end =
        "Point("
        <> int.to_string(int.clamp(x2, -500, 500))
        <> ", "
        <> int.to_string(y)
        <> ")"
      Ok("InkLine(" <> point <> ", " <> end <> ", " <> c <> ")")
    }
    "circle" -> Ok("Circle(" <> point <> ", " <> n <> ", " <> c <> ")")
    "disk" -> Ok("Disk(" <> point <> ", " <> n <> ", " <> c <> ")")
    "rect" -> Ok("Rect(" <> point <> ", " <> n <> ", " <> height <> ", " <> c <> ")")
    "box" -> Ok("Box(" <> point <> ", " <> n <> ", " <> height <> ", " <> c <> ")")
    "triangle" -> Ok("Triangle(" <> point <> ", " <> n <> ", " <> c <> ")")
    "diamond" -> Ok("Diamond(" <> point <> ", " <> n <> ", " <> c <> ")")
    "star" -> Ok("Star(" <> point <> ", " <> n <> ", " <> c <> ")")
    _ -> Error("That shape is not on the palette.")
  }
}

fn color_expr(color: #(Int, Int, Int)) -> String {
  let #(r, g, b) = color
  "Color("
  <> int.to_string(r)
  <> ", "
  <> int.to_string(g)
  <> ", "
  <> int.to_string(b)
  <> ")"
}

// ── Palette and colour selector ───────────────────────────────────────────────

pub fn shape_name(shape: PlaceShape) -> String {
  case shape {
    PlaceLine -> "line"
    PlaceCircle -> "circle"
    PlaceDisk -> "disk"
    PlaceRect -> "rect"
    PlaceBox -> "box"
    PlaceTriangle -> "triangle"
    PlaceDiamond -> "diamond"
    PlaceStar -> "star"
  }
}

/// The shape menu. Each entry can be dragged onto the canvas. Clicking one arms
/// it, and the next click on the canvas places it.
pub fn view_palette(
  armed: Option(PlaceShape),
  on_arm: fn(PlaceShape) -> msg,
) -> Element(msg) {
  html.div([attr.class("tool-group")], [
    html.span([attr.class("tool-label")], [html.text("shapes")]),
    shape_button(armed, PlaceLine, "line", "swatch-line", on_arm),
    shape_button(armed, PlaceCircle, "circle", "swatch-circle", on_arm),
    shape_button(armed, PlaceDisk, "disk", "swatch-disk", on_arm),
    shape_button(armed, PlaceRect, "rect", "swatch-rect", on_arm),
    shape_button(armed, PlaceBox, "box", "swatch-box", on_arm),
    shape_button(armed, PlaceTriangle, "triangle", "swatch-triangle", on_arm),
    shape_button(armed, PlaceDiamond, "diamond", "swatch-diamond", on_arm),
    shape_button(armed, PlaceStar, "star", "swatch-star", on_arm),
    html.p([attr.class("tool-hint")], [
      html.text("Drag onto the drawing, or select one and click it."),
    ]),
  ])
}

/// Length of a line, or the radius or width of the other shapes, in world units.
pub fn view_size(
  armed: Option(PlaceShape),
  size: Int,
  on_size: fn(String) -> msg,
) -> Element(msg) {
  html.div([attr.class("tool-group")], [
    html.span([attr.class("tool-label")], [
      html.text(size_label(armed) <> " " <> int.to_string(size)),
    ]),
    html.input([
      attr.type_("range"),
      attr.class("size-slider"),
      attr.min("8"),
      attr.max("400"),
      attr.step("1"),
      attr.value(int.to_string(size)),
      attr.attribute("aria-label", size_label(armed)),
      event.on_input(on_size),
    ]),
    html.p([attr.class("tool-hint")], [html.text(size_hint(armed))]),
  ])
}

fn size_label(armed: Option(PlaceShape)) -> String {
  case armed {
    Some(PlaceLine) -> "length"
    Some(PlaceRect) | Some(PlaceBox) -> "size"
    Some(_) -> "radius"
    None -> "size"
  }
}

fn size_hint(armed: Option(PlaceShape)) -> String {
  case armed {
    Some(PlaceLine) -> "How long the line is."
    Some(PlaceRect) | Some(PlaceBox) ->
      "Width of the rectangle. The height is two thirds of this."
    Some(_) -> "Radius of the shape."
    None -> "Length of a line, or the radius of another shape."
  }
}

fn shape_button(
  armed: Option(PlaceShape),
  shape: PlaceShape,
  label: String,
  swatch: String,
  on_arm: fn(PlaceShape) -> msg,
) -> Element(msg) {
  let on = case armed {
    Some(current) -> current == shape
    None -> False
  }
  html.button(
    [
      attr.type_("button"),
      attr.draggable(True),
      attr.attribute("data-place-shape", shape_name(shape)),
      attr.class(chip_class(on)),
      attr.attribute("title", "Drag onto the drawing"),
      event.on_click(on_arm(shape)),
    ],
    [
      html.span([attr.class("swatch " <> swatch)], []),
      html.span([], [html.text(label)]),
    ],
  )
}

/// The colour selector. Placed shapes use this colour.
pub fn view_color(picked: String, on_pick: fn(String) -> msg) -> Element(msg) {
  html.div([attr.class("tool-group")], [
    html.span([attr.class("tool-label")], [html.text("color")]),
    html.input([
      attr.type_("color"),
      attr.class("color-picker"),
      attr.value(picked),
      attr.attribute("aria-label", "color"),
      event.on_input(on_pick),
    ]),
  ])
}

fn chip_class(on: Bool) -> String {
  case on {
    True -> "chip on"
    False -> "chip"
  }
}
