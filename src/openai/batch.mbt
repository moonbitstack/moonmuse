///|
/// File management, asynchronous JSONL batch jobs, and fine-tuning job endpoints
/// on the OpenAI client.

///|
/// One uploaded file.
pub(all) struct FileInfo {
  id : String
  filename : String
  bytes : Int32
  purpose : String
}

///|
/// One batch job.
pub(all) struct Batch {
  id : String
  status : String
  input_file : String
  output_file : String?
  failed : Int32
  completed : Int32
  total : Int32
}

///|
/// One fine-tuning job.
pub(all) struct FineTune {
  id : String
  status : String
  model : String
  trained_tokens : Int32?
}

///|
/// The files this account has uploaded.
pub async fn Client::files(
  self : Client,
) -> Array[FileInfo] raise @moonmuse.LlmError {
  let response = self.send(@moonmuse.Call::new("GET", "/files", Json::null()))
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
    out.push(file_of(item))
  }
  out
}

///|
/// One file, by id.
pub async fn Client::file(
  self : Client,
  id : String,
) -> FileInfo raise @moonmuse.LlmError {
  let response = self.send(
    @moonmuse.Call::new("GET", "/files/" + id, Json::null()),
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
/// Delete a file.
pub async fn Client::delete_file(
  self : Client,
  id : String,
) -> Bool raise @moonmuse.LlmError {
  let response = self.send(
    @moonmuse.Call::new("DELETE", "/files/" + id, Json::null()),
  )
  if response.status >= 400 {
    raise @moonmuse.LlmError::Status(
      code=response.status,
      body=response.body,
      retry_after=response.retry_after(),
    )
  }
  @moonjson.get_bool(response.json(), "deleted").unwrap_or(false)
}

///|
/// Download the raw content of an uploaded or batch output file.
pub async fn Client::file_content(
  self : Client,
  id : String,
) -> String raise @moonmuse.LlmError {
  let response = self.send(
    @moonmuse.Call::new("GET", "/files/" + id + "/content", Json::null()),
  )
  if response.status >= 400 {
    raise @moonmuse.LlmError::Status(
      code=response.status,
      body=response.body,
      retry_after=response.retry_after(),
    )
  }
  response.body
}

///|
/// The batch jobs this account has run.
pub async fn Client::batches(
  self : Client,
) -> Array[Batch] raise @moonmuse.LlmError {
  let response = self.send(@moonmuse.Call::new("GET", "/batches", Json::null()))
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
    out.push(batch_of(item))
  }
  out
}

///|
/// One batch job, by id.
pub async fn Client::batch(
  self : Client,
  id : String,
) -> Batch raise @moonmuse.LlmError {
  let response = self.send(
    @moonmuse.Call::new("GET", "/batches/" + id, Json::null()),
  )
  if response.status >= 400 {
    raise @moonmuse.LlmError::Status(
      code=response.status,
      body=response.body,
      retry_after=response.retry_after(),
    )
  }
  batch_of(response.json())
}

///|
/// Start a batch job over an uploaded file.
pub async fn Client::start_batch(
  self : Client,
  input_file : String,
  endpoint~ : String = "/v1/chat/completions",
  window~ : String = "24h",
) -> Batch raise @moonmuse.LlmError {
  let body = object_json([
    ("input_file_id", Json::string(input_file)),
    ("endpoint", Json::string(endpoint)),
    ("completion_window", Json::string(window)),
  ])
  let response = self.send(@moonmuse.Call::new("POST", "/batches", body))
  if response.status >= 400 {
    raise @moonmuse.LlmError::Status(
      code=response.status,
      body=response.body,
      retry_after=response.retry_after(),
    )
  }
  batch_of(response.json())
}

///|
/// Cancel an in-flight batch job.
pub async fn Client::cancel_batch(
  self : Client,
  id : String,
) -> Batch raise @moonmuse.LlmError {
  let response = self.send(
    @moonmuse.Call::new(
      "POST",
      "/batches/" + id + "/cancel",
      Json::empty_object(),
    ),
  )
  if response.status >= 400 {
    raise @moonmuse.LlmError::Status(
      code=response.status,
      body=response.body,
      retry_after=response.retry_after(),
    )
  }
  batch_of(response.json())
}

///|
/// The fine-tuning jobs this account has run.
pub async fn Client::fine_tunes(
  self : Client,
) -> Array[FineTune] raise @moonmuse.LlmError {
  let response = self.send(
    @moonmuse.Call::new("GET", "/fine_tuning/jobs", Json::null()),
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
    out.push(fine_tune_of(item))
  }
  out
}

///|
/// One fine-tuning job, by id.
pub async fn Client::fine_tune(
  self : Client,
  id : String,
) -> FineTune raise @moonmuse.LlmError {
  let response = self.send(
    @moonmuse.Call::new("GET", "/fine_tuning/jobs/" + id, Json::null()),
  )
  if response.status >= 400 {
    raise @moonmuse.LlmError::Status(
      code=response.status,
      body=response.body,
      retry_after=response.retry_after(),
    )
  }
  fine_tune_of(response.json())
}

///|
/// A file body.
fn file_of(item : Json) -> FileInfo {
  {
    id: @moonjson.get_str_or(item, "id", ""),
    filename: @moonjson.get_str_or(item, "filename", ""),
    bytes: @moonjson.get_int(item, "bytes").unwrap_or(0),
    purpose: @moonjson.get_str_or(item, "purpose", ""),
  }
}

///|
/// A batch body.
fn batch_of(item : Json) -> Batch {
  let counts = @moonjson.field(item, "request_counts").unwrap_or(Json::null())
  {
    id: @moonjson.get_str_or(item, "id", ""),
    status: @moonjson.get_str_or(item, "status", ""),
    input_file: @moonjson.get_str_or(item, "input_file_id", ""),
    output_file: @moonjson.get_string(item, "output_file_id"),
    failed: @moonjson.get_int(counts, "failed").unwrap_or(0),
    completed: @moonjson.get_int(counts, "completed").unwrap_or(0),
    total: @moonjson.get_int(counts, "total").unwrap_or(0),
  }
}

///|
/// A fine-tuning job body.
fn fine_tune_of(item : Json) -> FineTune {
  {
    id: @moonjson.get_str_or(item, "id", ""),
    status: @moonjson.get_str_or(item, "status", ""),
    model: @moonjson.get_str_or(item, "model", ""),
    trained_tokens: @moonjson.get_int(item, "trained_tokens"),
  }
}
