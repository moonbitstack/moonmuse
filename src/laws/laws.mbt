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

///|
pub fn batch_counts_conserved(
  completed : Int32,
  failed : Int32,
  total : Int32,
) -> Bool where {
  proof_require: completed >= 0 &&
  failed >= 0 &&
  total >= 0 &&
  completed <= 1000000 &&
  failed <= 1000000 &&
  total <= 2000000 &&
  completed + failed <= total,
  proof_ensure: res => res,
} {
  total - completed - failed >= 0
}

///|
pub fn prompt_cache_bounded(
  cached_tokens : Int32,
  input_tokens : Int32,
) -> Int32 where {
  proof_require: cached_tokens >= 0 &&
  input_tokens >= 0 &&
  cached_tokens <= input_tokens &&
  input_tokens <= 1048576,
  proof_ensure: res => res >= 0 && res <= input_tokens,
} {
  input_tokens - cached_tokens
}

///|
pub fn hedged_winner_single_bill(
  primary_cost : Int32,
  hedge_cost : Int32,
  primary_won : Bool,
) -> Int32 where {
  proof_require: primary_cost >= 0 &&
  hedge_cost >= 0 &&
  primary_cost <= 1000000 &&
  hedge_cost <= 1000000,
  proof_ensure: res => {
    res >= 0 &&
    res <= primary_cost + hedge_cost &&
    (if primary_won { res == primary_cost } else { res == hedge_cost })
  },
} {
  if primary_won {
    primary_cost
  } else {
    hedge_cost
  }
}

///|
pub fn partial_json_depth_non_negative(
  depth : Int32,
  opening : Bool,
) -> Int32 where {
  proof_require: depth >= 0 && depth < 1024,
  proof_ensure: res => res >= 0,
} {
  if opening {
    depth + 1
  } else if depth > 0 {
    depth - 1
  } else {
    0
  }
}

///|
pub fn micro_batch_size_bounded(
  queued : Int32,
  max_batch : Int32,
) -> Int32 where {
  proof_require: queued > 0 &&
  max_batch > 0 &&
  queued <= 100000 &&
  max_batch <= 4096,
  proof_ensure: res => res >= 1 && res <= max_batch && res <= queued,
} {
  if queued < max_batch {
    queued
  } else {
    max_batch
  }
}

///|
pub fn knob_override_idempotent(
  preset : Int32,
  config : Int32,
  has_config : Bool,
) -> Int32 where {
  proof_require: preset >= 0 &&
  config >= 0 &&
  preset <= 100000 &&
  config <= 100000,
  proof_ensure: res => {
    if has_config {
      config == res
    } else {
      res >= 0 && res == preset
    }
  },
} {
  if has_config {
    config
  } else {
    preset
  }
}
