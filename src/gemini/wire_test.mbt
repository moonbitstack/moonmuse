///|
test "gemini: sanitize_schema strips unsupported keywords recursively" {
  let raw : Json = {
    "$schema": "https://json-schema.org/draft/2020-12/schema",
    "$defs": { "extra": { "type": "string" } },
    "type": "object",
    "additionalProperties": false,
    "properties": {
      "nested": {
        "type": "object",
        "additionalProperties": true,
        "properties": { "name": { "type": "string" } },
      },
    },
  }
  let clean = @gemini.sanitize_schema(raw)
  guard clean is Object(root) else { fail("expected object") }
  assert_eq(root.contains("$schema"), false)
  assert_eq(root.contains("$defs"), false)
  assert_eq(root.contains("additionalProperties"), false)
  match root.get("properties") {
    Some(Object(props)) =>
      match props.get("nested") {
        Some(Object(nested)) =>
          assert_eq(nested.contains("additionalProperties"), false)
        _ => fail("expected nested object")
      }
    _ => fail("expected properties object")
  }
}
