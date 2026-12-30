///|
/// A client for Anthropic's Messages API. Two headers carry the protocol: `x-api-key` for
/// the credential and `anthropic-version` for the shape of the messages.

///|
/// A connection to the Messages API.
pub struct Client {
  base : String
  key : String?
  version : String
  headers : Array[(String, String)]
  timeout : Int32
}

///|
/// A client for `base`, authenticating with `api_key`. `version` is the API version the
/// endpoint expects; the default is the one this dialect implements.
pub fn Client::new(
  api_key? : String,
  base~ : String = "https://api.anthropic.com/v1",
  version~ : String = version,
  headers~ : Array[(String, String)] = [],
  timeout~ : Int32 = 60_000,
) -> Client {
  { base, key: api_key, version, headers, timeout, }
}

///|
/// The headers every call carries.
fn Client::auth(self : Client) -> Array[(String, String)] {
  let headers = [
    ("user-agent", "moonmuse"),
    ("anthropic-version", self.version),
  ]
  match self.key {
    Some(key) => headers.push(("x-api-key", key))
    None => ()
  }
  [..headers, ..self.headers]
}

///|
/// Send one call.
async fn Client::send(
  self : Client,
  call : @moonmuse.Call,
) -> @transport.Response raise @moonmuse.LlmError {
  @transport.send(
    call,
    base=self.base,
    headers=self.auth(),
    timeout=self.timeout,
  )
}

///|
pub impl @moonmuse.Provider for Client with fn chat(self, request) {
  let response = self.send(message_call(request))
  if response.status >= 400 {
    raise @moonmuse.LlmError::Status(
      code=response.status,
      body=response.body,
      retry_after=response.retry_after(),
    )
  }
  let body = response.json()
  message_reply(response.status, body)
}

///|
/// A streamed answer, forwarded as the endpoint produces it.
pub impl @moonmuse.Provider for Client with fn stream(self, request, on_delta) {
  let answer = @transport.open(
    message_call(request).streaming(),
    base=self.base,
    headers=self.auth(),
    timeout=self.timeout,
  )
  answer.ensure_success()
  @transport.stream_reply(dialect, answer, on_delta~)
}

///|
/// The Messages API has no embeddings endpoint.
pub impl @moonmuse.Provider for Client with fn embed(self, _model, _inputs) {
  let _ = self
  raise @moonmuse.LlmError::Unsupported("Anthropic serves no embeddings")
}

///|
pub impl @moonmuse.Provider for Client with fn models(self) {
  let response = self.send(@moonmuse.Call::new("GET", "/models", Json::null()))
  if response.status >= 400 {
    raise @moonmuse.LlmError::Status(
      code=response.status,
      body=response.body,
      retry_after=response.retry_after(),
    )
  }
  let body = response.json()
  let out = []
  for item in @moonjson.get_array(body, "data").unwrap_or([]) {
    out.push(
      @moonmuse.ModelInfo::new(@moonjson.get_str_or(item, "id", ""), capabilities=[
        @moonmuse.Capability::Chat,
        @moonmuse.Capability::Tools,
      ]),
    )
  }
  out
}

///|
/// Count the tokens a request would cost, without asking the model to answer it.
pub async fn Client::count_tokens(
  self : Client,
  request : @moonmuse.Request,
) -> Int32 raise @moonmuse.LlmError {
  let call = message_call(request)
  let count = { ..call, path: "/messages/count_tokens", }
  let response = self.send(count)
  if response.status >= 400 {
    raise @moonmuse.LlmError::Status(
      code=response.status,
      body=response.body,
      retry_after=response.retry_after(),
    )
  }
  let body = response.json()
  @moonjson.get_int(body, "input_tokens").unwrap_or(0)
}

///|
pub extend Client with @moonmuse.Provider::{chat, stream, embed, models}
