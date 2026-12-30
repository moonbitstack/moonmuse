///|
/// How many leading bytes of `data` form whole characters. Anything after that is an
/// incomplete character, or one too malformed to complete: it waits for the next read.
fn complete_prefix(data : BytesView) -> Int32 {
  let n = data.length()
  let mut start = n
  let mut back = 0
  while start > 0 {
    let byte = data[start - 1].to_int()
    if (byte & 0xC0) == 0x80 {
      if back == 3 {
        // Four continuation bytes with no lead byte in front: not a sequence this can wait
        // for, so let the lossy decoder say what it makes of it.
        return n
      }
      start = start - 1
      back = back + 1
      continue
    }
    break
  }
  if start == 0 {
    return n
  }
  let lead = data[start - 1].to_int()
  let want = if lead >= 0xF0 {
    4
  } else if lead >= 0xE0 {
    3
  } else if lead >= 0xC0 {
    2
  } else {
    1
  }
  if n - (start - 1) < want {
    start - 1
  } else {
    n
  }
}

///|
/// Newline-delimited JSON, read in whatever pieces arrive. One line is one frame.
priv struct Lines {
  mut buf : String
}

///|
fn Lines::new() -> Lines {
  { buf: "", }
}

///|
fn Lines::feed(self : Lines, piece : String) -> Array[@moonmuse.Frame] {
  self.buf = self.buf + piece
  let frames = []
  while true {
    match self.buf.find("\n") {
      None => break
      Some(at) => {
        let line = self.buf.exact_view(start=0, end=at).to_owned()
        self.buf = self.buf.exact_view(start=at + 1).to_owned()
        push_line(line, frames)
      }
    }
  }
  frames
}

///|
fn Lines::finish(self : Lines) -> Array[@moonmuse.Frame] {
  let frames = []
  let rest = self.buf
  self.buf = ""
  push_line(rest, frames)
  frames
}

///|
fn push_line(line : String, frames : Array[@moonmuse.Frame]) -> Unit {
  let mut text = line
  if text.has_suffix("\r") {
    text = text.exact_view(start=0, end=text.length() - 1).to_owned()
  }
  let text = text.trim().to_owned()
  if text != "" {
    frames.push(@moonmuse.Frame::new(text))
  }
}
