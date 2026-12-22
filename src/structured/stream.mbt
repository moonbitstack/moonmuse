// Incremental partial JSON closer for streaming structured outputs: closes
// unclosed string quotes, brackets, and braces so partial SSE chunks parse
// cleanly before the final token arrives.

///|
/// Close any unclosed JSON string, trailing comma, array, or object in
/// `partial` so it can be parsed safely during mid-stream rendering.
pub fn repair_partial_json(partial : StringView) -> String {
  let raw = partial.trim().to_owned()
  if raw == "" {
    return "{}"
  }
  let stack : Array[Char] = []
  let out = StringBuilder()
  let mut in_str = false
  let mut escaped = false
  for i = 0; i < raw.length(); i = i + 1 {
    let c = raw[i].to_int().unsafe_to_char()
    out.write_char(c)
    if in_str {
      if escaped {
        escaped = false
      } else if c == '\\' {
        escaped = true
      } else if c == '"' {
        in_str = false
      }
    } else if c == '"' {
      in_str = true
    } else if c == '{' {
      stack.push('}')
    } else if c == '[' {
      stack.push(']')
    } else if (c == '}' || c == ']') && stack.length() > 0 {
      ignore(stack.pop())
    }
  }
  if in_str {
    out.write_char('"')
  }
  let mut s = out.to_string().trim().to_owned()
  while s.has_suffix(",") {
    s = s[:s.length() - 1].trim().to_owned()
  }
  let fin = StringBuilder()
  fin.write_string(s)
  for i = stack.length() - 1; i >= 0; i = i - 1 {
    fin.write_char(stack[i])
  }
  fin.to_string()
}
