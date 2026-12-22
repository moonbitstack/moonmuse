///|
test "ResponsesRequest encodes and decode_responses_reply extracts text" {
  let req = @openai.ResponsesRequest::new(
    "gpt-5",
    "hello",
    previous_response_id="resp_1",
    max_output_tokens=128,
  )
  let j = req.to_wire_json()
  guard j is Object(m) else { fail("expected object") }
  assert_eq(m.get("model"), Some(Json::string("gpt-5")))
  assert_eq(m.get("previous_response_id"), Some(Json::string("resp_1")))
  let reply_json : Json = {
    "id": "resp_2",
    "model": "gpt-5",
    "output_text": "world",
  }
  let parsed = @openai.decode_responses_reply(reply_json)
  assert_true(
    parsed == Some({ id: "resp_2", model: "gpt-5", output_text: "world", }),
  )
}
