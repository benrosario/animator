//// Animator -- an application for program-generated drawings.

import builtins
import data.{type Library}
import drawing
import editor
import errors
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import lustre
import lustre/attribute as attr
import lustre/effect.{type Effect}
import lustre/element.{type Element}
import lustre/element/html
import lustre/event
import parser
import place.{type PlaceShape}
import render
import shape.{type Path}

/// Your app's public address, once you've deployed it in Problem 13, such as
/// "https://your-username.github.io/animator/".
pub const public_url = "https://benrosario.github.io/animator/"

/// Set to True if you would like your app's URL included in the course gallery.
pub const include_app_in_gallery = False

/// A link to your video from Problem 14, which anyone with the link can watch.
pub const video_url = ""

/// Set to True if you would like your video included in the course gallery.
pub const include_video_in_gallery = False

const default_shape_slider = 10

const default_speed = 1.0

// ── Model ──────────────────────────────────────────────────────────────────────

pub type Model {
  Model(
    // The code in the editor.
    source: String,
    // Whether the code editor is shown.
    code_open: Bool,
    output: String,
    // Value passed to draw as shape_slider, in [0, 100].
    shape_slider: Int,
    // Saved drawings (name + source), restored from localStorage on load.
    library: Library,
    // Palette shape armed for a click on the canvas. A drag does not need it.
    armed: Option(PlaceShape),
    // Colour of the next placed shape, as `#rrggbb`.
    picked: String,
    // Length of a placed line, or the radius or width of another shape.
    place_size: Int,
  )
}

pub type Msg {
  SetCode(String)
  SetShapeSlider(Int)
  SetSpeed(Float)
  // The drawing <select>: an existing name, or data.new_option for "new".
  SelectDrawing(String)
  // After the name prompt succeeds, create and open that drawing.
  CreateDrawing(String)

  // Layout controls
  ToggleCode

  // Palette: arm a shape, or choose its colour.
  ArmShape(PlaceShape)
  SetPicked(String)
  // Length, radius, or width of the next placed shape, as the slider's text.
  SetPlaceSize(String)
  // A shape dropped or clicked onto the drawing: palette name and world coordinates.
  Place(String, Int, Int)
}

// ── Init ───────────────────────────────────────────────────────────────────────

pub fn init(_flags: Nil) -> #(Model, Effect(Msg)) {
  let library = data.load()
  let source = data.current_source(library)
  let model =
    Model(
      source: source,
      code_open: True,
      output: "",
      shape_slider: default_shape_slider,
      library: library,
      armed: None,
      picked: "#ff4d4d",
      place_size: 40,
    )
  #(
    model,
    // Mount the restored drawing and evaluate it (may be broken → show error).
    effect.batch([
      open_drawing(source),
      place.listen(Place),
      place.set_armed(""),
      sync_cursor(model),
    ]),
  )
}

// Parse and evaluate a draw function at the given shape-slider value, returning
// the rendered paths on success, or a human-readable message on failure.
fn run_source(shape_slider: Int, source: String) -> Result(List(Path), String) {
  case parser.parse_program(source, builtins.global_frame()) {
    Error(msg) -> Error(msg)
    Ok(program) ->
      drawing.try_draw(shape_slider, program)
      // Convert Error(EvalError) to Error(String) with a useful error message.
      |> result.map_error(errors.error_message)
  }
}

// ── Update ─────────────────────────────────────────────────────────────────────

