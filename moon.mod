name = "moonbitstack/moonmuse"

version = "0.4.2"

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
  "moonbitstack/moonfetch@0.5.0",
  "moonbitstack/moonhttp@0.19.1",
  "moonbitstack/moonasgi@0.15.4",
  "moonbitstack/moonjson@0.7.0",
  "moonbitstack/moonschema@0.4.2",
  "moonbitstack/moonpug@0.6.1",
  "moonbitstack/mooncrypt@0.8.0",
  "moonbitstack/moontel@0.5.1",
  "moonbitstack/moontoken@0.3.8",
  "moonbitstack/moonnet@0.6.1",
  "moonbitstack/moonward@0.4.2",
  "moonbitstack/moonkart@0.4.1",
  "moonbitstack/moonsync@0.3.2",
  "moonbitstack/moondate@0.4.0",
}
