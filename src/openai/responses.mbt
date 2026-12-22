// OpenAI `/v1/responses` stateful response wire codec helpers.

///|
/// Request payload for OpenAI's stateful `/v1/responses` endpoint.
#derive(Eq)
pub(all) struct ResponsesRequest {
  model : String
  input : String
  previous_response_id : String?
  instructions : String?
  max_output_tokens : Int32?
  stream : Bool
}

///|
/// Create a minimal `/v1/responses` request.
pub fn ResponsesRequest::new(
  model : String,
  input : String,
  previous_response_id? : String,
  instructions? : String,
  max_output_tokens? : Int32,
  stream~ : Bool = false,
) -> ResponsesRequest {
  {
    model,
    input,
    previous_response_id,
    instructions,
    max_output_tokens,
    stream,
  }
}

///|
/// Encode a [`ResponsesRequest`] to OpenAI wire JSON.
pub fn ResponsesRequest::to_wire_json(self : ResponsesRequest) -> Json {
  let obj : Map[String, Json] = {
    "model": Json::string(self.model),
    "input": Json::string(self.input),
    "stream": Json::boolean(self.stream),
  }
  match self.previous_response_id {
    Some(id) => obj["previous_response_id"] = Json::string(id)
    None => ()
  }
  match self.instructions {
    Some(ins) => obj["instructions"] = Json::string(ins)
    None => ()
  }
  match self.max_output_tokens {
    Some(n) => obj["max_output_tokens"] = Json::number(n.to_double())
    None => ()
  }
  Json::object(obj)
}

///|
/// Parsed reply summary from an OpenAI `/v1/responses` JSON payload.
#derive(Eq)
pub(all) struct ResponsesReply {
  id : String
  model : String
  output_text : String
}

///|
/// Decode a `/v1/responses` JSON response body into a [`ResponsesReply`].
pub fn decode_responses_reply(json : Json) -> ResponsesReply? {
  guard json is Object(root) else { return None }
  let id = match root.get("id") {
    Some(String(s)) => s
    _ => ""
  }
  let model = match root.get("model") {
    Some(String(s)) => s
    _ => ""
  }
  let out = StringBuilder()
  match root.get("output_text") {
    Some(String(s)) => out.write_string(s)
    _ =>
      match root.get("output") {
        Some(Array(items)) =>
          for item in items {
            if item is Object(im) && im.get("content") is Some(Array(parts)) {
              for part in parts {
                if part is Object(pm) && pm.get("text") is Some(String(t)) {
                  out.write_string(t)
                }
              }
            }
          }
        _ => ()
      }
  }
  Some({ id, model, output_text: out.to_string(), })
}
