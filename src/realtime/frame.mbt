///|
/// Pure Sans-I/O codec for OpenAI Realtime WebSocket API frames (and compatible
/// full-duplex multimodal voice sessions).

///|
/// Audio sample encoding exchanged on the realtime wire.
#derive(Eq, Debug)
pub(all) enum AudioFormat {
  Pcm16
  G711Ulaw
  G711Alaw
}

///|
/// Wire name for an audio format.
pub fn AudioFormat::wire(self : AudioFormat) -> String {
  match self {
    Pcm16 => "pcm16"
    G711Ulaw => "g711_ulaw"
    G711Alaw => "g711_alaw"
  }
}

///|
/// Parse an audio format name from the wire.
pub fn AudioFormat::parse(text : String) -> AudioFormat {
  match text {
    "g711_ulaw" => G711Ulaw
    "g711_alaw" => G711Alaw
    _ => Pcm16
  }
}

///|
/// Server-side voice activity detection configuration.
#derive(Eq, Debug)
pub(all) enum TurnDetection {
  ServerVad(threshold~ : Double, prefix_ms~ : Int32, silence_ms~ : Int32)
  Disabled
}

///|
/// Session parameters sent via `session.update`.
#derive(Eq, Debug)
pub(all) struct SessionConfig {
  model : String
  voice : String
  instructions : String
  input_format : AudioFormat
  output_format : AudioFormat
  turn_detection : TurnDetection
  tools : Array[@moonmuse.Tool]
  temperature : Double?
}

///|
/// Default voice session configuration.
pub fn SessionConfig::new(
  model~ : String = "gpt-4o-realtime-preview",
  voice~ : String = "alloy",
  instructions~ : String = "",
  input_format~ : AudioFormat = Pcm16,
  output_format~ : AudioFormat = Pcm16,
  turn_detection~ : TurnDetection = ServerVad(
    threshold=0.5,
    prefix_ms=300,
    silence_ms=500,
  ),
  tools~ : Array[@moonmuse.Tool] = [],
  temperature? : Double,
) -> SessionConfig {
  {
    model,
    voice,
    instructions,
    input_format,
    output_format,
    turn_detection,
    tools,
    temperature,
  }
}

///|
/// Outgoing client event sent over the WebSocket connection.
#derive(Eq, Debug)
pub(all) enum ClientEvent {
  SessionUpdate(SessionConfig)
  AudioAppend(audio~ : String)
  AudioCommit
  AudioClear
  TextCreate(text~ : String)
  ToolResult(call_id~ : String, output~ : String)
  ResponseCreate(instructions~ : String?)
  ResponseCancel(response_id~ : String?)
}

///|
/// Incoming server event decoded from a WebSocket text frame.
#derive(Eq, Debug)
pub(all) enum ServerEvent {
  SessionCreated(id~ : String)
  SessionUpdated(id~ : String)
  SpeechStarted(audio_ms~ : Int32, item_id~ : String)
  SpeechStopped(audio_ms~ : Int32, item_id~ : String)
  AudioCommitted(item_id~ : String)
  AudioCleared
  ResponseCreated(response_id~ : String)
  AudioDelta(response_id~ : String, item_id~ : String, delta~ : String)
  AudioDone(response_id~ : String, item_id~ : String)
  TextDelta(response_id~ : String, delta~ : String)
  TextDone(response_id~ : String, text~ : String)
  TranscriptDelta(response_id~ : String, delta~ : String)
  TranscriptDone(response_id~ : String, transcript~ : String)
  CallArgsDelta(
    response_id~ : String,
    call_id~ : String,
    name~ : String,
    delta~ : String,
  )
  CallArgsDone(
    response_id~ : String,
    call_id~ : String,
    name~ : String,
    arguments~ : String,
  )
  ResponseDone(response_id~ : String, status~ : String)
  ErrorEvent(code~ : String, message~ : String)
  Unknown(kind~ : String, raw~ : Json)
}

