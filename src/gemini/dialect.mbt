///|
/// Gemini's wire format. Two things make it unlike the other three: the model name is part
/// of the path rather than the body, and a function call carries no id, so one is
/// synthesized deterministically here and reused for the result that answers it.

///|
/// The Gemini wire format.
pub struct Wire {}

///|
/// The one instance; it carries no state.
pub let dialect : Wire = Wire::{ }

///|
/// The generateContent call for `request`.
pub fn generate_call(request : @moonmuse.Request) -> @moonmuse.Call {
  let names = Map([])
  for message in request.messages {
    for part in message.parts {
      match part {
        @moonmuse.Part::Call(id~, name~, ..) => names[id] = name
        _ => ()
      }
    }
  }
  let contents = []
  for message in request.messages {
    match message.role {
      @moonmuse.Role::System => ()
      _ => contents.push(content_json(message, names))
    }
  }
  let fields : Array[(String, Json)] = [("contents", Json::array(contents))]
  let mut system = ""
  for message in request.messages {
    if message.role == @moonmuse.Role::System {
      let text = message.text_content(separator="\n")
      if text != "" {
        if system != "" {
          system = system + "\n"
        }
        system = system + text
      }
    }
  }
  if system != "" {
    fields.push(
      (
        "systemInstruction",
        object_json([("parts", Json::array([text_part(system)]))]),
      ),
    )
  }
  if !request.tools.is_empty() {
    let declarations = []
    for tool in request.tools {
      declarations.push(
        object_json([
          ("name", Json::string(tool.name)),
          ("description", Json::string(tool.description)),
          ("parameters", sanitize_schema(tool.schema)),
        ]),
      )
    }
    fields.push(
      (
        "tools",
        Json::array([
          object_json([("functionDeclarations", Json::array(declarations))]),
        ]),
      ),
    )
  }
  let generation = []
  match request.temperature {
    Some(value) => generation.push(("temperature", Json::number(value)))
    None => ()
  }
  match request.max_tokens {
    Some(value) =>
      generation.push(("maxOutputTokens", Json::number(value.to_double())))
    None => ()
  }
  if !request.stop.is_empty() {
    generation.push(("stopSequences", strings_json(request.stop)))
  }
  if !generation.is_empty() {
    fields.push(("generationConfig", object_json(generation)))
  }
  let mode = match request.choice {
    @moonmuse.ToolChoice::Auto => "AUTO"
    @moonmuse.ToolChoice::NoTools => "NONE"
    @moonmuse.ToolChoice::Required => "ANY"
    @moonmuse.ToolChoice::Named(_) => "ANY"
  }
  if !request.tools.is_empty() {
    fields.push(
      (
        "toolConfig",
        object_json([
          ("functionCallingConfig", object_json([("mode", Json::string(mode))])),
        ]),
      ),
    )
  }
  let path = "/models/" + request.model + ":generateContent"
  @moonmuse.Call::new(
    "POST",
    path,
    Json::object(merge_json(of_pairs(fields), request.extra)),
  )
}

///|
/// The reply a generateContent body describes.
pub fn generate_reply(
  status : Int32,
  body : Json,
) -> @moonmuse.Reply raise @moonmuse.LlmError {
  if status >= 400 {
    raise @moonmuse.LlmError::Status(
      code=status,
      body=@json.dumps(body),
      retry_after=None,
    )
  }
  let candidates = @moonjson.get_array(body, "candidates").unwrap_or([])
  if candidates.is_empty() {
    raise @moonmuse.LlmError::Decode("generateContent returned no candidates")
  }
  let candidate = candidates[0]
  let parts = []
  let mut call_index = 0
  match @moonjson.get_object(candidate, "content") {
    Some(fields) =>
      for
        part in @moonjson.get_array(Json::object(fields), "parts").unwrap_or([]) {
        match @moonjson.field(part, "text") {
          Some(String(text)) =>
            if text != "" {
              parts.push(@moonmuse.Part::text(text))
            }
          _ => ()
        }
        match @moonjson.field(part, "functionCall") {
          Some(call) => {
            let id = "call_" + call_index.to_string()
            call_index = call_index + 1
            parts.push(
              @moonmuse.Part::call(
                id,
                @moonjson.get_str_or(call, "name", ""),
                @moonjson.field(call, "args").unwrap_or(Json::object(Map([]))),
              ),
            )
          }
          None => ()
        }
      }
    None => ()
  }
  @moonmuse.Reply::new(
    @moonmuse.Message::new(@moonmuse.Role::Assistant, parts),
    finish=@moonmuse.Finish::of(
      @moonjson.get_str_or(candidate, "finishReason", "STOP"),
    ),
    usage=usage_of(body),
    raw=body,
  )
}