pub fn update(model: Model, msg: Msg) -> #(Model, Effect(Msg)) {
  case msg {
    ToggleCode -> #(Model(..model, code_open: !model.code_open), effect.none())

    // After each keystroke, save the typed source and animate (or clear on error).
    SetCode(text) -> {
      let library = data.set_current_source(model.library, text)
      data.save(library)
      case run_source(model.shape_slider, text) {
        Ok(paths) -> #(
          Model(..model, library: library, output: "", source: text),
          push_drawing(paths, True),
        )
        // Broken code: keep the text, show the error, and draw nothing.
        Error(msg) -> #(
          Model(..model, library: library, output: msg, source: text),
          clear_drawing(),
        )
      }
    }

    // Dragging the shape slider redraws without restarting a finished animation.
    SetShapeSlider(value) ->
      case run_source(value, model.source) {
        Ok(paths) -> #(
          Model(..model, output: "", shape_slider: value),
          push_drawing(paths, False),
        )
        Error(msg) -> #(
          Model(..model, output: msg, shape_slider: value),
          clear_drawing(),
        )
      }

    // Speed only affects playback rate — never re-evaluate or replace the drawing.
    SetSpeed(rate) -> #(
      model,
      effect.from(fn(_dispatch) { render.set_speed(rate) }),
    )

    SelectDrawing(choice) ->
      case choice == data.new_option {
        True -> #(
          model,
          effect.from(fn(dispatch) {
            case data.prompt_drawing_name() {
              "" -> Nil
              name -> dispatch(CreateDrawing(name))
            }
          }),
        )
        // Ignore a re-selected current drawing so unrelated re-renders don't reopen it.
        False if choice == model.library.selected -> #(model, effect.none())
        False -> {
          let library = data.select(model.library, choice)
          data.save(library)
          let source = data.current_source(library)
          #(
            Model(..model, library: library, source: source),
            open_drawing(source),
          )
        }
      }

    CreateDrawing(name) -> {
      let library =
        data.add_drawing(model.library, name, data.new_drawing_source)
      data.save(library)
      let source = data.current_source(library)
      #(
        Model(..model, library: library, source: source, output: ""),
        open_drawing(source),
      )
    }

    ArmShape(shape) -> {
      let model = Model(..model, armed: Some(shape))
      #(
        model,
        effect.batch([
          place.set_armed(place.shape_name(shape)),
          sync_cursor(model),
        ]),
      )
    }

    SetPicked(hex) -> {
      let model = Model(..model, picked: hex)
      #(model, sync_cursor(model))
    }

    SetPlaceSize(raw) ->
      case int.parse(raw) {
        Ok(n) -> {
          let model = Model(..model, place_size: int.clamp(n, 8, 400))
          #(model, sync_cursor(model))
        }
        Error(_) -> #(model, effect.none())
      }

    Place(kind, x, y) -> place_shape(model, kind, x, y)
  }
}

// Keep the canvas preview in step with the armed shape, its size, and its colour.
fn sync_cursor(model: Model) -> Effect(Msg) {
  let kind = case model.armed {
    Some(shape) -> place.shape_name(shape)
    None -> ""
  }
  place.set_cursor(kind, model.place_size, model.picked)
}

fn place_shape(model: Model, kind: String, x: Int, y: Int) -> #(Model, Effect(Msg)) {
  case
    place.insert(
      model.source,
      kind,
      x,
      y,
      model.picked,
      model.place_size,
    )
  {
    Ok(next) -> #(model, editor.set_text(next, SetCode))
    Error(msg) -> #(Model(..model, output: msg), effect.none())
  }
}

// ── View ──────────────────────────────────────────────────────────────────
//
// Two side-by-side panes: the code editor on the left and its rendered output on
// the right. The code column can be hidden to expand the right pane.

pub fn view(model: Model) -> Element(Msg) {
  let app_class = case model.code_open {
    True -> "app"
    False -> "app code-hidden"
  }
  // The code column still exists even when hidden (CSS collapses it) so the
  // mounted CodeMirror editor keeps its state across show/hide.
  html.div([attr.class(app_class)], [
    html.div([attr.class("code-col")], [
      editor.view_panel(ToggleCode, view_drawing_select(model)),
    ]),
    view_anim(model),
  ])
}

fn view_drawing_select(model: Model) -> Element(Msg) {
  let options =
    list.map(model.library.drawings, fn(drawing) {
      html.option(
        [
          attr.value(drawing.name),
          attr.selected(drawing.name == model.library.selected),
        ],
        drawing.name,
      )
    })
  let new_option =
    html.option([attr.value(data.new_option), attr.selected(False)], "new drawing…")
  html.select(
    [
      attr.class("drawing-select"),
      attr.attribute("data-test-id", "drawing-select"),
      event.on_change(SelectDrawing),
    ],
    list.append(options, [new_option]),
  )
}

