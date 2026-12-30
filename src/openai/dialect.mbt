///|
/// OpenAI's chat-completions shape. One value of this type serves both directions: the
/// client asks in this format, and a gateway that offers this format answers in it.

///|
/// The OpenAI wire format.
pub struct Wire {}

///|
/// The one instance; it carries no state, so a dialect can be a value.
pub let dialect : Wire = Wire::{ }

///|
/// Whether a body's `stream` field asks for a streamed answer.
pub fn is_stream(body : Json) -> Bool {
  @moonjson.get_bool(body, "stream").unwrap_or(false)
}

///|
/// The chat-completions call for `request`, with `extra` merged in last.
pub fn chat_call(request : @moonmuse.Request) -> @moonmuse.Call {
  let messages = []
  for message in request.messages {
    for item in messages_json(message) {
      messages.push(item)
    }
  }
  let fields : Array[(String, Json)] = [
    ("model", Json::string(request.model)),
    ("messages", Json::array(messages)),
  ]
  if !request.tools.is_empty() {
    fields.push(("tools", Json::array(request.tools.map(tool_json))))
  }
  if request.choice != @moonmuse.ToolChoice::Auto {
    fields.push(("tool_choice", tool_choice_json(request.choice)))
  }
  match request.temperature {
    Some(value) => fields.push(("temperature", Json::number(value)))
    None => ()
  }
  match request.max_tokens {
    Some(value) => fields.push(("max_tokens", Json::number(value.to_double())))
    None => ()
  }
  if !request.stop.is_empty() {
    fields.push(("stop", strings_json(request.stop)))
  }
  let body = Json::object(merge_json(of_pairs(fields), request.extra))
  @moonmuse.Call::new("POST", "/chat/completions", body)
}

///|
/// A map from pairs, last one winning.
fn of_pairs(fields : Array[(String, Json)]) -> Map[String, Json] {
  let map = Map([])
  for pair in fields {
    map[pair.0] = pair.1
  }
  map
}

///|
/// The reply a chat-completions body describes. A non-success status becomes an
/// `LlmError` rather than a reply with an empty message.
pub fn chat_reply(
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
  let choices = @moonjson.get_array(body, "choices").unwrap_or([])
  guard !choices.is_empty() else {
    raise @moonmuse.LlmError::Decode(
      "chat completion has no choices: " + @json.dumps(body),
    )
  }
  let choice = choices[0]
  let message = @moonjson.get_object(choice, "message")
  let parts = []
  match message {
    Some(fields) => {
      let wire_message = Json::object(fields)
      match @moonjson.get_string(wire_message, "content") {
        Some(text) => if text != "" { parts.push(@moonmuse.Part::text(text)) }
        None => ()
      }
      for item in @moonjson.get_array(wire_message, "tool_calls").unwrap_or([]) {
        parts.push(call_part(item))
      }
      match @moonjson.get_object(wire_message, "function_call") {
        Some(fields) =>
          parts.push(
            @moonmuse.Part::call(
              "",
              @moonjson.get_str_or(Json::object(fields), "name", ""),
              parse_arguments(
                @moonjson.get_str_or(Json::object(fields), "arguments", ""),
              ),
            ),
          )
        None => ()
      }
    }
    None => ()
  }
  let finish = @moonmuse.Finish::of(
    @moonjson.get_str_or(choice, "finish_reason", "stop"),
  )
  let reply = @moonmuse.Reply::new(
    @moonmuse.Message::new(@moonmuse.Role::Assistant, parts),
    finish~,
    usage=usage_of(body),
    raw=body,
  )
  reply
}

///|
/// One `tool_calls` entry as a call part.
pub fn call_part(item : Json) -> @moonmuse.Part {
  let function = match @moonjson.get_object(item, "function") {
    Some(fields) => Json::object(fields)
    None => Json::null()
  }
  @moonmuse.Part::call(
    @moonjson.get_str_or(item, "id", ""),
    @moonjson.get_str_or(function, "name", ""),
    parse_arguments(@moonjson.get_str_or(function, "arguments", "")),
  )
}

///|
/// Tool arguments arrive as a JSON string inside the JSON body, and a model can send a
/// string that is not JSON. That is the tool's problem to report, not the transport's to
/// crash on, so the unparsable case becomes an empty object.
pub fn parse_arguments(text : String) -> Json {
  parse_json_lossy(text)
}

