///|
/// Singleflight + LRU cache layer backed by `moonkart/concurrent::FlightCache`.
pub struct Flight {
  inner : @concurrent.FlightCache[String, @moonmuse.Reply]
}

///|
/// Create a `Flight` cache of at most `limit` replies.
pub fn Flight::new(limit~ : Int32 = 256) -> Flight {
  {
    inner: @concurrent.FlightCache::new(
      @moonkart.lru_cache(cap=limit.to_int64()),
    ),
  }
}

///|
/// Lookup `key` or invoke `load(key)` once, returning `(reply, hit)`.
pub fn Flight::get_or_load(
  self : Flight,
  key : String,
  load : (String) -> @moonmuse.Reply,
) -> (@moonmuse.Reply, Bool) {
  self.inner.get_or_load(key, load)
}

///|
/// Number of cached replies currently held.
pub fn Flight::size(self : Flight) -> Int64 {
  self.inner.size()
}

///|
pub impl Cache for Flight with fn get(self, key) {
  self.inner.get(key)
}

///|
pub impl Cache for Flight with fn put(self, key, reply) {
  self.inner.set(key, reply)
}

///|
pub extend Flight with Cache::{get, put}

///|
/// Bounded streaming chunk hub backed by `moonsync/chan::Mpmc` and `CancelToken`.
pub struct StreamHub {
  queue : @chan.Mpmc[String]
  cancel : @moonsync.CancelToken
}

///|
/// Create a `StreamHub` with optional chunk queue `capacity`.
pub fn StreamHub::new(capacity~ : Int32 = 128) -> StreamHub {
  { queue: @chan.Mpmc::new(capacity~), cancel: @moonsync.CancelToken::new(), }
}

///|
/// Push a streamed chunk without blocking. Returns `false` if cancelled, closed, or full.
pub fn StreamHub::push_chunk(self : StreamHub, chunk : String) -> Bool {
  if self.cancel.is_cancelled() {
    return false
  }
  self.queue.try_send(chunk)
}

///|
/// Drain up to `max` queued chunks in FIFO order.
pub fn StreamHub::drain_chunks(
  self : StreamHub,
  max~ : Int32 = 64,
) -> Array[String] {
  self.queue.recv_batch(max)
}

///|
/// Return the underlying `CancelToken` for downstream stream cancellation.
pub fn StreamHub::token(self : StreamHub) -> @moonsync.CancelToken {
  self.cancel
}

///|
pub impl @moonsync.Closable for StreamHub with fn close_sync(self) {
  self.cancel.cancel()
  self.queue.close()
}
