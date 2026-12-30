///|
/// The wire shapes this dialect shares between the client and the server halves: a
/// message as OpenAI writes it, a usage object as it reports it, and the field names
/// that mark a body as one of the five endpoints.

///|
/// The keys `request` writes. `parse` treats every other key as a caller's own and keeps
/// it in `extra`, so a request that arrives at a gateway leaves with the same fields it
/// came with.
pub let request_keys : Array[String] = [
  "model", "messages", "tools", "tool_choice", "temperature", "max_tokens", "stop",
  "stream", "n",
]

///|
/// The content of a message as OpenAI writes it: a plain string when it is all text, an
/// array of typed parts when it carries images.
pub fn content_json(message : @moonmuse.Message) -> Json {
  let images = message.parts.filter(part => part is Image(..))
  if images.is_empty() {
    return Json::string(message.text_content(separator=""))
  }
  let parts = []
  let text = message.text_content(separator="")
  if text != "" {
    parts.push(
      object_json([("type", Json::string("text")), ("text", Json::string(text))]),
    )
  }
  for part in images {
    match part {
      Image(url~, media~) => {
        let url = match media {
          Some(kind) =>
            if url.has_prefix("data:") || url.contains("://") {
              url
            } else {
              "data:" + kind + ";base64," + url
            }
          None => url
        }
        parts.push(
          object_json([
            ("type", Json::string("image_url")),
            ("image_url", object_json([("url", Json::string(url))])),
          ]),
        )
      }
      _ => ()
    }
  }
  Json::array(parts)
}

///|
/// One message's wire form. A tool message expands to one message per result, because
/// OpenAI pairs each result with exactly one call.
pub fn messages_json(message : @moonmuse.Message) -> Array[Json] {
  let out = []
  match message.role {
    @moonmuse.Role::Tool =>
      for part in message.parts {
        match part {
          Result(id~, content~, ..) =>
            out.push(
              object_json([
                ("role", Json::string("tool")),
                ("tool_call_id", Json::string(id)),
                ("content", Json::string(content)),
              ]),
            )
          _ => ()
        }
      }
    role => {
      let calls = message.calls()
      let fields = [("role", Json::string(role.code()))]
      if calls.is_empty() {
        fields.push(("content", content_json(message)))
      } else {
        let text = message.text_content(separator="")
        fields.push(
          (
            "content",
            if text == "" {
              Json::null()
            } else {
              Json::string(text)
            },
          ),
        )
        let encoded = []
        for part in calls {
          match part {
            Call(id~, name~, args~) =>
              encoded.push(
                object_json([
                  ("id", Json::string(id)),
                  ("type", Json::string("function")),
                  (
                    "function",
                    object_json([
                      ("name", Json::string(name)),
                      ("arguments", Json::string(@json.dumps(args))),
                    ]),
                  ),
                ]),
              )
            _ => ()
          }
        }
        fields.push(("tool_calls", Json::array(encoded)))
      }
      out.push(object_json(fields))
    }
  }
  out
}

///|
/// A tool as OpenAI writes it.
pub fn tool_json(tool : @moonmuse.Tool) -> Json {
  object_json([
    ("type", Json::string("function")),
    (
      "function",
      object_json([
        ("name", Json::string(tool.name)),
        ("description", Json::string(tool.description)),
        ("parameters", tool.schema),
      ]),
    ),
  ])
}

///|
/// How the request allows tools.
pub fn tool_choice_json(choice : @moonmuse.ToolChoice) -> Json {
  match choice {
    Auto => Json::string("auto")
    NoTools => Json::string("none")
    Required => Json::string("required")
    Named(name) =>
      object_json([
        ("type", Json::string("function")),
        ("function", object_json([("name", Json::string(name))])),
      ])
  }
}

///|
/// The usage object, from what the endpoint reported. A field it did not report stays
/// absent rather than becoming a zero.
pub fn usage_json(usage : @moonmuse.Usage) -> Json {
  let fields = []
  match usage.input {
    Some(input) =>
      fields.push(("prompt_tokens", Json::number(input.to_double())))
    None => ()
  }
  match usage.output {
    Some(output) =>
      fields.push(("completion_tokens", Json::number(output.to_double())))
    None => ()
  }
  match usage.total() {
    Some(total) =>
      fields.push(("total_tokens", Json::number(total.to_double())))
    None => ()
  }
  match usage.cached {
    Some(cached) =>
      fields.push(
        (
          "prompt_tokens_details",
          object_json([("cached_tokens", Json::number(cached.to_double()))]),
        ),
      )
    None => ()
  }
  Json::object(of_fields(fields))
}

///|
/// The usage an OpenAI body reports.
pub fn usage_of(body : Json) -> @moonmuse.Usage {
  let usage = @moonjson.get_object(body, "usage")
  let cached = @moonjson.get_object(body, "usage").bind(map => {
    match map.get("prompt_tokens_details") {
      Some(details) => @moonjson.get_int(details, "cached_tokens")
      None => None
    }
  })
  match usage {
    Some(fields) =>
      {
        input: @moonjson.field(Json::object(fields), "prompt_tokens").bind(value => {
          @moonjson.as_double(value).map(number => number.to_int())
        }),
        output: @moonjson.field(Json::object(fields), "completion_tokens").bind(value => {
            @moonjson.as_double(value).map(number => number.to_int())
          },
        ),
        cached,
      }
    None => @moonmuse.Usage::zero()
  }
}

///|
/// A map from a list of pairs, keeping the last value for a repeated key.
fn of_fields(fields : Array[(String, Json)]) -> Map[String, Json] {
  let map = Map([])
  for pair in fields {
    map[pair.0] = pair.1
  }
  map
}

///|
/// The error body OpenAI sends, for a status the client turned into an `LlmError`.
pub fn error_json(error : @moonmuse.LlmError) -> (Int32, Json) {
  match error {
    @moonmuse.LlmError::Status(code~, body~, ..) => {
      let parsed = @json.loads(body, flavor=@moonjson.strict) catch {
        _ => Json::string(body)
      }
      let message = match parsed {
        Object(map) =>
          match map.get("error") {
            Some(inner) => @moonjson.get_str_or(inner, "message", body)
            None => body
          }
        _ => body
      }
      (
        code,
        object_json([
          (
            "error",
            object_json([
              ("message", Json::string(message)),
              ("type", Json::string("invalid_request_error")),
            ]),
          ),
        ]),
      )
    }
    @moonmuse.LlmError::Stream(message) =>
      (
        400,
        object_json([
          (
            "error",
            object_json([
              ("message", Json::string(message)),
              ("type", Json::string("stream_error")),
            ]),
          ),
        ]),
      )
    @moonmuse.LlmError::Decode(message) =>
      (
        400,
        object_json([
          (
            "error",
            object_json([
              ("message", Json::string(message)),
              ("type", Json::string("invalid_request_error")),
            ]),
          ),
        ]),
      )
    @moonmuse.LlmError::Unsupported(what) =>
      (
        404,
        object_json([
          (
            "error",
            object_json([
              ("message", Json::string(what)),
              ("type", Json::string("not_found_error")),
            ]),
          ),
        ]),
      )
  }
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
fn numbers_json(values : Array[Double]) -> Json {
  Json::array(values.map(value => Json::number(value)))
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