///|
/// The body that answers `reply`. The candidate count and model version are the fields
/// Gemini always writes, so they are written here too.
pub fn generate_answer(reply : @moonmuse.Reply) -> Json {
  let parts = []
  for part in reply.message.parts {
    match part {
      @moonmuse.Part::Text(text) =>
        if text != "" {
          parts.push(text_part(text))
        }
      @moonmuse.Part::Call(name~, args~, ..) =>
        parts.push(
          object_json([
            (
              "functionCall",
              object_json([("name", Json::string(name)), ("args", args)]),
            ),
          ]),
        )
      _ => ()
    }
  }
  let usage = []
  match reply.usage.input {
    Some(value) =>
      usage.push(("promptTokenCount", Json::number(value.to_double())))
    None => ()
  }
  match reply.usage.output {
    Some(value) =>
      usage.push(("candidatesTokenCount", Json::number(value.to_double())))
    None => ()
  }
  match reply.usage.cached {
    Some(value) =>
      usage.push(("cachedContentTokenCount", Json::number(value.to_double())))
    None => ()
  }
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
          ("finishReason", Json::string(finish_code(reply.finish))),
          ("index", Json::number(0.0)),
        ]),
      ]),
    ),
    ("usageMetadata", object_json(usage)),
    (
      "modelVersion",
      Json::string(@moonjson.get_str_or(reply.raw, "modelVersion", "moonmuse")),
    ),
  ])
}

///|
/// The request a generateContent body asks for.
pub fn generate_parse(
  body : Json,
  model : String,
) -> @moonmuse.Request raise @moonmuse.LlmError {
  if model == "" {
    raise @moonmuse.LlmError::Decode("generateContent path has no model")
  }
  let messages = []
  match @moonjson.get_object(body, "systemInstruction") {
    Some(fields) => {
      let text = parts_text(Json::object(fields))
      if text != "" {
        messages.push(@moonmuse.Message::system(text))
      }
    }
    None => ()
  }
  for item in @moonjson.get_array(body, "contents").unwrap_or([]) {
    messages.push(content_of(item))
  }
  let tools = []
  for group in @moonjson.get_array(body, "tools").unwrap_or([]) {
    for
      declaration in @moonjson.get_array(group, "functionDeclarations").unwrap_or([],
      ) {
      tools.push(
        @moonmuse.Tool::new(
          @moonjson.get_str_or(declaration, "name", ""),
          @moonjson.get_str_or(declaration, "description", ""),
          schema=@moonjson.field(declaration, "parameters").unwrap_or(
            Json::object(Map([])),
          ),
        ),
      )
    }
  }
  let config = @moonjson.field(body, "generationConfig").unwrap_or(Json::null())
  let choice = match @moonjson.get_object(body, "toolConfig") {
    Some(fields) => {
      let calling = @moonjson.field(
        Json::object(fields),
        "functionCallingConfig",
      ).unwrap_or(Json::null())
      match @moonjson.get_string(calling, "mode") {
        Some("NONE") => @moonmuse.ToolChoice::NoTools
        Some("ANY") => @moonmuse.ToolChoice::Required
        _ => @moonmuse.ToolChoice::Auto
      }
    }
    None => @moonmuse.ToolChoice::Auto
  }
  @moonmuse.Request::new(
    model,
    messages,
    tools~,
    choice~,
    temperature?=@moonjson.get_double(config, "temperature"),
    max_tokens?=@moonjson.get_int(config, "maxOutputTokens"),
    stop=json_strings(
      @moonjson.field(config, "stopSequences").unwrap_or(Json::null()),
    ),
  )
}
