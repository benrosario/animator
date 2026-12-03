//// The drawing Path types produced by the evaluator and rendered by the
//// animator.
////
//// The canvas maps a 1000-wide box centred on the origin onto its full size, and
//// x, y, and thickness are all in those units.

/// A point in world coordinates.
pub type Point {
  Point(x: Float, y: Float)
}

/// A stroke or fill colour. Channels are 0–255.
pub type Color {
  Color(r: Int, g: Int, b: Int)
}

pub type Shape {
  Line(start: Point, end: Point)
  // A line that carries its own colour. Line itself stays uncoloured so existing
  // drawings and the autograder keep drawing white segments.
  InkLine(start: Point, end: Point, color: Color)
  Circle(center: Point, radius: Float, color: Color)
  Disk(center: Point, radius: Float, color: Color)
  // width and height are the full side lengths, in world units.
  Rect(center: Point, width: Float, height: Float, color: Color)
  Box(center: Point, width: Float, height: Float, color: Color)
  Triangle(center: Point, radius: Float, color: Color)
  Diamond(center: Point, radius: Float, color: Color)
  Star(center: Point, radius: Float, color: Color)
}

pub type Path {
  // start and end are the times (in tenths of a second) between which the path is
  // drawn: the reveal runs linearly from nothing at start to the complete shape at
  // end. A path with end <= start appears complete the moment it starts.
  Path(shape: Shape, start: Float, end: Float, thickness: Float)
}
