///|
/// The SSE reader has to survive the transport splitting a frame anywhere, because that is
/// what a socket does. These cases replay one recorded OpenAI stream cut at every byte and
/// require the same frames every time.

///|
/// One recorded chat-completions stream, as it arrived.
let openai_stream : String = [
  "data: {\"id\":\"chatcmpl-1\",\"choices\":[{\"index\":0,\"delta\":{\"role\":\"assistant\",\"content\":\"Hel\"},\"finish_reason\":null}]}",
  "", "data: {\"id\":\"chatcmpl-1\",\"choices\":[{\"index\":0,\"delta\":{\"content\":\"lo\"},\"finish_reason\":null}]}",
  "", "data: {\"id\":\"chatcmpl-1\",\"choices\":[{\"index\":0,\"delta\":{},\"finish_reason\":\"stop\"}]}",
  "", "data: [DONE]", "", "",
].join("\n")

///|
fn parse_sse_frames(text : StringView) -> Array[@moonmuse.Frame] {
  let parser = @sse.Parser::new(raw=true)
  let out : Array[@moonmuse.Frame] = []
  for ev in parser.push(text) + parser.push("\n\n") + parser.finish() {
    if !(ev.kind is None && ev.data == "" && ev.comment is Some(_)) {
      out.push({ event: ev.kind, data: ev.data, })
    }
  }
  out
}

///|
test "sse: one frame per blank line" {
  let frames = parse_sse_frames(openai_stream)
  assert_eq(frames.length(), 4)
  assert_eq(frames[0].data.contains("\"Hel\""), true)
  assert_eq(frames[3].data, "[DONE]")
}

///|
test "sse: a frame split at every offset still reads as one frame" {
  let whole = parse_sse_frames(openai_stream)
  for cut = 0; cut <= openai_stream.length(); cut = cut + 1 {
    let reader = @sse.Parser::new(raw=true)
    let events = reader.push(openai_stream.exact_view(start=0, end=cut)) +
      reader.push(openai_stream.exact_view(start=cut)) +
      reader.finish()
    let frames = events.filter(ev => {
      !(ev.kind is None && ev.data == "" && ev.comment is Some(_))
    })
    assert_eq(frames.length(), whole.length())
    for i = 0; i < frames.length(); i = i + 1 {
      assert_eq(frames[i].data, whole[i].data)
    }
  }
}

///|
test "sse: a frame cut into single characters" {
  let reader = @sse.Parser::new(raw=true)
  let flat = []
  for i = 0; i < openai_stream.length(); i = i + 1 {
    for ev in reader.push(openai_stream.exact_view(start=i, end=i + 1)) {
      if !(ev.kind is None && ev.data == "" && ev.comment is Some(_)) {
        flat.push(ev)
      }
    }
  }
  for ev in reader.finish() {
    if !(ev.kind is None && ev.data == "" && ev.comment is Some(_)) {
      flat.push(ev)
    }
  }
  assert_eq(flat.length(), 4)
  assert_eq(flat[3].data, "[DONE]")
}

///|
test "sse: multi-line data joins with a newline" {
  let frames = parse_sse_frames("data: one\ndata: two\n\n")
  assert_eq(frames.length(), 1)
  assert_eq(frames[0].data, "one\ntwo")
}

///|
test "sse: a named event keeps its name" {
  let frames = parse_sse_frames(
    "event: content_block_delta\ndata: {\"a\":1}\n\n",
  )
  assert_eq(frames[0].event, Some("content_block_delta"))
  assert_eq(frames[0].data, "{\"a\":1}")
}

///|
test "sse: comments and keep-alives are dropped" {
  let frames = parse_sse_frames(": ping\n\ndata: kept\n\n")
  assert_eq(frames.length(), 1)
  assert_eq(frames[0].data, "kept")
}

///|
test "sse: a CRLF stream reads the same as LF" {
  let frames = parse_sse_frames("event: message\r\ndata: {\"a\":1}\r\n\r\n")
  assert_eq(frames.length(), 1)
  assert_eq(frames[0].event, Some("message"))
  assert_eq(frames[0].data, "{\"a\":1}")
}

///|
test "sse: encoding round-trips through the reader" {
  let first = @sse.Event::new(kind="delta", data="{\"x\":1}")
  let second = @sse.Event::new(data="plain")
  let encoded = first.encode() + second.encode()
  let back = parse_sse_frames(encoded)
  assert_eq(back.length(), 2)
  assert_eq(back[0], @moonmuse.Frame::named("delta", "{\"x\":1}"))
  assert_eq(back[1], @moonmuse.Frame::new("plain"))
}
