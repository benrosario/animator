//// The library of saved drawings. A drawing is a name and the source of its draw
//// function.

import examples
import gleam/dynamic/decode
import gleam/json
import gleam/list
import gleam/result

// ── localStorage (data_ffi.mjs) ───────────────────────────────────────────────

/// The string stored in localStorage under key, or an Error if there isn't one.
@external(javascript, "./data_ffi.mjs", "storageGet")
pub fn storage_get(key: String) -> Result(String, Nil)

/// Store value in localStorage under key, replacing anything already there. If that
/// isn't possible, this logs the reason to the browser console.
@external(javascript, "./data_ffi.mjs", "storageSet")
pub fn storage_set(key: String, value: String) -> Nil

// ── The new-drawing prompt (data_ffi.mjs) ─────────────────────────────────────

/// Prompt the user to name a new drawing; "" (empty string) means they
/// cancelled or left it blank.
@external(javascript, "./data_ffi.mjs", "promptDrawingName")
pub fn prompt_drawing_name() -> String

// ── Library ───────────────────────────────────────────────────────────────────

/// One key holds the whole library (selected name + every drawing's source).
const storage_key = "animator-library"

/// Sentinel <option> value that means "create a new drawing".
pub const new_option = "__new__"

/// Starter source for a newly created drawing.
pub const new_drawing_source = "fn draw(shape_slider: Int) -> List(Path) {\n  [Path(Line(Point(0, 0), Point(100, 100)), 0, 10, 2)]\n}\n"

pub type Drawing {
  Drawing(name: String, source: String)
}

pub type Library {
  Library(selected: String, drawings: List(Drawing))
}

/// The examples bundled with the app, with the first one selected.
pub fn default_library() -> Library {
  let drawings =
    list.map(examples.all, fn(pair) {
      let #(name, source) = pair
      Drawing(name, source)
    })
  case drawings {
    [Drawing(name, _), ..] -> Library(selected: name, drawings: drawings)
    [] -> Library(selected: "draw", drawings: [Drawing("draw", new_drawing_source)])
  }
}

/// Restore the library from localStorage, or fall back to the bundled examples.
pub fn load() -> Library {
  case storage_get(storage_key) {
    Error(Nil) -> default_library()
    Ok(raw) ->
      case decode_library(raw) {
        Ok(library) -> normalize(library)
        Error(Nil) -> default_library()
      }
  }
}

/// Persist the library so a reload keeps every drawing's source as typed text.
pub fn save(library: Library) -> Nil {
  storage_set(storage_key, encode_library(library))
}

/// Source of the currently selected drawing, or "" if the selection is missing.
pub fn current_source(library: Library) -> String {
  case source_of(library, library.selected) {
    Ok(source) -> source
    Error(Nil) -> ""
  }
}

/// Look up a drawing's source by name.
pub fn source_of(library: Library, name: String) -> Result(String, Nil) {
  list.find_map(library.drawings, fn(drawing) {
    case drawing.name == name {
      True -> Ok(drawing.source)
      False -> Error(Nil)
    }
  })
}

/// Select an existing drawing by name.
pub fn select(library: Library, name: String) -> Library {
  Library(..library, selected: name)
}

/// Replace the selected drawing's source (keeps the typed text for Gradescope).
pub fn set_current_source(library: Library, source: String) -> Library {
  Library(
    ..library,
    drawings: list.map(library.drawings, fn(drawing) {
      case drawing.name == library.selected {
        True -> Drawing(drawing.name, source)
        False -> drawing
      }
    }),
  )
}

/// Add a drawing and select it. If the name already exists, just select that one.
pub fn add_drawing(library: Library, name: String, source: String) -> Library {
  case list.any(library.drawings, fn(d) { d.name == name }) {
    True -> select(library, name)
    False ->
      Library(
        selected: name,
        drawings: list.append(library.drawings, [Drawing(name, source)]),
      )
  }
}

// ── Encode / decode ───────────────────────────────────────────────────────────
//
// JSON so each drawing's source is stored as plain text inside the blob (what the
// user typed stays searchable in localStorage).

fn encode_library(library: Library) -> String {
  json.object([
    #("selected", json.string(library.selected)),
    #(
      "drawings",
      json.array(library.drawings, fn(drawing) {
        json.object([
          #("name", json.string(drawing.name)),
          #("source", json.string(drawing.source)),
        ])
      }),
    ),
  ])
  |> json.to_string
}

fn decode_library(raw: String) -> Result(Library, Nil) {
  let drawing_decoder = {
    use name <- decode.field("name", decode.string)
    use source <- decode.field("source", decode.string)
    decode.success(Drawing(name, source))
  }
  let library_decoder = {
    use selected <- decode.field("selected", decode.string)
    use drawings <- decode.field("drawings", decode.list(drawing_decoder))
    decode.success(Library(selected, drawings))
  }
  json.parse(raw, library_decoder)
  |> result.replace_error(Nil)
}

/// Drop empty libraries and fix a selected name that isn't in the list.
fn normalize(library: Library) -> Library {
  case library.drawings {
    [] -> default_library()
    [Drawing(name, _), ..] ->
      case source_of(library, library.selected) {
        Ok(_) -> library
        Error(Nil) -> Library(..library, selected: name)
      }
  }
}
