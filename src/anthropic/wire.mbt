///|
/// Anthropic wire JSON encoders and decoders shared by client and server.

///|
/// A map from pairs.
fn of_pairs(fields : Array[(String, Json)]) -> Map[String, Json] {
  let map = Map([])
  for pair in fields {
    map[pair.0] = pair.1
  }
  map
}

///|
/// One message as Anthropic writes it. A tool message becomes a user message carrying
/// `tool_result` blocks, which is where Anthropic expects them.
fn message_json(message : @moonmuse.Message) -> Json {
  match message.role {
    @moonmuse.Tool => {
      let blocks = []
      for part in message.parts {
        match part {
          @moonmuse.Part::Result(id~, content~, error~) =>
            blocks.push(
              @moonmuse.object_json([
                ("type", Json::string("tool_result")),
                ("tool_use_id", Json::string(id)),
                (
                  "content",
                  if error {
                    @moonmuse.object_json([
                      ("type", Json::string("text")),
                      ("text", Json::string(content)),
                    ])
                  } else {
                    Json::string(content)
                  },
                ),
                ("is_error", Json::boolean(error)),
              ]),
            )
          _ => ()
        }
      }
      @moonmuse.object_json([
        ("role", Json::string("user")),
        ("content", Json::array(blocks)),
      ])
    }
    role => {
      let blocks = []
      for part in message.parts {
        match part {
          @moonmuse.Part::Text(text) =>
            blocks.push(
              @moonmuse.object_json([
                ("type", Json::string("text")),
                ("text", Json::string(text)),
              ]),
            )
          @moonmuse.Part::Image(url~, media~) =>
            blocks.push(
              @moonmuse.object_json([
                ("type", Json::string("image")),
                (
                  "source",
                  @moonmuse.object_json([
                    ("type", Json::string("base64")),
                    ("media_type", Json::string(media.unwrap_or("image/png"))),
                    ("data", Json::string(url)),
                  ]),
                ),
              ]),
            )
          @moonmuse.Part::Call(id~, name~, args~) =>
            blocks.push(
              @moonmuse.object_json([
                ("type", Json::string("tool_use")),
                ("id", Json::string(id)),
                ("name", Json::string(name)),
                ("input", args),
              ]),
            )
          @moonmuse.Part::Result(id~, content~, error~) =>
            blocks.push(
              @moonmuse.object_json([
                ("type", Json::string("tool_result")),
                ("tool_use_id", Json::string(id)),
                ("content", Json::string(content)),
                ("is_error", Json::boolean(error)),
              ]),
            )
        }
      }
      @moonmuse.object_json([
        ("role", Json::string(role.code())),
        ("content", Json::array(blocks)),
      ])
    }
  }
}

///|
/// A tool as Anthropic writes it.
pub fn tool_json(tool : @moonmuse.Tool) -> Json {
  @moonmuse.object_json([
    ("name", Json::string(tool.name)),
    ("description", Json::string(tool.description)),
    ("input_schema", tool.schema),
  ])
}

///|
/// Attach an Anthropic prompt-cache breakpoint (`cache_control: {"type": "ephemeral"}`)
/// to a JSON content block object.
pub fn with_cache_control(block : Json, ttl? : String) -> Json {
  match block {
    Object(fields) => {
      let copy = Map([])
      for key, value in fields {
        copy[key] = value
      }
      let cc : Array[(String, Json)] = [("type", Json::string("ephemeral"))]
      match ttl {
        Some(t) => cc.push(("ttl", Json::string(t)))
        None => ()
      }
      copy["cache_control"] = @moonmuse.object_json(cc)
      Json::object(copy)
    }
    other => other
  }
}

///|
/// The usage an Anthropic body reports. Its two counts are named, and a cached read is
/// reported apart from the input count.
pub fn usage_of(body : Json) -> @moonmuse.Usage {
  match @moonmuse.json_object(body, "usage") {
    Some(fields) => {
      let usage = Json::object(fields)
      {
        input: @moonmuse.json_int(usage, "input_tokens"),
        output: @moonmuse.json_int(usage, "output_tokens"),
        cached: @moonmuse.json_int(usage, "cache_read_input_tokens"),
      }
    }
    None => @moonmuse.Usage::zero()
  }
}

///|
/// The stop reason as Anthropic spells it.
pub fn stop_code(finish : @moonmuse.Finish) -> String {
  match finish {
    @moonmuse.Stop => "end_turn"
    @moonmuse.Length => "max_tokens"
    @moonmuse.Calls => "tool_use"
    @moonmuse.Filtered => "refusal"
    @moonmuse.Other(reason) => reason
  }
}

///|
/// The messages a body message describes. A user message of `tool_result` blocks becomes
/// tool messages; anything else keeps its role and blocks.
pub fn messages_of(item : Json) -> Array[@moonmuse.Message] {
  let role = match @moonmuse.json_string(item, "role").unwrap_or("user") {
    "assistant" => @moonmuse.Assistant
    "system" => @moonmuse.System
    _ => @moonmuse.User
  }
  let results = []
  let parts = []
  match @moonmuse.json_field(item, "content") {
    Some(String(text)) => parts.push(@moonmuse.Part::text(text))
    Some(Array(blocks)) =>
      for block in blocks {
        match @moonmuse.json_string(block, "type") {
          Some("text") =>
            parts.push(
              @moonmuse.Part::text(@moonmuse.json_string_or(block, "text", "")),
            )
          Some("image") => {
            let data = match @moonmuse.json_object(block, "source") {
              Some(fields) => {
                let source = Json::object(fields)
                (
                  @moonmuse.json_string_or(source, "data", ""),
                  @moonmuse.json_string(source, "media_type"),
                )
              }
              None => ("", None)
            }
            parts.push(@moonmuse.Image(url=data.0, media=data.1))
          }
          Some("tool_use") =>
            parts.push(
              @moonmuse.Part::call(
                @moonmuse.json_string_or(block, "id", ""),
                @moonmuse.json_string_or(block, "name", ""),
                @moonmuse.json_field(block, "input").unwrap_or(
                  Json::object(Map([])),
                ),
              ),
            )
          Some("tool_result") => {
            let content = match @moonmuse.json_field(block, "content") {
              Some(String(text)) => text
              Some(Array(items)) =>
                items
                .filter_map(part => {
                  match @moonmuse.json_string(part, "type") {
                    Some("text") => @moonmuse.json_string(part, "text")
                    _ => None
                  }
                })
                .join("")
              _ => ""
            }
            results.push(
              @moonmuse.Message::tool(
                content,
                id=@moonmuse.json_string_or(block, "tool_use_id", ""),
                error=@moonmuse.json_bool(block, "is_error").unwrap_or(false),
              ),
            )
          }
          _ => ()
        }
      }
    _ => ()
  }
  if !results.is_empty() {
    return results
  }
  [@moonmuse.Message::new(role, parts)]
}

///|
/// The error body Anthropic sends.
pub fn error_json(error : @moonmuse.LlmError) -> (Int32, Json) {
  let (kind, message, status) = match error {
    @moonmuse.Status(code~, body~, ..) => ("api_error", body, code)
    @moonmuse.Stream(message) => ("api_error", message, 400)
    @moonmuse.Decode(message) => ("invalid_request_error", message, 400)
    @moonmuse.Unsupported(what) => ("not_found_error", what, 404)
  }
  (
    status,
    @moonmuse.object_json([
      ("type", Json::string("error")),
      (
        "error",
        @moonmuse.object_json([
          ("type", Json::string(kind)),
          ("message", Json::string(message)),
        ]),
      ),
    ]),
  )
}
