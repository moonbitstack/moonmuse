///|
/// The server half of the Gemini format: generateContent, its streaming twin, embedContent,
/// and the model list. The model name is read out of the path, which is where Gemini puts
/// it.

///|
/// The model named in a Gemini path, with the `/models/` prefix and the method suffix
/// removed.
pub fn model_of(path : String) -> String {
  let start = match path.find("/models/") {
    Some(at) => at + 8
    None => return ""
  }
  let rest = path.exact_view(start~).to_owned()
  match rest.find(":") {
    Some(at) => rest.exact_view(start=0, end=at).to_owned()
    None => rest
  }
}

///|
/// The model list as Gemini's API returns it.
pub fn models_answer(models : Array[@moonmuse.ModelInfo]) -> Json {
  let data = []
  for model in models {
    data.push(
      object_json([
        ("name", Json::string("models/" + model.id)),
        ("displayName", Json::string(model.id)),
        ("description", Json::string("")),
        (
          "supportedGenerationMethods",
          strings_json(["generateContent", "embedContent"]),
        ),
      ]),
    )
  }
  object_json([("models", Json::array(data))])
}

///|
/// The embeddings body for one input, in Gemini's shape.
pub fn embed_answer(_model : String, vectors : Array[Array[Double]]) -> Json {
  let data = []
  for vector in vectors {
    data.push(object_json([("values", numbers_json(vector))]))
  }
  object_json([("embeddings", Json::array(data))])
}

///|
pub impl @moonmuse.Dialect for Wire with fn name(_self) {
  "gemini"
}

///|
pub impl @moonmuse.Dialect for Wire with fn request(_self, request) {
  generate_call(request)
}

///|
pub impl @moonmuse.Dialect for Wire with fn reply(_self, status, body) {
  generate_reply(status, body)
}

///|
pub impl @moonmuse.Dialect for Wire with fn delta(_self, frame, turn) {
  stream_delta(frame, turn)
}

///|
pub impl @moonmuse.Dialect for Wire with fn routes(_self) {
  [
    @moonmuse.Route::new(
      @moonmuse.RouteKind::Embed,
      "POST",
      "/v1beta/models/*:embedContent",
    ),
    @moonmuse.Route::new(
      @moonmuse.RouteKind::Embed,
      "POST",
      "/v1beta/models/*:batchEmbedContents",
    ),
    @moonmuse.Route::new(
      @moonmuse.RouteKind::Chat,
      "POST",
      "/v1beta/models/*:generateContent",
    ),
    @moonmuse.Route::new(
      @moonmuse.RouteKind::Chat,
      "POST",
      "/v1beta/models/*:streamGenerateContent",
    ),
    @moonmuse.Route::new(@moonmuse.RouteKind::Models, "GET", "/v1beta/models"),
  ]
}

///|
pub impl @moonmuse.Dialect for Wire with fn parse(_self, route, body) {
  match route.kind {
    @moonmuse.RouteKind::Chat =>
      @moonmuse.Asked::Chat(generate_parse(body, model_of(route.path)))
    @moonmuse.RouteKind::Embed => {
      let model = model_of(route.path)
      // `batchEmbedContents` wraps each input in its own request; `embedContent` is one.
      // The first is an array at `requests`, not an object, so the test is on what the
      // array holds rather than on the field's own kind.
      let requests = @moonjson.get_array(body, "requests").unwrap_or([])
      let inputs = if requests.is_empty() {
        [part_text(body)]
      } else {
        requests.map(request => part_text(request))
      }
      @moonmuse.Asked::Embed(model~, inputs~)
    }
    @moonmuse.RouteKind::Models => @moonmuse.Asked::Models
    _ =>
      raise @moonmuse.LlmError::Unsupported(
        "the Gemini format has no " + route.path + " endpoint",
      )
  }
}

///|
/// The text of one embedContent request.
fn part_text(body : Json) -> String {
  match @moonjson.get_object(body, "content") {
    Some(fields) =>
      @moonjson.get_array(Json::object(fields), "parts")
      .unwrap_or([])
      .filter_map(part => @moonjson.get_string(part, "text"))
      .join("")
    None => ""
  }
}

///|
pub impl @moonmuse.Dialect for Wire with fn answer(_self, reply) {
  generate_answer(reply)
}

///|
pub impl @moonmuse.Dialect for Wire with fn answer_embed(_self, model, vectors) {
  embed_answer(model, vectors)
}

///|
pub impl @moonmuse.Dialect for Wire with fn answer_count(_self, count) {
  object_json([("input_tokens", Json::number(count.to_double()))])
}

///|
pub impl @moonmuse.Dialect for Wire with fn answer_models(_self, models) {
  models_answer(models)
}

///|
pub impl @moonmuse.Dialect for Wire with fn answer_at(_self, _kind, reply) {
  generate_answer(reply)
}

///|
pub impl @moonmuse.Dialect for Wire with fn frame(_self, delta, turn) {
  stream_frame(delta, turn)
}

///|
pub impl @moonmuse.Dialect for Wire with fn error(_self, error) {
  error_json(error)
}

///|
pub extend Wire with @moonmuse.Dialect::{
  name,
  request,
  reply,
  delta,
  routes,
  parse,
  answer,
  answer_embed,
  answer_count,
  answer_models,
  answer_at,
  frame,
  error,
}
