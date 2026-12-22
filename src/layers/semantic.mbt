// Semantic similarity cache for prompt/reply reuse across paraphrases.

///|
/// Cached embedding entry pairing its vector representation with the stored reply.
pub struct SemanticEntry[V] {
  vector : Array[Double]
  value : V
}

///|
/// In-memory cosine-similarity cache returning the closest cached value when
/// similarity meets or exceeds `threshold`.
pub struct SemanticCache[V] {
  entries : Array[SemanticEntry[V]]
  threshold : Double
  mut hits : Int32
  mut misses : Int32
}

///|
/// Create an empty [`SemanticCache`] with cosine similarity cutoff `threshold`.
pub fn[V] SemanticCache::new(threshold~ : Double = 0.92) -> SemanticCache[V] {
  { entries: [], threshold, hits: 0, misses: 0, }
}

///|
/// Total cache hits recorded.
pub fn[V] SemanticCache::hits(self : SemanticCache[V]) -> Int32 {
  self.hits
}

///|
/// Total cache misses recorded.
pub fn[V] SemanticCache::misses(self : SemanticCache[V]) -> Int32 {
  self.misses
}

///|
/// Store `value` under embedding `vector`.
pub fn[V] SemanticCache::put(
  self : SemanticCache[V],
  vector : Array[Double],
  value : V,
) -> Unit {
  self.entries.push({ vector, value, })
}

///|
/// Lookup the best matching cached value whose cosine similarity to `query`
/// is at least `threshold`.
pub fn[V] SemanticCache::lookup(
  self : SemanticCache[V],
  query : ArrayView[Double],
) -> V? {
  let mut best_sim = -2.0
  let mut best : V? = None
  for entry in self.entries {
    let sim = sem_cosine(query, entry.vector)
    if sim >= self.threshold && sim > best_sim {
      best_sim = sim
      best = Some(entry.value)
    }
  }
  match best {
    Some(_) => self.hits = self.hits + 1
    None => self.misses = self.misses + 1
  }
  best
}

///|
fn sem_cosine(a : ArrayView[Double], b : ArrayView[Double]) -> Double {
  let m = if a.length() < b.length() { a.length() } else { b.length() }
  if m == 0 {
    return 0.0
  }
  let mut dot = 0.0
  let mut na = 0.0
  let mut nb = 0.0
  for i = 0; i < m; i = i + 1 {
    dot = dot + a[i] * b[i]
    na = na + a[i] * a[i]
    nb = nb + b[i] * b[i]
  }
  let denom = (na * nb).sqrt()
  if denom == 0.0 {
    0.0
  } else {
    dot / denom
  }
}
