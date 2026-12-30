///|
/// Who may call. Implement it for a key table, or for whatever an installation already has.
pub(open) trait Keys {
  fn accepts(Self, Array[(String, String)]) -> Bool
}

///|
/// A table of bearer keys.
pub struct StaticKeys {
  keys : Map[String, String]
}

///|
/// Keys from a list, each mapped to itself.
pub fn StaticKeys::new(keys : Array[String]) -> StaticKeys {
  let map = Map([])
  for key in keys {
    map[key] = key
  }
  StaticKeys::{ keys: map, }
}

///|
/// Keys from a map of key to tenant name.
pub fn StaticKeys::of(keys : Map[String, String]) -> StaticKeys {
  StaticKeys::{ keys, }
}

///|
pub impl Keys for StaticKeys with fn accepts(self, headers) {
  let presented = credentials(headers)
  match presented {
    Some(key) => self.keys.contains(key)
    None => false
  }
}

///|
pub extend StaticKeys with Keys::{accepts}

///|
/// The credential a request presents: a bearer token, or Anthropic's own header.
pub fn credentials(headers : Array[(String, String)]) -> String? {
  let mut found = None
  for pair in headers {
    let name = pair.0.to_lower()
    if name == "x-api-key" {
      found = Some(pair.1)
    } else if name == "authorization" {
      let value = pair.1
      if value.to_lower().has_prefix("bearer ") {
        found = Some(value.exact_view(start=7).to_owned())
      } else {
        found = Some(value)
      }
    }
  }
  found
}

///|
/// Limits on what a gateway accepts.
#derive(Eq, Debug)
pub(all) struct Limits {
  /// The largest request body, in bytes.
  body : Int32
  /// The largest answer, in tokens.
  max_tokens : Int32
}

///|
/// 8 MiB of request and 4096 tokens of answer.
pub fn Limits::default() -> Limits {
  { body: 8 * 1024 * 1024, max_tokens: 4096, }
}

///|
/// The request with the gateway's token ceiling applied.
fn clamp(request : @moonmuse.Request, limits : Limits) -> @moonmuse.Request {
  match request.max_tokens {
    Some(value) =>
      if value <= limits.max_tokens {
        request
      } else {
        { ..request, max_tokens: Some(limits.max_tokens), }
      }
    None => { ..request, max_tokens: Some(limits.max_tokens), }
  }
}

///|
pub extend Limits with Eq::{not_equal, equal}

///|
pub extend Limits with Debug::{to_repr}
