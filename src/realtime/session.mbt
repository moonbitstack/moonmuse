///|
/// Pure Sans-I/O state machine for a Realtime WebSocket session.
/// Handles barge-in cancellation by recording cancelled `response_id`s, flushing
/// buffered audio chunks for the interrupted turn, and dropping late deltas that
/// arrive on the wire after `cancel()`.

///|
/// Mutable state accumulated across a full-duplex voice/tool session.
pub struct Session {
  mut session_id : String
  mut active_response : String?
  mut speaking : Bool
  mut interrupted_count : Int32
  cancelled : Map[String, Bool]
  audio_chunks : Array[String]
  mut text_buf : StringBuilder
  mut transcript_buf : StringBuilder
  call_args : Map[String, StringBuilder]
  call_names : Map[String, String]
  completed_calls : Array[(String, String, String)]
}

///|
/// Start a fresh session with no active response.
pub fn Session::new() -> Session {
  {
    session_id: "",
    active_response: None,
    speaking: false,
    interrupted_count: 0,
    cancelled: Map([]),
    audio_chunks: [],
    text_buf: StringBuilder(),
    transcript_buf: StringBuilder(),
    call_args: Map([]),
    call_names: Map([]),
    completed_calls: [],
  }
}

///|
/// The server-assigned session id once `session.created` arrives.
pub fn Session::id(self : Session) -> String {
  self.session_id
}

///|
/// The currently streaming response id, if any.
pub fn Session::active_response(self : Session) -> String? {
  self.active_response
}

///|
/// Whether server VAD currently considers the user to be speaking.
pub fn Session::is_speaking(self : Session) -> Bool {
  self.speaking
}

///|
/// Number of times `cancel()` has interrupted an active response.
pub fn Session::interrupted_count(self : Session) -> Int32 {
  self.interrupted_count
}

///|
/// Audio delta payloads accumulated for the current turn.
pub fn Session::audio_chunks(self : Session) -> Array[String] {
  self.audio_chunks.copy()
}

///|
/// Text accumulated for the current turn.
pub fn Session::text(self : Session) -> String {
  self.text_buf.to_string()
}

///|
/// Audio transcript accumulated for the current turn.
pub fn Session::transcript(self : Session) -> String {
  self.transcript_buf.to_string()
}

///|
/// Completed function calls `(call_id, name, arguments)` collected so far.
pub fn Session::calls(self : Session) -> Array[(String, String, String)] {
  self.completed_calls.copy()
}

///|
/// Clear turn-scoped output buffers when starting a new response or cancelling.
fn Session::clear_turn(self : Session) -> Unit {
  self.audio_chunks.clear()
  self.text_buf = StringBuilder()
  self.transcript_buf = StringBuilder()
  self.call_args.clear()
  self.call_names.clear()
}

///|
/// Interrupt the active response immediately (user barge-in).
/// Marks the response cancelled so late frames from the server are dropped, flushes
/// buffered audio/text for that turn, and returns the cancelled `response_id` if one
/// was active.
pub fn Session::cancel(self : Session) -> String? {
  match self.active_response {
    Some(id) => {
      self.cancelled[id] = true
      self.active_response = None
      self.interrupted_count = self.interrupted_count + 1
      self.clear_turn()
      Some(id)
    }
    None => {
      self.clear_turn()
      None
    }
  }
}

///|
/// Whether a frame carrying `response_id` belongs to a cancelled response.
fn Session::is_stale(self : Session, response_id : String) -> Bool {
  response_id != "" && self.cancelled.contains(response_id)
}

///|
/// Apply a decoded server event to the session state.
/// Returns `true` if the event was accepted, or `false` if it was dropped as stale
/// output belonging to a previously cancelled response.
pub fn Session::apply(self : Session, event : ServerEvent) -> Bool {
  match event {
    SessionCreated(id~) | SessionUpdated(id~) => {
      self.session_id = id
      true
    }
    SpeechStarted(..) => {
      self.speaking = true
      true
    }
    SpeechStopped(..) => {
      self.speaking = false
      true
    }
    AudioCommitted(..) | AudioCleared | ErrorEvent(..) | Unknown(..) => true
    ResponseCreated(response_id~) => {
      if self.is_stale(response_id) {
        return false
      }
      self.clear_turn()
      self.active_response = Some(response_id)
      true
    }
    AudioDelta(response_id~, delta~, ..) => {
      if self.is_stale(response_id) {
        return false
      }
      self.audio_chunks.push(delta)
      true
    }
    AudioDone(response_id~, ..) => !self.is_stale(response_id)
    TextDelta(response_id~, delta~) => {
      if self.is_stale(response_id) {
        return false
      }
      self.text_buf.write_string(delta)
      true
    }
    TextDone(response_id~, text~) => {
      if self.is_stale(response_id) {
        return false
      }
      if self.text_buf.to_string() == "" && text != "" {
        self.text_buf.write_string(text)
      }
      true
    }
    TranscriptDelta(response_id~, delta~) => {
      if self.is_stale(response_id) {
        return false
      }
      self.transcript_buf.write_string(delta)
      true
    }
    TranscriptDone(response_id~, transcript~) => {
      if self.is_stale(response_id) {
        return false
      }
      if self.transcript_buf.to_string() == "" && transcript != "" {
        self.transcript_buf.write_string(transcript)
      }
      true
    }
    CallArgsDelta(response_id~, call_id~, name~, delta~) => {
      if self.is_stale(response_id) {
        return false
      }
      if name != "" {
        self.call_names[call_id] = name
      }
      match self.call_args.get(call_id) {
        Some(buf) => buf.write_string(delta)
        None => {
          let buf = StringBuilder()
          buf.write_string(delta)
          self.call_args[call_id] = buf
        }
      }
      true
    }
    CallArgsDone(response_id~, call_id~, name~, arguments~) => {
      if self.is_stale(response_id) {
        return false
      }
      let resolved_name = if name != "" {
        name
      } else {
        self.call_names.get(call_id).unwrap_or("")
      }
      let resolved_args = if arguments != "" {
        arguments
      } else {
        match self.call_args.get(call_id) {
          Some(buf) => buf.to_string()
          None => ""
        }
      }
      self.completed_calls.push((call_id, resolved_name, resolved_args))
      true
    }
    ResponseDone(response_id~, ..) => {
      if self.is_stale(response_id) {
        return false
      }
      if self.active_response == Some(response_id) {
        self.active_response = None
      }
      true
    }
  }
}
