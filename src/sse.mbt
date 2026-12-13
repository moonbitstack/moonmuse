///|
/// A server-sent-events reader that takes the stream in whatever pieces the network
/// delivers. A frame's fields may be split across two reads, and one read may carry
/// several frames; the reader only dispatches at the blank line that ends a frame, so
/// the boundaries of the transport never leak into the dialect.
pub struct Sse {
  parser : @sse.Parser
  mut idle : Bool
}

///|
/// A reader with nothing buffered.
pub fn Sse::new() -> Sse {
  { parser: @sse.Parser::new(raw=true), idle: true, }
}

///|
/// Take one piece of the stream and return the frames it completed.
pub fn Sse::feed(self : Sse, chunk : StringView) -> Array[Frame] {
  let events = self.parser.push(chunk)
  self.idle = events.is_empty() && self.idle && chunk.trim() == ""
  let out : Array[Frame] = []
  for ev in events {
    if !(ev.kind is None && ev.data == "" && ev.comment is Some(_)) {
      out.push({ event: ev.kind, data: ev.data, })
    }
  }
  out
}

///|
/// Dispatch whatever a truncated stream left behind. A server that closes without the
/// final blank line has still sent a complete frame.
pub fn Sse::finish(self : Sse) -> Array[Frame] {
  let events = if self.idle {
    self.parser.finish()
  } else {
    let a = self.parser.push("\n\n")
    let b = self.parser.finish()
    a + b
  }
  self.idle = true
  let out : Array[Frame] = []
  for ev in events {
    if !(ev.kind is None && ev.data == "" && ev.comment is Some(_)) {
      out.push({ event: ev.kind, data: ev.data, })
    }
  }
  out
}

///|
/// Whether a frame is in progress.
pub fn Sse::is_idle(self : Sse) -> Bool {
  self.idle
}

///|
/// A carriage return left by a CRLF stream is not part of the line.
fn strip_cr(line : String) -> String {
  if line.has_suffix("\r") {
    line.exact_view(start=0, end=line.length() - 1).to_owned()
  } else {
    line
  }
}

///|
/// Read a whole server-sent-events body at once.
pub fn parse_sse(text : StringView) -> Array[Frame] {
  let reader = Sse::new()
  let frames = reader.feed(text)
  let tail = reader.finish()
  frames + tail
}

///|
/// Read a whole newline-delimited JSON body — Ollama's streaming shape and the
/// fallback for endpoints that stream bare objects.
pub fn parse_ndjson(text : StringView) -> Array[Frame] {
  let frames = []
  for line in text.split("\n") {
    let line = strip_cr(line.to_owned()).trim()
    if line != "" {
      frames.push({ event: None, data: line.to_owned(), })
    }
  }
  frames
}

///|
/// Encode frames as a server-sent-events body, with the event name when there is one.
pub fn encode_sse(frames : Array[Frame]) -> String {
  let out = StringBuilder()
  for frame in frames {
    match frame.event {
      Some(event) => {
        out.write_string("event: ")
        out.write_string(event)
        out.write_string("\n")
      }
      None => ()
    }
    for line in frame.data.split("\n") {
      out.write_string("data: ")
      out.write_string(line.to_owned())
      out.write_string("\n")
    }
    out.write_string("\n")
  }
  out.to_string()
}
