///|
/// Transport-injected async client for full-duplex Realtime WebSocket sessions.
/// Inject any WebSocket or loopback duplex implementation satisfying `Transport` to keep
/// session tests deterministic across all four MoonBit targets.

///|
/// Full-duplex text-frame transport backing a `Client`.
pub(open) trait Transport {
  async fn send(Self, String) -> Unit raise @moonmuse.LlmError
  async fn recv(Self) -> String? raise @moonmuse.LlmError
  async fn close(Self) -> Unit
}

///|
/// Stateful client combining a `Transport` with the pure `Session` state machine.
pub struct Client {
  transport : &Transport
  session : Session
  mut seq : Int32
}

///|
/// Wrap an already-connected duplex transport into a `Client`.
pub fn Client::new(transport : &Transport) -> Client {
  { transport, session: Session::new(), seq: 0, }
}

///|
/// Access the underlying session state machine.
pub fn Client::session(self : Client) -> Session {
  self.session
}

///|
fn Client::next_id(self : Client) -> String {
  self.seq = self.seq + 1
  "evt_" + self.seq.to_string()
}

///|
/// Encode and transmit a single client event.
pub async fn Client::send_event(
  self : Client,
  event : ClientEvent,
) -> Unit raise @moonmuse.LlmError {
  self.transport.send(encode_client(event, event_id=self.next_id()))
}

///|
/// Update session parameters.
pub async fn Client::update_session(
  self : Client,
  config : SessionConfig,
) -> Unit raise @moonmuse.LlmError {
  self.send_event(SessionUpdate(config))
}

///|
/// Stream a base64-encoded audio chunk to the input buffer.
pub async fn Client::append_audio(
  self : Client,
  audio : String,
) -> Unit raise @moonmuse.LlmError {
  self.send_event(AudioAppend(audio~))
}

///|
/// Commit the buffered input audio to end the user turn.
pub async fn Client::commit_audio(
  self : Client,
) -> Unit raise @moonmuse.LlmError {
  self.send_event(AudioCommit)
}

///|
/// Clear the input audio buffer on the server.
pub async fn Client::clear_audio(
  self : Client,
) -> Unit raise @moonmuse.LlmError {
  self.send_event(AudioClear)
}

///|
/// Send a user text message item.
pub async fn Client::send_text(
  self : Client,
  text : String,
) -> Unit raise @moonmuse.LlmError {
  self.send_event(TextCreate(text~))
}

///|
/// Send the output of a completed tool call.
pub async fn Client::send_tool_result(
  self : Client,
  call_id : String,
  output : String,
) -> Unit raise @moonmuse.LlmError {
  self.send_event(ToolResult(call_id~, output~))
}

///|
/// Ask the server to start generating a new response.
pub async fn Client::create_response(
  self : Client,
  instructions? : String,
) -> Unit raise @moonmuse.LlmError {
  self.send_event(ResponseCreate(instructions~))
}

///|
/// Interrupt the active response immediately, flushing local buffers and emitting
/// `response.cancel` over the wire so the server stops sending stale audio.
pub async fn Client::cancel(self : Client) -> String? raise @moonmuse.LlmError {
  let cancelled = self.session.cancel()
  self.send_event(ResponseCancel(response_id=cancelled))
  cancelled
}

///|
/// Receive the next accepted server event, automatically skipping stale frames
/// belonging to cancelled responses. Returns `None` when the transport closes.
pub async fn Client::next_event(
  self : Client,
) -> ServerEvent? raise @moonmuse.LlmError {
  while true {
    match self.transport.recv() {
      None => return None
      Some(frame) => {
        let event = decode_server(frame)
        if self.session.apply(event) {
          return Some(event)
        }
      }
    }
  }
  None
}

///|
/// Close the underlying transport.
pub async fn Client::close(self : Client) -> Unit {
  self.transport.close()
}
