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
  @moonmuse.object_json([("text", Json::string(text))])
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
    @moonmuse.Assistant => "model"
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
          @moonmuse.object_json([
            (
              "inlineData",
              @moonmuse.object_json([
                ("mimeType", Json::string(media.unwrap_or("image/png"))),
                ("data", Json::string(url)),
              ]),
            ),
          ]),
        )
      @moonmuse.Part::Call(name~, args~, ..) =>
        parts.push(
          @moonmuse.object_json([
            (
              "functionCall",
              @moonmuse.object_json([
                ("name", Json::string(name)),
                ("args", args),
              ]),
            ),
          ]),
        )
      @moonmuse.Part::Result(id~, content~, error~) =>
        parts.push(
          @moonmuse.object_json([
            (
              "functionResponse",
              @moonmuse.object_json([
                ("name", Json::string(names.get(id).unwrap_or("tool"))),
                (
                  "response",
                  @moonmuse.object_json([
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
  @moonmuse.object_json([
    ("role", Json::string(role)),
    ("parts", Json::array(parts)),
  ])
}

///|
/// The usage a Gemini body reports.
pub fn usage_of(body : Json) -> @moonmuse.Usage {
  match @moonmuse.json_object(body, "usageMetadata") {
    Some(fields) => {
      let usage = Json::object(fields)
      {
        input: @moonmuse.json_int(usage, "promptTokenCount"),
        output: @moonmuse.json_int(usage, "candidatesTokenCount"),
        cached: @moonmuse.json_int(usage, "cachedContentTokenCount"),
      }
    }
    None => @moonmuse.Usage::zero()
  }
}

///|
/// The finish reason as Gemini spells it.
pub fn finish_code(finish : @moonmuse.Finish) -> String {
  match finish {
    @moonmuse.Stop => "STOP"
    @moonmuse.Length => "MAX_TOKENS"
    @moonmuse.Calls => "STOP"
    @moonmuse.Filtered => "SAFETY"
    @moonmuse.Other(reason) => reason
  }
}

///|
/// The text of every text part in a content object.
fn parts_text(content : Json) -> String {
  @moonmuse.json_array(content, "parts")
  .filter_map(part => @moonmuse.json_string(part, "text"))
  .join("")
}

///|
/// One `contents` entry as a message. Function calls get ids in arrival order, the same
/// rule the reply reader uses, so a call and its result pair up.
fn content_of(item : Json) -> @moonmuse.Message {
  let role = match @moonmuse.json_string(item, "role").unwrap_or("user") {
    "model" => @moonmuse.Assistant
    "system" => @moonmuse.System
    _ => @moonmuse.User
  }
  let parts = []
  for part in @moonmuse.json_array(item, "parts") {
    match @moonmuse.json_field(part, "text") {
      Some(String(text)) => parts.push(@moonmuse.Part::text(text))
      _ => ()
    }
    match @moonmuse.json_field(part, "functionCall") {
      Some(call) =>
        parts.push(
          @moonmuse.Part::call(
            "call_" + parts.length().to_string(),
            @moonmuse.json_string_or(call, "name", ""),
            @moonmuse.json_field(call, "args").unwrap_or(Json::object(Map([]))),
          ),
        )
      None => ()
    }
    match @moonmuse.json_field(part, "functionResponse") {
      Some(response) => {
        let content = match @moonmuse.json_object(response, "response") {
          Some(fields) => {
            let inner = Json::object(fields)
            match @moonmuse.json_string(inner, "content") {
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
    @moonmuse.Status(code~, body~, ..) => (code, body)
    @moonmuse.Stream(message) => (400, message)
    @moonmuse.Decode(message) => (400, message)
    @moonmuse.Unsupported(what) => (404, what)
  }
  (
    status,
    @moonmuse.object_json([
      (
        "error",
        @moonmuse.object_json([
          ("code", Json::number(status.to_double())),
          ("message", Json::string(message)),
          ("status", Json::string("INVALID_ARGUMENT")),
        ]),
      ),
    ]),
  )
}
