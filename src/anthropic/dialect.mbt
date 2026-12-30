///|
/// Anthropic's wire format. One value serves the client and the server, so a gateway that
/// offers this format cannot drift from the client that speaks it.

///|
/// The Anthropic wire format.
pub struct Wire {}

///|
/// The one instance; it carries no state.
pub let dialect : Wire = Wire::{ }

///|
/// The version header Anthropic requires. A gateway serving this format sends it too.
pub let version : String = "2023-06-01"

///|
/// The keys `request` writes; anything else in a served body is kept as `extra`.
pub let request_keys : Array[String] = [
  "model", "messages", "system", "max_tokens", "temperature", "tools", "tool_choice",
  "stop_sequences", "stream",
]

///|
/// The Messages API call for `request`.
pub fn message_call(request : @moonmuse.Request) -> @moonmuse.Call {
  let messages = []
  let mut system = ""
  for message in request.messages {
    match message.role {
      @moonmuse.Role::System => {
        let text = message.text_content(separator="\n")
        if text != "" {
          if system != "" {
            system = system + "\n"
          }
          system = system + text
        }
      }
      _ => messages.push(message_json(message))
    }
  }
  let fields : Array[(String, Json)] = [
    ("model", Json::string(request.model)),
    ("max_tokens", Json::number(request.max_tokens.unwrap_or(4096).to_double())),
    ("messages", Json::array(messages)),
  ]
  if system != "" {
    fields.push(("system", Json::string(system)))
  }
  match request.temperature {
    Some(value) => fields.push(("temperature", Json::number(value)))
    None => ()
  }
  if !request.stop.is_empty() {
    fields.push(("stop_sequences", strings_json(request.stop)))
  }
  if !request.tools.is_empty() &&
    request.choice != @moonmuse.ToolChoice::NoTools {
    fields.push(("tools", Json::array(request.tools.map(tool_json))))
  }
  match request.choice {
    @moonmuse.ToolChoice::Auto => ()
    @moonmuse.ToolChoice::NoTools => ()
    @moonmuse.ToolChoice::Required =>
      fields.push(("tool_choice", object_json([("type", Json::string("any"))])))
    @moonmuse.ToolChoice::Named(name) =>
      fields.push(
        (
          "tool_choice",
          object_json([
            ("type", Json::string("tool")),
            ("name", Json::string(name)),
          ]),
        ),
      )
  }
  @moonmuse.Call::new(
    "POST",
    "/messages",
    Json::object(merge_json(of_pairs(fields), request.extra)),
  )
}

///|
/// The reply a Messages body describes.
pub fn message_reply(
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
  let parts = []
  for block in @moonjson.get_array(body, "content").unwrap_or([]) {
    match @moonjson.get_string(block, "type") {
      Some("text") =>
        parts.push(
          @moonmuse.Part::text(@moonjson.get_str_or(block, "text", "")),
        )
      Some("tool_use") =>
        parts.push(
          @moonmuse.Part::call(
            @moonjson.get_str_or(block, "id", ""),
            @moonjson.get_str_or(block, "name", ""),
            @moonjson.field(block, "input").unwrap_or(Json::object(Map([]))),
          ),
        )
      _ => ()
    }
  }
  @moonmuse.Reply::new(
    @moonmuse.Message::new(@moonmuse.Role::Assistant, parts),
    finish=@moonmuse.Finish::of(
      @moonjson.get_str_or(body, "stop_reason", "end_turn"),
    ),
    usage=usage_of(body),
    raw=body,
  )
}

///|
/// The Messages body that answers `reply`.
pub fn message_answer(reply : @moonmuse.Reply) -> Json {
  let blocks = []
  for part in reply.message.parts {
    match part {
      @moonmuse.Part::Text(text) =>
        blocks.push(
          object_json([
            ("type", Json::string("text")),
            ("text", Json::string(text)),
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
      _ => ()
    }
  }
  let usage = []
  match reply.usage.input {
    Some(value) => usage.push(("input_tokens", Json::number(value.to_double())))
    None => ()
  }
  match reply.usage.output {
    Some(value) =>
      usage.push(("output_tokens", Json::number(value.to_double())))
    None => ()
  }
  match reply.usage.cached {
    Some(value) =>
      usage.push(("cache_read_input_tokens", Json::number(value.to_double())))
    None => ()
  }
  object_json([
    ("id", Json::string("msg_moonmuse")),
    ("type", Json::string("message")),
    ("role", Json::string("assistant")),
    ("model", Json::string(@moonjson.get_str_or(reply.raw, "model", ""))),
    ("content", Json::array(blocks)),
    ("stop_reason", Json::string(stop_code(reply.finish))),
    (
      "stop_sequence",
      match reply.finish {
        @moonmuse.Finish::Other(reason) => Json::string(reason)
        _ => Json::null()
      },
    ),
    ("usage", object_json(usage)),
  ])
}

///|
/// The request a Messages body asks for.
pub fn message_parse(body : Json) -> @moonmuse.Request raise @moonmuse.LlmError {
  let model = @moonjson.get_str_or(body, "model", "")
  if model == "" {
    raise @moonmuse.LlmError::Decode("messages request has no model")
  }
  let messages = []
  match @moonjson.get_string(body, "system") {
    Some(text) => messages.push(@moonmuse.Message::system(text))
    None => ()
  }
  for item in @moonjson.get_array(body, "messages").unwrap_or([]) {
    for message in messages_of(item) {
      messages.push(message)
    }
  }
  let tools = []
  for item in @moonjson.get_array(body, "tools").unwrap_or([]) {
    tools.push(
      @moonmuse.Tool::new(
        @moonjson.get_str_or(item, "name", ""),
        @moonjson.get_str_or(item, "description", ""),
        schema=@moonjson.field(item, "input_schema").unwrap_or(
          Json::object(Map([])),
        ),
      ),
    )
  }
  let choice = match @moonjson.field(body, "tool_choice") {
    Some(String("any")) => @moonmuse.ToolChoice::Required
    Some(String("none")) => @moonmuse.ToolChoice::NoTools
    Some(Object(fields)) =>
      match fields.get("name") {
        Some(String(name)) => @moonmuse.ToolChoice::Named(name)
        _ => @moonmuse.ToolChoice::Auto
      }
    _ => @moonmuse.ToolChoice::Auto
  }
  let extra = Map([])
  match body {
    Object(fields) =>
      for key, value in fields {
        let mut known = false
        for name in request_keys {
          if name == key {
            known = true
          }
        }
        if !known {
          extra[key] = value
        }
      }
    _ => ()
  }
  @moonmuse.Request::new(
    model,
    messages,
    tools~,
    choice~,
    temperature?=@moonjson.get_double(body, "temperature"),
    max_tokens?=@moonjson.get_int(body, "max_tokens"),
    stop=json_strings(
      @moonjson.field(body, "stop_sequences").unwrap_or(Json::null()),
    ),
    extra~,
  )
}
