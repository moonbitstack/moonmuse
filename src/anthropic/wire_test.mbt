///|
test "anthropic: with_cache_control attaches ephemeral marker and optional ttl" {
  let base : Json = { "type": "text", "text": "system prompt" }
  let marked = @anthropic.with_cache_control(base, ttl="1h")
  guard marked is Object(fields) else { fail("expected object") }
  match fields.get("cache_control") {
    Some(Object(cc)) => {
      assert_eq(cc.get("type"), Some(Json::string("ephemeral")))
      assert_eq(cc.get("ttl"), Some(Json::string("1h")))
    }
    _ => fail("expected cache_control object")
  }
}
