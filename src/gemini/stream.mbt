///|
/// Gemini's streamed answer: server-sent events, each carrying a whole part rather than a
/// slice of one. Text arrives in pieces, a function call arrives complete, and the finish
/// reason closes the stream — so the reader's job is mostly to accumulate.

///|
/// The deltas one chunk carries.
pub fn stream_delta(
  frame : @moonmuse.Frame,
  turn : @moonmuse.Turn,
) -> Array[@moonmuse.Delta] raise @moonmuse.LlmError {
  if turn.has_slot("done") {
    return []
  }
  if frame.data.trim() == "[DONE]" {
    turn.set_slot("done", "1")
    return [@moonmuse.Delta::Done(reply_of(turn, @moonmuse.Finish::Stop))]
  }
  let body = frame.json()
  match @moonjson.get_object(body, "usageMetadata") {
    Some(fields) => {
      let usage = Json::object(fields)
      match @moonjson.get_int(usage, "promptTokenCount") {
        Some(value) => turn.set_num("usage:input", value)
        None => ()
      }
      match @moonjson.get_int(usage, "candidatesTokenCount") {
        Some(value) => turn.set_num("usage:output", value)
        None => ()
      }
      match @moonjson.get_int(usage, "cachedContentTokenCount") {
        Some(value) => turn.set_num("usage:cached", value)
        None => ()
      }
    }
    None => ()
  }
  let candidates = @moonjson.get_array(body, "candidates").unwrap_or([])
  if candidates.is_empty() {
    return []
  }
  let candidate = candidates[0]
  let deltas = []
  match @moonjson.get_object(candidate, "content") {
    Some(fields) =>
      for
        part in @moonjson.get_array(Json::object(fields), "parts").unwrap_or([]) {
        match @moonjson.get_string(part, "text") {
          Some(text) =>
            if text != "" {
              turn.add_slot("text", text)
              deltas.push(@moonmuse.Delta::Text(text))
            }
          None => ()
        }
        match @moonjson.field(part, "functionCall") {
          Some(call) => {
            let index = turn.add_num("calls", 1) - 1
            let id = "call_" + index.to_string()
            let args = @moonjson.field(call, "args").unwrap_or(
              Json::object(Map([])),
            )
            let key = "call:" + index.to_string()
            turn.set_slot(key + ":id", id)
            turn.set_slot(key + ":name", @moonjson.get_str_or(call, "name", ""))
            turn.set_slot(key + ":args", @json.dumps(args))
            deltas.push(
              @moonmuse.Delta::CallStart(
                id~,
                name=@moonjson.get_str_or(call, "name", ""),
              ),
            )
            deltas.push(@moonmuse.Delta::CallArgs(id~, chunk=@json.dumps(args)))
          }
          None => ()
        }
      }
    None => ()
  }
  match @moonjson.get_string(candidate, "finishReason") {
    Some(reason) if reason != "" => {
      turn.set_slot("done", "1")
      deltas.push(
        @moonmuse.Delta::Done(reply_of(turn, @moonmuse.Finish::of(reason))),
      )
    }
    _ => ()
  }
  deltas
}

///|
/// The reply the accumulated chunks describe.
pub fn reply_of(
  turn : @moonmuse.Turn,
  finish : @moonmuse.Finish,
) -> @moonmuse.Reply {
  let parts = []
  let text = turn.slot("text")
  if text != "" {
    parts.push(@moonmuse.Part::text(text))
  }
  for index = 0; index < turn.num("calls"); index = index + 1 {
    let key = "call:" + index.to_string()
    parts.push(
      @moonmuse.Part::call(
        turn.slot(key + ":id"),
        turn.slot(key + ":name"),
        parse_json_lossy(turn.slot(key + ":args")),
      ),
    )
  }
  let usage : @moonmuse.Usage = {
    input: if turn.num("usage:input") > 0 {
      Some(turn.num("usage:input"))
    } else {
      None
    },
    output: if turn.num("usage:output") > 0 {
      Some(turn.num("usage:output"))
    } else {
      None
    },
    cached: if turn.num("usage:cached") > 0 {
      Some(turn.num("usage:cached"))
    } else {
      None
    },
  }
  @moonmuse.Reply::new(
    @moonmuse.Message::new(@moonmuse.Role::Assistant, parts),
    finish~,
    usage~,
    raw=Json::null(),
  )
}

///|
/// The frames that carry one delta out, one chunk per event.
pub fn stream_frame(
  delta : @moonmuse.Delta,
  turn : @moonmuse.Turn,
) -> Array[@moonmuse.Frame] {
  match delta {
    @moonmuse.Delta::Text(text) =>
      [chunk_frame([text_part(text)].map(part => part), Json::null())]
    @moonmuse.Delta::CallStart(name~, ..) => {
      let index = turn.add_num("calls", 1) - 1
      turn.set_slot("call:" + index.to_string() + ":name", name)
      []
    }
    @moonmuse.Delta::CallArgs(chunk~, ..) =>
      [
        chunk_frame(
          [
            object_json([
              (
                "functionCall",
                object_json([
                  (
                    "name",
                    Json::string(
                      turn.slot(
                        "call:" + (turn.num("calls") - 1).to_string() + ":name",
                      ),
                    ),
                  ),
                  ("args", parse_json_lossy(chunk)),
                ]),
              ),
            ]),
          ],
          Json::null(),
        ),
      ]
    @moonmuse.Delta::Done(reply) =>
      [chunk_frame([], Json::string(finish_code(reply.finish)))]
  }
}

///|
/// One streamed chunk.
fn chunk_frame(parts : Array[Json], finish : Json) -> @moonmuse.Frame {
  @moonmuse.Frame::new(
    @json.dumps(
      object_json([
        (
          "candidates",
          Json::array([
            object_json([
              (
                "content",
                object_json([
                  ("role", Json::string("model")),
                  ("parts", Json::array(parts)),
                ]),
              ),
              ("finishReason", finish),
              ("index", Json::number(0.0)),
            ]),
          ]),
        ),
      ]),
    ),
  )
}