fn view_anim(model: Model) -> Element(Msg) {
  html.div([attr.class("canvas-area")], [
    html.aside([attr.class("tool-rail")], [
      place.view_palette(model.armed, ArmShape),
      place.view_size(model.armed, model.place_size, SetPlaceSize),
      place.view_color(model.picked, SetPicked),
    ]),
    html.div([attr.class("stage")], [
      view_reveal_code(model),
      html.canvas([attr.id("animation-canvas"), attr.class("canvas")]),
      case model.output {
        "" -> element.none()
        msg -> html.pre([attr.class("output")], [html.text(msg)])
      },
      view_controls(model),
    ]),
  ])
}

fn view_controls(model: Model) -> Element(Msg) {
  html.div([attr.class("controls")], [
    view_slider(
      label: "shape",
      test_id: "shape-slider",
      value: int.to_string(model.shape_slider),
      min: "0",
      max: "100",
      step: "1",
      on_input: fn(raw) {
        case int.parse(raw) {
          Ok(n) -> SetShapeSlider(n)
          Error(_) -> SetShapeSlider(model.shape_slider)
        }
      },
    ),
    // Uncontrolled: keeping speed out of the model avoids re-renders that would
    // touch the drawing when only the playback rate should change.
    html.label([attr.class("control")], [
      html.span([attr.class("control-label")], [html.text("speed")]),
      html.input([
        attr.type_("range"),
        attr.class("control-slider"),
        attr.attribute("data-test-id", "speed-slider"),
        attr.min("-2"),
        attr.max("2"),
        attr.step("0.1"),
        attr.default_value(float.to_string(default_speed)),
        event.on_input(fn(raw) {
          // Range inputs often yield "2" / "-2"; float.parse requires a decimal.
          SetSpeed(parse_rate(raw))
        }),
      ]),
    ]),
  ])
}

fn parse_rate(raw: String) -> Float {
  case float.parse(raw) {
    Ok(rate) -> rate
    Error(_) ->
      case int.parse(raw) {
        Ok(n) -> int.to_float(n)
        Error(_) -> default_speed
      }
  }
}

fn view_slider(
  label label: String,
  test_id test_id: String,
  value value: String,
  min min: String,
  max max: String,
  step step: String,
  on_input on_input: fn(String) -> Msg,
) -> Element(Msg) {
  html.label([attr.class("control")], [
    html.span([attr.class("control-label")], [html.text(label)]),
    html.input([
      attr.type_("range"),
      attr.class("control-slider"),
      attr.attribute("data-test-id", test_id),
      attr.min(min),
      attr.max(max),
      attr.step(step),
      attr.value(value),
      event.on_input(on_input),
    ]),
  ])
}

/// Mount the editor on source and evaluate it (same path as a keystroke).
fn open_drawing(source: String) -> Effect(Msg) {
  effect.batch([
    editor.mount(source, SetCode),
    effect.from(fn(dispatch) { dispatch(SetCode(source)) }),
  ])
}

/// Push paths to the canvas. When restart is True, also rewind to an empty canvas
/// so the new drawing animates in; when False (shape slider), keep the clock.
fn push_drawing(paths: List(Path), restart: Bool) -> Effect(Msg) {
  effect.from(fn(_dispatch) {
    paths
    |> list.map(fn(path) { render.render_path(path, "#ffffff") })
    |> render.set_drawing
    case restart {
      True -> render.reset_clock()
      False -> Nil
    }
  })
}

/// Empty the canvas when code fails to parse or evaluate.
fn clear_drawing() -> Effect(Msg) {
  effect.from(fn(_dispatch) {
    render.set_drawing([])
    render.reset_clock()
  })
}

// The button that brings the code column back, overlaid on the top-left of the
// right pane. Nothing is rendered while the column is already showing (its own
// header holds the button that hides it).
fn view_reveal_code(model: Model) -> Element(Msg) {
  case model.code_open {
    True -> element.none()
    False ->
      html.button(
        [
          attr.class("icon-btn reveal-code"),
          attr.attribute("title", "Show code"),
          event.on_click(ToggleCode),
        ],
        [html.text("⟩")],
      )
  }
}

// ── Main ───────────────────────────────────────────────────────────────────────

pub fn main() -> Nil {
  let app = lustre.application(init, update, view)
  let assert Ok(_) = lustre.start(app, "#app", Nil)
  Nil
}
