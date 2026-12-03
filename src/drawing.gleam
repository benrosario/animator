//// Drawing a program: call its draw function on the shape slider's value and
//// convert the list it returns into the Paths the animator renders.
////
//// The user's integers become the Float fields the geometry needs.

import errors.{type EvalError, BadDrawing, PathLimit}
import evaluator.{type GlobalFrame, type Value, VData, VInt, VList}
import gleam/int
import gleam/list
import gleam/result
import limits
import shape.{
  type Path, type Point, type Shape, Box, Circle, Color, Diamond, Disk, InkLine,
  Line, Path, Point, Rect, Star, Triangle,
}

/// Call the program's draw function on shape_slider, returning its list of
/// paths or the evaluation error, so the app can show failures.
pub fn try_draw(
  shape_slider: Int,
  global: GlobalFrame,
) -> Result(List(Path), EvalError) {
  case evaluator.run("draw", [VInt(shape_slider)], global) {
    Ok(VList(items)) ->
      // The step allowance bounds what evaluation can build, but the
      // renderer redraws every path each frame, so a finished drawing is
      // also capped.
      case list.length(items) > limits.path_limit {
        True -> Error(PathLimit)
        False -> list.try_map(items, to_path)
      }
    Ok(_) -> Error(BadDrawing("return value of draw is not a list"))
    Error(err) -> Error(err)
  }
}

fn to_path(v: Value) -> Result(Path, EvalError) {
  case v {
    VData("Path", [shape, VInt(start), VInt(end), VInt(thickness)]) -> {
      use s <- result.try(to_shape(shape))
      Ok(Path(
        s,
        int.to_float(start),
        int.to_float(end),
        int.to_float(thickness),
      ))
    }
    _ -> Error(BadDrawing("some element is not a well-formed path"))
  }
}

fn to_shape(v: Value) -> Result(Shape, EvalError) {
  case v {
    VData("Line", [start, end]) -> {
      use a <- result.try(to_point(start))
      use b <- result.try(to_point(end))
      Ok(Line(a, b))
    }
    VData("InkLine", [start, end, color]) -> {
      use a <- result.try(to_point(start))
      use b <- result.try(to_point(end))
      use c <- result.try(to_color(color))
      Ok(InkLine(a, b, c))
    }
    VData("Circle", [center, VInt(radius), color]) -> {
      use p <- result.try(to_point(center))
      use c <- result.try(to_color(color))
      use r <- result.try(positive_size(radius))
      Ok(Circle(p, r, c))
    }
    VData("Disk", [center, VInt(radius), color]) -> {
      use p <- result.try(to_point(center))
      use c <- result.try(to_color(color))
      use r <- result.try(positive_size(radius))
      Ok(Disk(p, r, c))
    }
    VData("Rect", [center, VInt(width), VInt(height), color]) -> {
      use p <- result.try(to_point(center))
      use c <- result.try(to_color(color))
      use w <- result.try(positive_size(width))
      use h <- result.try(positive_size(height))
      Ok(Rect(p, w, h, c))
    }
    VData("Box", [center, VInt(width), VInt(height), color]) -> {
      use p <- result.try(to_point(center))
      use c <- result.try(to_color(color))
      use w <- result.try(positive_size(width))
      use h <- result.try(positive_size(height))
      Ok(Box(p, w, h, c))
    }
    VData("Triangle", [center, VInt(radius), color]) -> {
      use p <- result.try(to_point(center))
      use c <- result.try(to_color(color))
      use r <- result.try(positive_size(radius))
      Ok(Triangle(p, r, c))
    }
    VData("Diamond", [center, VInt(radius), color]) -> {
      use p <- result.try(to_point(center))
      use c <- result.try(to_color(color))
      use r <- result.try(positive_size(radius))
      Ok(Diamond(p, r, c))
    }
    VData("Star", [center, VInt(radius), color]) -> {
      use p <- result.try(to_point(center))
      use c <- result.try(to_color(color))
      use r <- result.try(positive_size(radius))
      Ok(Star(p, r, c))
    }
    _ -> Error(BadDrawing("a Path's shape must be a recognized shape"))
  }
}

fn to_color(v: Value) -> Result(shape.Color, EvalError) {
  case v {
    VData("Color", [VInt(r), VInt(g), VInt(b)]) ->
      Ok(Color(channel(r), channel(g), channel(b)))
    _ -> Error(BadDrawing("expected a Color"))
  }
}

fn channel(n: Int) -> Int {
  int.clamp(n, 0, 255)
}

fn positive_size(size: Int) -> Result(Float, EvalError) {
  case size > 0 {
    True -> Ok(int.to_float(size))
    False -> Error(BadDrawing("a shape's size must be positive"))
  }
}

fn to_point(v: Value) -> Result(Point, EvalError) {
  case v {
    VData("Point", [VInt(x), VInt(y)]) ->
      Ok(Point(int.to_float(x), int.to_float(y)))
    _ -> Error(BadDrawing("expected a Point"))
  }
}
