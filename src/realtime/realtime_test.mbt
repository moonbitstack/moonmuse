///|
/// Tests for Realtime WebSocket framing, session state, barge-in cancellation, and
/// transport-injected client flow.

///|
priv struct StubTransport {
  sent : Array[String]
  inbox : Array[String]
  mut cursor : Int32
  mut closed : Bool
}

///|
impl @realtime.Transport for StubTransport with fn send(self, frame) {
  self.sent.push(frame)
}

///|
impl @realtime.Transport for StubTransport with fn recv(self) {
  if self.cursor >= self.inbox.length() {
    None
  } else {
    let frame = self.inbox[self.cursor]
    self.cursor = self.cursor + 1
    Some(frame)
  }
}

///|
impl @realtime.Transport for StubTransport with fn close(self) {
  self.closed = true
}

///|
test "realtime: encode session update and audio events" {
  let cfg = @realtime.SessionConfig::new(
    model="gpt-4o-realtime-preview",
    voice="verse",
    instructions="Be concise.",
    temperature=0.7,
  )
  let frame = @realtime.encode_client(
    @realtime.SessionUpdate(cfg),
    event_id="evt_1",
  )
  let json = @json.loads(frame, flavor=@moonjson.strict) catch {
    _ => abort("invalid JSON")
  }
  assert_eq(@moonmuse.json_string(json, "type"), Some("session.update"))
  assert_eq(@moonmuse.json_string(json, "event_id"), Some("evt_1"))
  let session = @moonmuse.json_field(json, "session").unwrap_or(Json::null())
  assert_eq(@moonmuse.json_string(session, "voice"), Some("verse"))
  assert_eq(@moonmuse.json_string(session, "input_audio_format"), Some("pcm16"))

  let append = @realtime.encode_client(@realtime.AudioAppend(audio="AQID"))
  let append_json = @json.loads(append, flavor=@moonjson.strict) catch {
    _ => abort("invalid JSON")
  }
  assert_eq(
    @moonmuse.json_string(append_json, "type"),
    Some("input_audio_buffer.append"),
  )
  assert_eq(@moonmuse.json_string(append_json, "audio"), Some("AQID"))
}

///|
test "realtime: decode server events and project deltas" {
  let ev = @realtime.decode_server(
    "{\"type\":\"response.audio_transcript.delta\",\"response_id\":\"r1\",\"delta\":\"hi \"}",
  )
  assert_eq(ev, @realtime.TranscriptDelta(response_id="r1", delta="hi "))
  assert_eq(ev.to_delta(), Some(@moonmuse.Delta::Text("hi ")))

  let err = @realtime.decode_server(
    "{\"type\":\"error\",\"error\":{\"code\":\"rate_limit\",\"message\":\"slow down\"}}",
  )
  assert_eq(err, @realtime.ErrorEvent(code="rate_limit", message="slow down"))
}

///|
test "realtime: barge-in cancel flushes old audio and drops stale deltas" {
  let session = @realtime.Session::new()
  assert_eq(session.apply(@realtime.SessionCreated(id="sess_1")), true)
  assert_eq(session.id(), "sess_1")
  assert_eq(session.apply(@realtime.ResponseCreated(response_id="r1")), true)
  assert_eq(session.active_response(), Some("r1"))
  assert_eq(
    session.apply(
      @realtime.AudioDelta(response_id="r1", item_id="i1", delta="chunkA"),
    ),
    true,
  )
  assert_eq(session.audio_chunks(), ["chunkA"])

  // User interrupts mid-stream.
  assert_eq(session.cancel(), Some("r1"))
  assert_eq(session.interrupted_count(), 1)
  assert_eq(session.active_response(), None)
  assert_eq(session.audio_chunks(), [])

  // Late audio delta from the cancelled response must be dropped.
  assert_eq(
    session.apply(
      @realtime.AudioDelta(response_id="r1", item_id="i1", delta="stale"),
    ),
    false,
  )
  assert_eq(session.audio_chunks(), [])

  // New turn starts cleanly.
  assert_eq(session.apply(@realtime.ResponseCreated(response_id="r2")), true)
  assert_eq(
    session.apply(
      @realtime.AudioDelta(response_id="r2", item_id="i2", delta="fresh"),
    ),
    true,
  )
  assert_eq(session.audio_chunks(), ["fresh"])
}

///|
test "realtime: function call arguments accumulate and complete" {
  let session = @realtime.Session::new()
  let _ = session.apply(@realtime.ResponseCreated(response_id="r1"))
  let _ = session.apply(
    @realtime.CallArgsDelta(
      response_id="r1",
      call_id="c1",
      name="get_weather",
      delta="{\"city\":",
    ),
  )
  let _ = session.apply(
    @realtime.CallArgsDelta(
      response_id="r1",
      call_id="c1",
      name="",
      delta="\"Paris\"}",
    ),
  )
  let _ = session.apply(
    @realtime.CallArgsDone(
      response_id="r1",
      call_id="c1",
      name="",
      arguments="",
    ),
  )
  assert_eq(session.calls(), [("c1", "get_weather", "{\"city\":\"Paris\"}")])
}

///|
async test "realtime: client skips stale frames after cancel and closes cleanly" {
  let stub : StubTransport = {
    sent: [],
    inbox: [
      "{\"type\":\"response.created\",\"response\":{\"id\":\"r1\"}}", "{\"type\":\"response.audio.delta\",\"response_id\":\"r1\",\"item_id\":\"i1\",\"delta\":\"old1\"}",
      "{\"type\":\"response.audio.delta\",\"response_id\":\"r1\",\"item_id\":\"i1\",\"delta\":\"old2\"}",
      "{\"type\":\"response.created\",\"response\":{\"id\":\"r2\"}}", "{\"type\":\"response.audio.delta\",\"response_id\":\"r2\",\"item_id\":\"i2\",\"delta\":\"new1\"}",
    ],
    cursor: 0,
    closed: false,
  }
  let client = @realtime.Client::new(stub)
  client.append_audio("AAAA")
  client.commit_audio()
  assert_eq(
    client.next_event(),
    Some(@realtime.ResponseCreated(response_id="r1")),
  )
  assert_eq(
    client.next_event(),
    Some(@realtime.AudioDelta(response_id="r1", item_id="i1", delta="old1")),
  )
  assert_eq(client.cancel(), Some("r1"))
  // old2 belongs to cancelled r1 and must be skipped automatically.
  assert_eq(
    client.next_event(),
    Some(@realtime.ResponseCreated(response_id="r2")),
  )
  assert_eq(
    client.next_event(),
    Some(@realtime.AudioDelta(response_id="r2", item_id="i2", delta="new1")),
  )
  assert_eq(client.next_event(), None)
  client.close()
  assert_eq(stub.closed, true)
  assert_eq(stub.sent.length(), 3)
  assert_eq(stub.sent[2].contains("response.cancel"), true)
}
