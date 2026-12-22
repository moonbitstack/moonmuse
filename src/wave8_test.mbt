///|
test "Capabilities::chat_only defaults cleanly" {
  let c = @moonmuse.Capabilities::chat_only()
  assert_true(c.chat && c.stream)
  assert_false(
    c.embed || c.rerank || c.audio || c.image || c.moderate || c.batch,
  )
}
