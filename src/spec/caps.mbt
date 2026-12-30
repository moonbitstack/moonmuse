// ISP role capability traits alongside the core `Provider` contract.
// Pure embedding, reranking, audio, image, moderation, or batch backends can
// implement only the trait they actually support without stubbing `chat`.

///|
/// Standalone vector embedding model contract (aligns with `moonrag.Embedder`).
pub(open) trait EmbedModel {
  /// Produce one embedding vector per input string in order.
  async fn embed_batch(Self, model : String, inputs : Array[String]) -> Array[
    Array[Double],
  ] raise LlmError
}

///|
/// Standalone cross-encoder document reranking contract.
pub(open) trait RerankModel {
  /// Return `(original_index, score)` pairs sorted by descending relevance.
  async fn rerank(
    Self,
    model : String,
    query : String,
    documents : Array[String],
  ) -> Array[(Int32, Double)] raise LlmError
}

///|
/// Standalone speech synthesis and transcription contract.
pub(open) trait AudioModel {
  /// Transcribe raw audio bytes into text.
  async fn transcribe(Self, model : String, audio : Bytes, mime~ : String) -> String raise LlmError
  /// Synthesize text into audio bytes.
  async fn speech(Self, model : String, text : String, voice~ : String) -> Bytes raise LlmError
}

///|
/// Standalone image generation contract.
pub(open) trait ImageModel {
  /// Generate one or more image payloads (URL or base64) from a prompt.
  async fn generate_image(Self, model : String, prompt : String, count~ : Int32) -> Array[
    String,
  ] raise LlmError
}

///|
/// Standalone content moderation contract.
pub(open) trait Moderator {
  /// Return `true` when `text` is flagged by the moderation policy.
  async fn flagged(Self, model : String, text : String) -> Bool raise LlmError
}

///|
/// Standalone asynchronous batch job client contract.
pub(open) trait BatchClient {
  /// Submit a batch of JSONL request payloads and return the batch ID.
  async fn submit_batch(Self, lines : Array[String]) -> String raise LlmError
}

///|
/// Static capability descriptor advertising which optional role traits a
/// backend implements.
#derive(Eq, Debug)
pub(all) struct Capabilities {
  chat : Bool
  stream : Bool
  embed : Bool
  rerank : Bool
  audio : Bool
  image : Bool
  moderate : Bool
  batch : Bool
  responses : Bool
}

///|
/// Default chat+stream-only capability descriptor.
pub fn Capabilities::chat_only() -> Capabilities {
  {
    chat: true,
    stream: true,
    embed: false,
    rerank: false,
    audio: false,
    image: false,
    moderate: false,
    batch: false,
    responses: false,
  }
}
