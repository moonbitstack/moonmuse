///|
test "Flight coalesces loads and StreamHub orders chunks with CancelToken" {
  let fl = @layers.Flight::new(limit=16)
  let mut loads = 0
  let mk_reply = (text : String) => {
    loads += 1
    @moonmuse.Reply::new(@moonmuse.Message::assistant(text))
  }
  let (r1, hit1) = fl.get_or_load("k1", _ => mk_reply("hello"))
  assert_false(hit1)
  assert_eq(r1.text(), "hello")
  let (r2, hit2) = fl.get_or_load("k1", _ => mk_reply("should-not-run"))
  assert_true(hit2)
  assert_eq(r2.text(), "hello")
  assert_eq(loads, 1)
  assert_eq(fl.size(), 1L)
  fl.put("k2", mk_reply("world"))
  assert_eq(fl.get("k2").map(r => r.text()), Some("world"))

  let hub = @layers.StreamHub::new(capacity=2)
  assert_true(hub.push_chunk("c1"))
  assert_true(hub.push_chunk("c2"))
  assert_false(hub.push_chunk("c3"))
  assert_eq(hub.drain_chunks(max=4), ["c1", "c2"])
  let child = hub.token().child()
  @moonsync.Closable::close_sync(hub)
  assert_true(child.is_cancelled())
  assert_false(hub.push_chunk("after-close"))
}
