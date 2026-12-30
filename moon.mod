name = "moonbitstack/moonmuse"

version = "0.5.0"

readme = "README.md"

repository = "https://github.com/moonbitstack/moonmuse"

license = "Apache-2.0"

keywords = [
  "llm",
  "ai",
  "genai",
  "provider",
  "gateway",
  "openai",
  "anthropic",
  "gemini",
  "google",
  "claude",
  "ollama",
  "deepseek",
  "kimi",
  "qwen",
  "vllm",
  "openrouter",
  "mistral",
  "dashscope",
  "chat",
  "completion",
  "chat-completions",
  "responses",
  "streaming",
  "sse",
  "server-sent-events",
  "ndjson",
  "tool-calling",
  "function-calling",
  "structured-output",
  "json-schema",
  "embeddings",
  "retry",
  "fallback",
  "rate-limit",
  "cache",
  "routing",
  "prompt",
  "template",
  "client",
  "server",
  "asgi",
  "bedrock",
  "aws",
  "sigv4",
  "opentelemetry",
  "otel",
  "tracing",
  "metrics",
  "prometheus",
  "observability",
  "tokenizer",
  "tiktoken",
  "count-tokens",
  "audio",
  "transcription",
]

description = "Talk to language models from MoonBit: one contract for chat, streaming, tools and embeddings, with a subpackage per wire format."

source = "src"

import {
  "moonbitlang/async@0.22.11",
  "moonbitstack/moonfetch@0.6.0",
  "moonbitstack/moonhttp@0.20.0",
  "moonbitstack/moonasgi@0.16.0",
  "moonbitstack/moonjson@0.8.0",
  "moonbitstack/moonknob@0.5.0",
  "moonbitstack/moonschema@0.5.0",
  "moonbitstack/moonpug@0.7.0",
  "moonbitstack/mooncrypt@0.9.0",
  "moonbitstack/moonzip@0.9.0",
  "moonbitstack/moontel@0.6.0",
  "moonbitstack/moontoken@0.4.0",
  "moonbitstack/moonnet@0.7.0",
  "moonbitstack/moonward@0.5.0",
  "moonbitstack/moonkart@0.5.0",
  "moonbitstack/moonsync@0.4.0",
  "moonbitstack/moondate@0.6.0",
}
