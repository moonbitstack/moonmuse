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
    @moonmuse.Role::Tool => {
      let blocks = []
      for part in message.parts {
        match part {
          @moonmuse.Part::Result(id~, content~, error~) =>
            blocks.push(
              object_json([
                ("type", Json::string("tool_result")),
                ("tool_use_id", Json::string(id)),
                (
                  "content",
                  if error {
                    object_json([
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
      object_json([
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
              object_json([
                ("type", Json::string("text")),
                ("text", Json::string(text)),
              ]),
            )
          @moonmuse.Part::Image(url~, media~) =>
            blocks.push(
              object_json([
                ("type", Json::string("image")),
                (
                  "source",
                  object_json([
                    ("type", Json::string("base64")),
                    ("media_type", Json::string(media.unwrap_or("image/png"))),
                    ("data", Json::string(url)),
                  ]),
                ),
              ]),
            )
          @moonmuse.Part::Call(id~, name~, args~) =>
            blocks.push(
              object_json([
                ("type", Json::string("tool_use")),
                ("id", Json::string(id)),
                ("name", Json::string(name)),
                ("input", args),
              ]),
            )
          @moonmuse.Part::Result(id~, content~, error~) =>
            blocks.push(
              object_json([
                ("type", Json::string("tool_result")),
                ("tool_use_id", Json::string(id)),
                ("content", Json::string(content)),
                ("is_error", Json::boolean(error)),
              ]),
            )
        }
      }
      object_json([
        ("role", Json::string(role.code())),
        ("content", Json::array(blocks)),
      ])
    }
  }
}

///|
/// A tool as Anthropic writes it.
pub fn tool_json(tool : @moonmuse.Tool) -> Json {
  object_json([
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
      copy["cache_control"] = object_json(cc)
      Json::object(copy)
    }
    other => other
  }
}

///|
/// The usage an Anthropic body reports. Its two counts are named, and a cached read is
/// reported apart from the input count.
pub fn usage_of(body : Json) -> @moonmuse.Usage {
  match @moonjson.get_object(body, "usage") {
    Some(fields) => {
      let usage = Json::object(fields)
      {
        input: @moonjson.get_int(usage, "input_tokens"),
        output: @moonjson.get_int(usage, "output_tokens"),
        cached: @moonjson.get_int(usage, "cache_read_input_tokens"),
      }
    }
    None => @moonmuse.Usage::zero()
  }
}

///|
/// The stop reason as Anthropic spells it.
pub fn stop_code(finish : @moonmuse.Finish) -> String {
  match finish {
    @moonmuse.Finish::Stop => "end_turn"
    @moonmuse.Finish::Length => "max_tokens"
    @moonmuse.Finish::Calls => "tool_use"
    @moonmuse.Finish::Filtered => "refusal"
    @moonmuse.Finish::Other(reason) => reason
  }
}

///|
/// The messages a body message describes. A user message of `tool_result` blocks becomes
/// tool messages; anything else keeps its role and blocks.
pub fn messages_of(item : Json) -> Array[@moonmuse.Message] {
  let role = match @moonjson.get_string(item, "role").unwrap_or("user") {
    "assistant" => @moonmuse.Role::Assistant
    "system" => @moonmuse.Role::System
    _ => @moonmuse.Role::User
  }
  let results = []
  let parts = []
  match @moonjson.field(item, "content") {
    Some(String(text)) => parts.push(@moonmuse.Part::text(text))
    Some(Array(blocks)) =>
      for block in blocks {
        match @moonjson.get_string(block, "type") {
          Some("text") =>
            parts.push(
              @moonmuse.Part::text(@moonjson.get_str_or(block, "text", "")),
            )
          Some("image") => {
            let data = match @moonjson.get_object(block, "source") {
              Some(fields) => {
                let source = Json::object(fields)
                (
                  @moonjson.get_str_or(source, "data", ""),
                  @moonjson.get_string(source, "media_type"),
                )
              }
              None => ("", None)
            }
            parts.push(@moonmuse.Part::Image(url=data.0, media=data.1))
          }
          Some("tool_use") =>
            parts.push(
              @moonmuse.Part::call(
                @moonjson.get_str_or(block, "id", ""),
                @moonjson.get_str_or(block, "name", ""),
                @moonjson.field(block, "input").unwrap_or(Json::object(Map([]))),
              ),
            )
          Some("tool_result") => {
            let content = match @moonjson.field(block, "content") {
              Some(String(text)) => text
              Some(Array(items)) =>
                items
                .filter_map(part => {
                  match @moonjson.get_string(part, "type") {
                    Some("text") => @moonjson.get_string(part, "text")
                    _ => None
                  }
                })
                .join("")
              _ => ""
            }
            results.push(
              @moonmuse.Message::tool(
                content,
                id=@moonjson.get_str_or(block, "tool_use_id", ""),
                error=@moonjson.get_bool(block, "is_error").unwrap_or(false),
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
    @moonmuse.LlmError::Status(code~, body~, ..) => ("api_error", body, code)
    @moonmuse.LlmError::Stream(message) => ("api_error", message, 400)
    @moonmuse.LlmError::Decode(message) =>
      ("invalid_request_error", message, 400)
    @moonmuse.LlmError::Unsupported(what) => ("not_found_error", what, 404)
  }
  (
    status,
    object_json([
      ("type", Json::string("error")),
      (
        "error",
        object_json([
          ("type", Json::string(kind)),
          ("message", Json::string(message)),
        ]),
      ),
    ]),
  )
}

///|
fn json_strings(value : Json) -> Array[String] {
  match value {
    Array(items) => items.filter_map(item => @moonjson.as_string(item))
    _ => []
  }
}

///|
fn merge_json(
  base : Map[String, Json],
  overrides : Map[String, Json],
) -> Map[String, Json] {
  let merged = Map([])
  for key, value in base {
    merged[key] = value
  }
  for key, value in overrides {
    merged[key] = value
  }
  merged
}

///|
fn object_json(fields : Array[(String, Json)]) -> Json {
  let map = Map([])
  for pair in fields {
    map[pair.0] = pair.1
  }
  Json::object(map)
}

///|
fn parse_int_lossy(text : String) -> Int32 {
  let mut sign = 1
  let mut value = 0
  let mut seen = false
  for char in text {
    if char == '-' && !seen {
      sign = -1
    } else if char >= '0' && char <= '9' {
      value = value * 10 + (char.to_int() - '0'.to_int())
      seen = true
    }
  }
  value * sign
}

///|
fn parse_json_lossy(text : String) -> Json {
  if text.trim().is_empty() {
    return Json::object(Map([]))
  }
  @moonjson.loads(text, flavor=@moonjson.strict) catch {
    _ => Json::object(Map([]))
  }
}

///|
fn strings_json(items : Array[String]) -> Json {
  Json::array(items.map(item => Json::string(item)))
}