///|
fn session_config_json(cfg : SessionConfig) -> Json {
  let fields : Array[(String, Json)] = [
    ("voice", Json::string(cfg.voice)),
    ("input_audio_format", Json::string(cfg.input_format.wire())),
    ("output_audio_format", Json::string(cfg.output_format.wire())),
  ]
  if cfg.model != "" {
    fields.push(("model", Json::string(cfg.model)))
  }
  if cfg.instructions != "" {
    fields.push(("instructions", Json::string(cfg.instructions)))
  }
  match cfg.turn_detection {
    Disabled => fields.push(("turn_detection", Json::null()))
    ServerVad(threshold~, prefix_ms~, silence_ms~) =>
      fields.push(
        (
          "turn_detection",
          @moonmuse.object_json([
            ("type", Json::string("server_vad")),
            ("threshold", Json::number(threshold)),
            ("prefix_padding_ms", Json::number(prefix_ms.to_double())),
            ("silence_duration_ms", Json::number(silence_ms.to_double())),
          ]),
        ),
      )
  }
  if !cfg.tools.is_empty() {
    let encoded = cfg.tools.map(tool => {
      @moonmuse.object_json([
        ("type", Json::string("function")),
        ("name", Json::string(tool.name)),
        ("description", Json::string(tool.description)),
        ("parameters", tool.schema),
      ])
    })
    fields.push(("tools", Json::array(encoded)))
  }
  match cfg.temperature {
    Some(temp) => fields.push(("temperature", Json::number(temp)))
    None => ()
  }
  @moonmuse.object_json(fields)
}

///|
/// Encode a client event into a Realtime WebSocket JSON text frame.
pub fn encode_client(event : ClientEvent, event_id? : String) -> String {
  let fields : Array[(String, Json)] = match event {
    SessionUpdate(cfg) =>
      [
        ("type", Json::string("session.update")),
        ("session", session_config_json(cfg)),
      ]
    AudioAppend(audio~) =>
      [
        ("type", Json::string("input_audio_buffer.append")),
        ("audio", Json::string(audio)),
      ]
    AudioCommit => [("type", Json::string("input_audio_buffer.commit"))]
    AudioClear => [("type", Json::string("input_audio_buffer.clear"))]
    TextCreate(text~) =>
      [
        ("type", Json::string("conversation.item.create")),
        (
          "item",
          @moonmuse.object_json([
            ("type", Json::string("message")),
            ("role", Json::string("user")),
            (
              "content",
              Json::array([
                @moonmuse.object_json([
                  ("type", Json::string("input_text")),
                  ("text", Json::string(text)),
                ]),
              ]),
            ),
          ]),
        ),
      ]
    ToolResult(call_id~, output~) =>
      [
        ("type", Json::string("conversation.item.create")),
        (
          "item",
          @moonmuse.object_json([
            ("type", Json::string("function_call_output")),
            ("call_id", Json::string(call_id)),
            ("output", Json::string(output)),
          ]),
        ),
      ]
    ResponseCreate(instructions~) => {
      let body = match instructions {
        Some(text) => [("instructions", Json::string(text))]
        None => []
      }
      [
        ("type", Json::string("response.create")),
        ("response", @moonmuse.object_json(body)),
      ]
    }
    ResponseCancel(response_id~) => {
      let out : Array[(String, Json)] = [
        ("type", Json::string("response.cancel")),
      ]
      match response_id {
        Some(id) => out.push(("response_id", Json::string(id)))
        None => ()
      }
      out
    }
  }
  match event_id {
    Some(id) => fields.push(("event_id", Json::string(id)))
    None => ()
  }
  @json.dumps(@moonmuse.object_json(fields))
}

