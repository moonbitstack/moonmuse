///|
priv struct CountingEmbed {
  mut calls : Int32
  mut max_seen : Int32
}

///|
impl @moonmuse.EmbedModel for CountingEmbed with fn embed_batch(
  self,
  _model,
  inputs,
) {
  self.calls = self.calls + 1
  if inputs.length() > self.max_seen {
    self.max_seen = inputs.length()
  }
  inputs.map(s => [s.length().to_double()])
}

///|
async test "layers: Batcher splits inputs by max_batch and preserves order" {
  let inner = CountingEmbed::{ calls: 0, max_seen: 0, }
  let batcher = @layers.batched_embed(inner, max_batch=2)
  let inputs = ["a", "bb", "ccc", "dddd", "eeeee"]
  let vectors = batcher.embed_batch("embed-test", inputs)
  assert_eq(inner.calls, 3)
  assert_eq(inner.max_seen, 2)
  assert_eq(vectors.length(), 5)
  assert_eq(vectors[0], [1.0])
  assert_eq(vectors[1], [2.0])
  assert_eq(vectors[2], [3.0])
  assert_eq(vectors[3], [4.0])
  assert_eq(vectors[4], [5.0])
}
