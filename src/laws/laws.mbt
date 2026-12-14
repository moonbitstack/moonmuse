// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
pub fn token_budget_non_negative(
  prompt_tokens : Int32,
  completion_tokens : Int32,
) -> Int32 where {
  proof_require: prompt_tokens >= 0 &&
  completion_tokens >= 0 &&
  prompt_tokens <= 1048576 &&
  completion_tokens <= 1048576,
  proof_ensure: res => {
    res == prompt_tokens + completion_tokens && res >= prompt_tokens
  },
} {
  prompt_tokens + completion_tokens
}

///|
pub fn retry_attempt_bounded(
  attempt : Int32,
  max_retries : Int32,
) -> Int32 where {
  proof_require: attempt >= 0 &&
  max_retries >= 0 &&
  attempt <= max_retries &&
  max_retries <= 32,
  proof_ensure: res => res >= 0 && res <= max_retries,
} {
  if attempt < max_retries {
    attempt + 1
  } else {
    max_retries
  }
}

///|
pub fn rate_limit_blocks_zero_tokens(
  available_tokens : Int32,
  cost : Int32,
) -> Bool where {
  proof_require: available_tokens >= 0 && cost > 0 && available_tokens < cost,
  proof_ensure: res => !res,
} {
  available_tokens >= cost
}

///|
pub fn fallback_index_in_range(
  idx : Int32,
  count : Int32,
) -> Int32 where {
  proof_require: count > 0 && idx >= 0 && count <= 128,
  proof_ensure: res => res >= 0 && res < count,
} {
  idx % count
}
