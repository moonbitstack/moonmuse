// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
struct BracketEngine {}

///|
impl @spec.TemplateEngine for BracketEngine with fn render_values(
  _self,
  name,
  _ctx,
) {
  name
}

///|
impl @spec.TemplateEngine for BracketEngine with fn render_source(
  _self,
  source,
  ctx,
) {
  let mut out = source.to_owned()
  for k, v in ctx {
    out = out.replace_all(old="[" + k + "]", new=v.to_string())
  }
  out
}

///|
impl @spec.TemplateEngine for BracketEngine with fn has_template(_self, _name) {
  false
}

///|
test "Template::render_with renders through a custom TemplateEngine" {
  let tpl = @prompt.Template::new("ask:[topic]")
  let rendered = tpl.render_with(
    @prompt.values([("topic", Json::string("moonbit"))]),
    BracketEngine::{ },
  )
  assert_eq(rendered, "ask:moonbit")
}
