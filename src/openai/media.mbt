///|
/// Moderation, image generation, speech synthesis, transcription, and file upload
/// endpoints beside chat on the OpenAI client.

///|
/// What a moderation call found.
pub(all) struct Moderation {
  /// Whether any category was flagged.
  flagged : Bool
  /// The categories that were flagged, with their scores.
  flagged_categories : Map[String, Double]
}

///|
/// One generated image: a URL, or base64 when the endpoint was asked for it.
pub(all) struct Image {
  url : String?
  base64 : String?
  revised_prompt : String?
}

///|
/// Check text against the moderation model. A result with nothing flagged still carries the
/// scores of the categories that were checked.
pub async fn Client::moderate(
  self : Client,
  model : String,
  inputs : Array[String],
) -> Moderation raise @moonmuse.LlmError {
  let body = object_json([
    ("model", Json::string(model)),
    ("input", strings_json(inputs)),
  ])
  let response = self.send(@moonmuse.Call::new("POST", "/moderations", body))
  if response.status >= 400 {
    raise @moonmuse.LlmError::Status(
      code=response.status,
      body=response.body,
      retry_after=response.retry_after(),
    )
  }
  let payload = response.json()
  let flagged = Map([])
  let mut any = false
  for result in @moonjson.get_array(payload, "results").unwrap_or([]) {
    if @moonjson.get_bool(result, "flagged").unwrap_or(false) {
      any = true
    }
    match @moonjson.get_object(result, "category_scores") {
      Some(scores) =>
        for name, value in scores {
          match @moonjson.as_double(value) {
            Some(score) => flagged[name] = score
            None => ()
          }
        }
      None => ()
    }
  }
  { flagged: any, flagged_categories: flagged, }
}

///|
/// Generate images from a prompt.
pub async fn Client::images(
  self : Client,
  prompt : String,
  model~ : String = "gpt-image-1",
  size~ : String = "1024x1024",
  count~ : Int32 = 1,
) -> Array[Image] raise @moonmuse.LlmError {
  let body = object_json([
    ("model", Json::string(model)),
    ("prompt", Json::string(prompt)),
    ("size", Json::string(size)),
    ("n", Json::number(count.to_double())),
  ])
  let response = self.send(
    @moonmuse.Call::new("POST", "/images/generations", body),
  )
  if response.status >= 400 {
    raise @moonmuse.LlmError::Status(
      code=response.status,
      body=response.body,
      retry_after=response.retry_after(),
    )
  }
  let payload = response.json()
  let out = []
  for item in @moonjson.get_array(payload, "data").unwrap_or([]) {
    out.push(Image::{
      url: @moonjson.get_string(item, "url"),
      base64: @moonjson.get_string(item, "b64_json"),
      revised_prompt: @moonjson.get_string(item, "revised_prompt"),
    })
  }
  out
}

///|
/// Synthesise speech. The answer is audio bytes, not JSON, so it comes back as bytes.
pub async fn Client::speech(
  self : Client,
  text : String,
  model~ : String = "gpt-4o-mini-tts",
  voice~ : String = "alloy",
  format~ : String = "mp3",
) -> Bytes raise @moonmuse.LlmError {
  let body = object_json([
    ("model", Json::string(model)),
    ("input", Json::string(text)),
    ("voice", Json::string(voice)),
    ("response_format", Json::string(format)),
  ])
  let response = self.send(@moonmuse.Call::new("POST", "/audio/speech", body))
  if response.status >= 400 {
    raise @moonmuse.LlmError::Status(
      code=response.status,
      body=response.body,
      retry_after=response.retry_after(),
    )
  }
  response.raw
}

///|
/// Transcribe an audio file. The file travels as a form, which is the only shape this endpoint
/// accepts; `language` narrows the decoder when the audio is known.
pub async fn Client::transcribe(
  self : Client,
  audio : Bytes,
  filename~ : String = "audio.mp3",
  model~ : String = "whisper-1",
  language? : String,
) -> String raise @moonmuse.LlmError {
  let fields = [("model", model)]
  match language {
    Some(code) => fields.push(("language", code))
    None => ()
  }
  let body = @transport.form(
    fields,
    file=(filename, audio_type(filename), audio),
  )
  let response = @transport.send_form(
    body,
    base=self.base,
    path="/audio/transcriptions",
    headers=self.auth(),
    timeout=self.timeout,
  )
  if response.status >= 400 {
    raise @moonmuse.LlmError::Status(
      code=response.status,
      body=response.body,
      retry_after=response.retry_after(),
    )
  }
  @moonjson.get_str_or(response.json(), "text", "")
}

///|
/// Upload a file for a batch or a fine-tuning job.
pub async fn Client::upload_file(
  self : Client,
  data : Bytes,
  filename~ : String,
  purpose~ : String = "batch",
) -> FileInfo raise @moonmuse.LlmError {
  let body = @transport.form(
    [("purpose", purpose)],
    file=(filename, audio_type(filename), data),
  )
  let response = @transport.send_form(
    body,
    base=self.base,
    path="/files",
    headers=self.auth(),
    timeout=self.timeout,
  )
  if response.status >= 400 {
    raise @moonmuse.LlmError::Status(
      code=response.status,
      body=response.body,
      retry_after=response.retry_after(),
    )
  }
  file_of(response.json())
}

///|
/// A media type from a file name, for the part of a form that carries it. Only the types these
/// endpoints accept are named; anything else is `application/octet-stream`, which a server will
/// sniff or refuse rather than misread.
fn audio_type(filename : String) -> String {
  let lower = filename.to_lower()
  if lower.has_suffix(".mp3") {
    "audio/mpeg"
  } else if lower.has_suffix(".wav") {
    "audio/wav"
  } else if lower.has_suffix(".m4a") {
    "audio/mp4"
  } else if lower.has_suffix(".webm") {
    "audio/webm"
  } else if lower.has_suffix(".flac") {
    "audio/flac"
  } else if lower.has_suffix(".jsonl") {
    "application/jsonl"
  } else {
    "application/octet-stream"
  }
}
