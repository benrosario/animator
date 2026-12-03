//// Convert each shape into a list of points called a RenderPath.

import gleam/float
import gleam/int
import gleam/list
import shape.{
  type Color, type Path, type Point, Box, Circle, Diamond, Disk, InkLine, Line,
  Point, Rect, Star, Triangle,
}

/// One path as canvas.mjs setDrawing consumes it (field by field): the
/// polyline, stroke colour/width, and the start and end times (in tenths of a second)
/// between which the reveal runs — so the renderer's clock needs no shape
/// knowledge.
pub type RenderPath {
  RenderPath(
    points: List(Point),
    thickness: Float,
    color: String,
    start: Float,
    end: Float,
    // When True, the pen fills the sector it has swept as well as stroking
    // the outline. The shape is solid once the outline has closed.
    filled: Bool,
  )
}

// ── The canvas (canvas.mjs) ───────────────────────────────────────────────────

/// Replace the drawing being animated in the page's
/// `<canvas id="animation-canvas">` element. If that element doesn't appear within
/// about 10 seconds, this logs an error to the browser console. This keeps the
/// current time, so a drawing that replaces a finished one appears complete. To
/// animate it from the start, also call reset_clock.
@external(javascript, "./canvas.mjs", "setDrawing")
pub fn set_drawing(paths: List(RenderPath)) -> Nil

/// Set the animation's speed, as a multiple of its normal speed: 1.0 is normal and
/// is where it starts, 0.0 pauses, and a negative rate plays it backward.
/// Time stops at the start of the drawing and when its last path finishes, so
/// playing a finished drawing again takes a call to reset_clock.
@external(javascript, "./canvas.mjs", "setSpeed")
pub fn set_speed(rate: Float) -> Nil

/// Jump the animation back to its start, where the canvas is empty.
@external(javascript, "./canvas.mjs", "resetClock")
pub fn reset_clock() -> Nil

pub fn render_path(path: Path, color: String) -> RenderPath {
  case path.shape {
    Line(a, b) ->
      RenderPath([a, b], path.thickness, color, path.start, path.end, False)
    InkLine(a, b, ink) ->
      RenderPath(
        [a, b],
        path.thickness,
        css_color(ink),
        path.start,
        path.end,
        False,
      )
    Circle(center, radius, ink) ->
      RenderPath(
        circle_points(center, radius),
        path.thickness,
        css_color(ink),
        path.start,
        path.end,
        False,
      )
    Disk(center, radius, ink) ->
      RenderPath(
        circle_points(center, radius),
        path.thickness,
        css_color(ink),
        path.start,
        path.end,
        True,
      )
    Rect(center, width, height, ink) ->
      RenderPath(
        rect_points(center, width, height),
        path.thickness,
        css_color(ink),
        path.start,
        path.end,
        False,
      )
    Box(center, width, height, ink) ->
      RenderPath(
        rect_points(center, width, height),
        path.thickness,
        css_color(ink),
        path.start,
        path.end,
        True,
      )
    Triangle(center, radius, ink) ->
      RenderPath(
        regular_points(center, radius, 3, -1.5707963267948966),
        path.thickness,
        css_color(ink),
        path.start,
        path.end,
        True,
      )
    Diamond(center, radius, ink) ->
      RenderPath(
        regular_points(center, radius, 4, -1.5707963267948966),
        path.thickness,
        css_color(ink),
        path.start,
        path.end,
        True,
      )
    Star(center, radius, ink) ->
      RenderPath(
        star_points(center, radius),
        path.thickness,
        css_color(ink),
        path.start,
        path.end,
        True,
      )
  }
}

fn css_color(color: Color) -> String {
  "rgb("
  <> int.to_string(color.r)
  <> ", "
  <> int.to_string(color.g)
  <> ", "
  <> int.to_string(color.b)
  <> ")"
}

