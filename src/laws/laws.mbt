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

///|
pub fn dual_bucket_debit_non_negative(
  rpm_avail : Int32,
  tpm_avail : Int32,
  token_cost : Int32,
) -> Bool where {
  proof_require: rpm_avail >= 1 &&
  tpm_avail >= token_cost &&
  token_cost >= 0 &&
  rpm_avail <= 1000000 &&
  tpm_avail <= 10000000,
  proof_ensure: res => res,
} {
  rpm_avail - 1 >= 0 && tpm_avail - token_cost >= 0
}

///|
pub fn delta_seq_monotonic(
  cur_seq : Int32,
) -> Int32 where {
  proof_require: cur_seq >= 0 && cur_seq < 2147483647,
  proof_ensure: res => res == cur_seq + 1 && res > cur_seq,
} {
  cur_seq + 1
}

///|
pub fn cost_ledger_monotone_bounded(
  spent_cents : Int32,
  delta_cents : Int32,
  budget_cents : Int32,
) -> Bool where {
  proof_require: spent_cents >= 0 &&
  delta_cents >= 0 &&
  budget_cents >= 0 &&
  spent_cents <= 100000000 &&
  delta_cents <= 100000000 &&
  budget_cents <= 100000000,
  proof_ensure: res => res == (spent_cents + delta_cents <= budget_cents),
} {
  spent_cents + delta_cents <= budget_cents
}