///|
/// The chat-completions body that answers `reply`.
pub fn chat_answer(reply : @moonmuse.Reply) -> Json {
  let calls = reply.message.calls()
  let text = reply.message.text_content(separator="")
  let fields = [("role", Json::string("assistant"))]
  fields.push(
    (
      "content",
      if text == "" && !calls.is_empty() {
        Json::null()
      } else {
        Json::string(text)
      },
    ),
  )
  if !calls.is_empty() {
    let encoded = []
    for part in calls {
      match part {
        @moonmuse.Part::Call(id~, name~, args~) =>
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
  object_json([
    ("id", Json::string("chatcmpl-" + reply_timestamp(reply))),
    ("object", Json::string("chat.completion")),
    (
      "choices",
      Json::array([
        object_json([
          ("index", Json::number(0.0)),
          ("message", object_json(fields)),
          ("finish_reason", Json::string(finish_code(reply.finish))),
        ]),
      ]),
    ),
    ("usage", usage_json(reply.usage)),
  ])
}

///|
/// A stable id for an answer this library produced. The number is the reply's text
/// length and its first token count, so replaying the same reply yields the same id.
fn reply_timestamp(reply : @moonmuse.Reply) -> String {
  (reply.message.text_content(separator="").length() +
  reply.usage.total().unwrap_or(0)).to_string()
}

///|
/// The finish reason as the wire spells it.
pub fn finish_code(finish : @moonmuse.Finish) -> String {
  match finish {
    @moonmuse.Finish::Stop => "stop"
    @moonmuse.Finish::Length => "length"
    @moonmuse.Finish::Calls => "tool_calls"
    @moonmuse.Finish::Filtered => "content_filter"
    @moonmuse.Finish::Other(reason) => reason
  }
}

///|
/// The request a chat-completions body asks for, with the fields this library does not
/// model kept in `extra`.
pub fn chat_parse(body : Json) -> @moonmuse.Request raise @moonmuse.LlmError {
  let model = @moonjson.get_str_or(body, "model", "")
  if model == "" {
    raise @moonmuse.LlmError::Decode("chat request has no model")
  }
  let messages = []
  for item in @moonjson.get_array(body, "messages").unwrap_or([]) {
    for one in messages_of(item) {
      messages.push(one)
    }
  }
  let tools = []
  for item in @moonjson.get_array(body, "tools").unwrap_or([]) {
    let function = match @moonjson.get_object(item, "function") {
      Some(fields) => Json::object(fields)
      None => item
    }
    tools.push(
      @moonmuse.Tool::new(
        @moonjson.get_str_or(function, "name", ""),
        @moonjson.get_str_or(function, "description", ""),
        schema=@moonjson.field(function, "parameters").unwrap_or(
          Json::object(Map([])),
        ),
      ),
    )
  }
  let choice = match @moonjson.field(body, "tool_choice") {
    Some(String("auto")) => @moonmuse.ToolChoice::Auto
    Some(String("none")) => @moonmuse.ToolChoice::NoTools
    Some(String("required")) => @moonmuse.ToolChoice::Required
    Some(Object(fields)) =>
      match fields.get("function") {
        Some(inner) =>
          @moonmuse.ToolChoice::Named(@moonjson.get_str_or(inner, "name", ""))
        None => @moonmuse.ToolChoice::Auto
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
    stop=json_strings(@moonjson.field(body, "stop").unwrap_or(Json::null())),
    extra~,
  )
}

///|
/// The messages a wire message describes. An assistant message that called tools and a
/// tool message that answers them both map back to one shared message.
pub fn messages_of(item : Json) -> Array[@moonmuse.Message] {
  let role = match @moonjson.get_string(item, "role").unwrap_or("user") {
    "system" | "developer" => @moonmuse.Role::System
    "assistant" => @moonmuse.Role::Assistant
    "tool" | "function" => @moonmuse.Role::Tool
    _ => @moonmuse.Role::User
  }
  let parts = []
  match @moonjson.field(item, "content") {
    Some(String(text)) =>
      if text != "" || role != @moonmuse.Role::Assistant {
        parts.push(@moonmuse.Part::text(text))
      }
    Some(Array(items)) =>
      for part in items {
        match @moonjson.get_string(part, "type") {
          Some("text") =>
            parts.push(
              @moonmuse.Part::text(@moonjson.get_str_or(part, "text", "")),
            )
          Some("image_url") => {
            let url = match @moonjson.get_object(part, "image_url") {
              Some(fields) =>
                @moonjson.get_str_or(Json::object(fields), "url", "")
              None => ""
            }
            parts.push(@moonmuse.Part::Image(url~, media=None))
          }
          _ => ()
        }
      }
    _ => ()
  }
  for entry in @moonjson.get_array(item, "tool_calls").unwrap_or([]) {
    parts.push(call_part(entry))
  }
  if role == @moonmuse.Role::Tool {
    let id = @moonjson.get_str_or(item, "tool_call_id", "")
    let content = parts.map(part => part.text_of()).join("")
    return [@moonmuse.Message::tool(content, id~)]
  }
  [@moonmuse.Message::new(role, parts)]
}