// A closed loop of `segments` straight pieces. The last point repeats the first
// so the stroke meets itself. Sampling happens here, in floats, so a circle stays
// smooth even though the draw language only stores integer points.
fn circle_points(center: Point, radius: Float) -> List(Point) {
  let segments = 48
  // Stop one step short of a full turn, then repeat the first point exactly.
  // Sampling the last step with sin/cos does not land back on the start, which
  // left a slit in a filled disk.
  close_loop(points_from(center, radius, segments, 0, []))
}

fn rect_points(
  center: Point,
  width: Float,
  height: Float,
) -> List(Point) {
  let hx = width /. 2.0
  let hy = height /. 2.0
  close_loop([
    Point(center.x -. hx, center.y -. hy),
    Point(center.x +. hx, center.y -. hy),
    Point(center.x +. hx, center.y +. hy),
    Point(center.x -. hx, center.y +. hy),
  ])
}

// `n` vertices of a regular polygon, then the first vertex again so the stroke
// meets itself. `rotation` is the angle of the first vertex, in radians.
fn regular_points(
  center: Point,
  radius: Float,
  n: Int,
  rotation: Float,
) -> List(Point) {
  close_loop(vertices(center, radius, n, rotation, 0, []))
}

fn vertices(
  center: Point,
  radius: Float,
  n: Int,
  rotation: Float,
  i: Int,
  acc: List(Point),
) -> List(Point) {
  case i >= n {
    True -> list.reverse(acc)
    False -> {
      let t = rotation +. int.to_float(i) /. int.to_float(n) *. 6.283185307179586
      vertices(center, radius, n, rotation, i + 1, [
        Point(center.x +. radius *. cos(t), center.y +. radius *. sin(t)),
        ..acc
      ])
    }
  }
}

// A five-point star: outer and inner vertices alternate. The last point repeats
// the first so the outline closes.
fn star_points(center: Point, radius: Float) -> List(Point) {
  close_loop(star_vertices(center, radius, radius *. 0.4, 0, []))
}

fn star_vertices(
  center: Point,
  outer: Float,
  inner: Float,
  i: Int,
  acc: List(Point),
) -> List(Point) {
  case i >= 10 {
    True -> list.reverse(acc)
    False -> {
      let t = -1.5707963267948966 +. int.to_float(i) *. 0.6283185307179586
      let radius = case i % 2 == 0 {
        True -> outer
        False -> inner
      }
      star_vertices(center, outer, inner, i + 1, [
        Point(center.x +. radius *. cos(t), center.y +. radius *. sin(t)),
        ..acc
      ])
    }
  }
}

fn close_loop(points: List(Point)) -> List(Point) {
  case points {
    [first, ..] -> list.append(points, [first])
    _ -> points
  }
}

fn points_from(
  center: Point,
  radius: Float,
  segments: Int,
  i: Int,
  acc: List(Point),
) -> List(Point) {
  case i >= segments {
    True -> list.reverse(acc)
    False -> {
      let t =
        int.to_float(i) /. int.to_float(segments) *. 6.283185307179586
      let p =
        Point(
          center.x +. radius *. cos(t),
          center.y +. radius *. sin(t),
        )
      points_from(center, radius, segments, i + 1, [p, ..acc])
    }
  }
}

fn sin(x: Float) -> Float {
  let pi = 3.141592653589793
  let tau = 6.283185307179586
  let turns = float.floor(x /. tau)
  let x = x -. turns *. tau
  let x = case x >. pi {
    True -> x -. tau
    False -> x
  }
  // Taylor series on [-pi, pi]. Seven terms keep a radius-500 circle within
  // a fraction of a world unit.
  let x2 = x *. x
  let t1 = x
  let t2 = t1 *. x2 /. 6.0
  let t3 = t2 *. x2 /. 20.0
  let t4 = t3 *. x2 /. 42.0
  let t5 = t4 *. x2 /. 72.0
  let t6 = t5 *. x2 /. 110.0
  let t7 = t6 *. x2 /. 156.0
  t1 -. t2 +. t3 -. t4 +. t5 -. t6 +. t7
}

fn cos(x: Float) -> Float {
  sin(x +. 1.5707963267948966)
}