///|
/// Decode a server Realtime WebSocket JSON text frame into a `ServerEvent`.
pub fn decode_server(text : StringView) -> ServerEvent raise @moonmuse.LlmError {
  let json = @json.loads(text, flavor=@moonjson.strict) catch {
    _ => raise @moonmuse.Decode("realtime frame is not valid JSON")
  }
  let kind = @moonmuse.json_string_or(json, "type", "")
  if kind == "" {
    raise @moonmuse.Decode("realtime frame missing type field")
  }
  match kind {
    "session.created" => {
      let session = @moonmuse.json_field(json, "session").unwrap_or(
        Json::null(),
      )
      SessionCreated(id=@moonmuse.json_string_or(session, "id", ""))
    }
    "session.updated" => {
      let session = @moonmuse.json_field(json, "session").unwrap_or(
        Json::null(),
      )
      SessionUpdated(id=@moonmuse.json_string_or(session, "id", ""))
    }
    "input_audio_buffer.speech_started" =>
      SpeechStarted(
        audio_ms=@moonmuse.json_int(json, "audio_start_ms").unwrap_or(0),
        item_id=@moonmuse.json_string_or(json, "item_id", ""),
      )
    "input_audio_buffer.speech_stopped" =>
      SpeechStopped(
        audio_ms=@moonmuse.json_int(json, "audio_end_ms").unwrap_or(0),
        item_id=@moonmuse.json_string_or(json, "item_id", ""),
      )
    "input_audio_buffer.committed" =>
      AudioCommitted(item_id=@moonmuse.json_string_or(json, "item_id", ""))
    "input_audio_buffer.cleared" => AudioCleared
    "response.created" => {
      let resp = @moonmuse.json_field(json, "response").unwrap_or(Json::null())
      ResponseCreated(response_id=@moonmuse.json_string_or(resp, "id", ""))
    }
    "response.audio.delta" =>
      AudioDelta(
        response_id=@moonmuse.json_string_or(json, "response_id", ""),
        item_id=@moonmuse.json_string_or(json, "item_id", ""),
        delta=@moonmuse.json_string_or(json, "delta", ""),
      )
    "response.audio.done" =>
      AudioDone(
        response_id=@moonmuse.json_string_or(json, "response_id", ""),
        item_id=@moonmuse.json_string_or(json, "item_id", ""),
      )
    "response.text.delta" =>
      TextDelta(
        response_id=@moonmuse.json_string_or(json, "response_id", ""),
        delta=@moonmuse.json_string_or(json, "delta", ""),
      )
    "response.text.done" =>
      TextDone(
        response_id=@moonmuse.json_string_or(json, "response_id", ""),
        text=@moonmuse.json_string_or(json, "text", ""),
      )
    "response.audio_transcript.delta" =>
      TranscriptDelta(
        response_id=@moonmuse.json_string_or(json, "response_id", ""),
        delta=@moonmuse.json_string_or(json, "delta", ""),
      )
    "response.audio_transcript.done" =>
      TranscriptDone(
        response_id=@moonmuse.json_string_or(json, "response_id", ""),
        transcript=@moonmuse.json_string_or(json, "transcript", ""),
      )
    "response.function_call_arguments.delta" =>
      CallArgsDelta(
        response_id=@moonmuse.json_string_or(json, "response_id", ""),
        call_id=@moonmuse.json_string_or(json, "call_id", ""),
        name=@moonmuse.json_string_or(json, "name", ""),
        delta=@moonmuse.json_string_or(json, "delta", ""),
      )
    "response.function_call_arguments.done" =>
      CallArgsDone(
        response_id=@moonmuse.json_string_or(json, "response_id", ""),
        call_id=@moonmuse.json_string_or(json, "call_id", ""),
        name=@moonmuse.json_string_or(json, "name", ""),
        arguments=@moonmuse.json_string_or(json, "arguments", ""),
      )
    "response.done" => {
      let resp = @moonmuse.json_field(json, "response").unwrap_or(Json::null())
      ResponseDone(
        response_id=@moonmuse.json_string_or(resp, "id", ""),
        status=@moonmuse.json_string_or(resp, "status", "completed"),
      )
    }
    "error" => {
      let err = @moonmuse.json_field(json, "error").unwrap_or(Json::null())
      ErrorEvent(
        code=@moonmuse.json_string_or(err, "code", "unknown"),
        message=@moonmuse.json_string_or(err, "message", ""),
      )
    }
    _ => Unknown(kind~, raw=json)
  }
}

///|
/// Project a text-bearing or tool-call server event into the shared `Delta` stream shape.
pub fn ServerEvent::to_delta(self : ServerEvent) -> @moonmuse.Delta? {
  match self {
    TextDelta(delta~, ..) | TranscriptDelta(delta~, ..) =>
      Some(@moonmuse.Delta::Text(delta))
    CallArgsDelta(call_id~, delta~, ..) =>
      Some(@moonmuse.Delta::CallArgs(id=call_id, chunk=delta))
    _ => None
  }
}

///|
pub extend AudioFormat with Eq::{equal, not_equal}

///|
pub extend AudioFormat with Debug::{to_repr}

///|
pub extend TurnDetection with Eq::{equal, not_equal}

///|
pub extend TurnDetection with Debug::{to_repr}

///|
pub extend SessionConfig with Eq::{equal, not_equal}

///|
pub extend SessionConfig with Debug::{to_repr}

///|
pub extend ClientEvent with Eq::{equal, not_equal}

///|
pub extend ClientEvent with Debug::{to_repr}

///|
pub extend ServerEvent with Eq::{equal, not_equal}

///|
pub extend ServerEvent with Debug::{to_repr}
