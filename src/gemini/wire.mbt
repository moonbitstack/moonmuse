///|
/// Gemini wire JSON encoders, decoders, and JSON Schema sanitizer shared by client
/// and server.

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
/// A text part.
fn text_part(text : String) -> Json {
  object_json([("text", Json::string(text))])
}

///|
/// Recursively remove JSON Schema keywords rejected by Gemini `functionDeclarations`
/// (`$schema`, `$defs`, `additionalProperties`).
pub fn sanitize_schema(schema : Json) -> Json {
  match schema {
    Object(fields) => {
      let out = Map([])
      for key, value in fields {
        if key == "$schema" || key == "$defs" || key == "additionalProperties" {
          continue
        }
        out[key] = sanitize_schema(value)
      }
      Json::object(out)
    }
    Array(items) => Json::array(items.map(sanitize_schema))
    other => other
  }
}

///|
/// One message as a `content` entry. Gemini's assistant role is called `model`, and a tool
/// result is a `functionResponse` part in a user turn.
fn content_json(
  message : @moonmuse.Message,
  names : Map[String, String],
) -> Json {
  let role = match message.role {
    @moonmuse.Role::Assistant => "model"
    _ => "user"
  }
  let parts = []
  for part in message.parts {
    match part {
      @moonmuse.Part::Text(text) =>
        if text != "" {
          parts.push(text_part(text))
        }
      @moonmuse.Part::Image(url~, media~) =>
        parts.push(
          object_json([
            (
              "inlineData",
              object_json([
                ("mimeType", Json::string(media.unwrap_or("image/png"))),
                ("data", Json::string(url)),
              ]),
            ),
          ]),
        )
      @moonmuse.Part::Call(name~, args~, ..) =>
        parts.push(
          object_json([
            (
              "functionCall",
              object_json([("name", Json::string(name)), ("args", args)]),
            ),
          ]),
        )
      @moonmuse.Part::Result(id~, content~, error~) =>
        parts.push(
          object_json([
            (
              "functionResponse",
              object_json([
                ("name", Json::string(names.get(id).unwrap_or("tool"))),
                (
                  "response",
                  object_json([
                    (
                      "content",
                      if error {
                        Json::string("error: " + content)
                      } else {
                        Json::string(content)
                      },
                    ),
                  ]),
                ),
              ]),
            ),
          ]),
        )
    }
  }
  object_json([("role", Json::string(role)), ("parts", Json::array(parts))])
}

///|
/// The usage a Gemini body reports.
pub fn usage_of(body : Json) -> @moonmuse.Usage {
  match @moonjson.get_object(body, "usageMetadata") {
    Some(fields) => {
      let usage = Json::object(fields)
      {
        input: @moonjson.get_int(usage, "promptTokenCount"),
        output: @moonjson.get_int(usage, "candidatesTokenCount"),
        cached: @moonjson.get_int(usage, "cachedContentTokenCount"),
      }
    }
    None => @moonmuse.Usage::zero()
  }
}

///|
/// The finish reason as Gemini spells it.
pub fn finish_code(finish : @moonmuse.Finish) -> String {
  match finish {
    @moonmuse.Finish::Stop => "STOP"
    @moonmuse.Finish::Length => "MAX_TOKENS"
    @moonmuse.Finish::Calls => "STOP"
    @moonmuse.Finish::Filtered => "SAFETY"
    @moonmuse.Finish::Other(reason) => reason
  }
}

///|
/// The text of every text part in a content object.
fn parts_text(content : Json) -> String {
  @moonjson.get_array(content, "parts")
  .unwrap_or([])
  .filter_map(part => @moonjson.get_string(part, "text"))
  .join("")
}

///|
/// One `contents` entry as a message. Function calls get ids in arrival order, the same
/// rule the reply reader uses, so a call and its result pair up.
fn content_of(item : Json) -> @moonmuse.Message {
  let role = match @moonjson.get_string(item, "role").unwrap_or("user") {
    "model" => @moonmuse.Role::Assistant
    "system" => @moonmuse.Role::System
    _ => @moonmuse.Role::User
  }
  let parts = []
  for part in @moonjson.get_array(item, "parts").unwrap_or([]) {
    match @moonjson.field(part, "text") {
      Some(String(text)) => parts.push(@moonmuse.Part::text(text))
      _ => ()
    }
    match @moonjson.field(part, "functionCall") {
      Some(call) =>
        parts.push(
          @moonmuse.Part::call(
            "call_" + parts.length().to_string(),
            @moonjson.get_str_or(call, "name", ""),
            @moonjson.field(call, "args").unwrap_or(Json::object(Map([]))),
          ),
        )
      None => ()
    }
    match @moonjson.field(part, "functionResponse") {
      Some(response) => {
        let content = match @moonjson.get_object(response, "response") {
          Some(fields) => {
            let inner = Json::object(fields)
            match @moonjson.get_string(inner, "content") {
              Some(text) => (text, false)
              None => (@json.dumps(inner), false)
            }
          }
          None => ("", false)
        }
        parts.push(@moonmuse.Part::result("", content.0, error=content.1))
      }
      None => ()
    }
  }
  @moonmuse.Message::new(role, parts)
}

///|
/// The error body Gemini sends.
pub fn error_json(error : @moonmuse.LlmError) -> (Int32, Json) {
  let (status, message) = match error {
    @moonmuse.LlmError::Status(code~, body~, ..) => (code, body)
    @moonmuse.LlmError::Stream(message) => (400, message)
    @moonmuse.LlmError::Decode(message) => (400, message)
    @moonmuse.LlmError::Unsupported(what) => (404, what)
  }
  (
    status,
    object_json([
      (
        "error",
        object_json([
          ("code", Json::number(status.to_double())),
          ("message", Json::string(message)),
          ("status", Json::string("INVALID_ARGUMENT")),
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
