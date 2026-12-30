///|
/// Micro-batching wrapper for embedding models: splits large batches into slices of at
/// most `max_batch` items, calls the underlying `EmbedModel` once per slice, and
/// stitches the resulting vectors back in exact input order.

///|
/// An `EmbedModel` wrapper that enforces a maximum batch size per upstream call.
pub struct Batcher {
  inner : &@moonmuse.EmbedModel
  max_batch : Int32
}

///|
/// Wrap `inner` so each upstream `embed_batch` call carries at most `max_batch` inputs.
pub fn Batcher::new(
  inner : &@moonmuse.EmbedModel,
  max_batch~ : Int32 = 64,
) -> Batcher {
  let cap = if max_batch > 0 { max_batch } else { 1 }
  { inner, max_batch: cap, }
}

///|
pub impl @moonmuse.EmbedModel for Batcher with fn embed_batch(
  self,
  model,
  inputs,
) {
  if inputs.is_empty() {
    return []
  }
  let out : Array[Array[Double]] = []
  let mut offset = 0
  while offset < inputs.length() {
    let remaining = inputs.length() - offset
    let take = if remaining < self.max_batch {
      remaining
    } else {
      self.max_batch
    }
    let slice : Array[String] = []
    for i = 0; i < take; i = i + 1 {
      slice.push(inputs[offset + i])
    }
    let vectors = self.inner.embed_batch(model, slice)
    let checked = @moonmuse.check_vectors(slice, vectors)
    for vec in checked {
      out.push(vec)
    }
    offset = offset + take
  }
  @moonmuse.check_vectors(inputs, out)
}

///|
pub extend Batcher with @moonmuse.EmbedModel::{embed_batch}

///|
/// Construct a micro-batching `EmbedModel` with the given per-request batch cap.
pub fn batched_embed(
  inner : &@moonmuse.EmbedModel,
  max_batch~ : Int32 = 64,
) -> Batcher {
  Batcher::new(inner, max_batch~)
}
