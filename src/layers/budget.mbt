// Real-time spend ledger and budget gate rejecting requests once cumulative
// usage cost would exceed the configured limit.

///|
/// Cumulative spend ledger denominated in USD cents (or caller-chosen units).
pub struct CostLedger {
  limit : Double
  mut spent : Double
}

///|
/// Create a [`CostLedger`] capped at `limit` (must be non-negative).
pub fn CostLedger::new(limit : Double) -> CostLedger {
  { limit: if limit < 0.0 { 0.0 } else { limit }, spent: 0.0, }
}

///|
/// Total amount charged so far.
pub fn CostLedger::spent(self : CostLedger) -> Double {
  self.spent
}

///|
/// Remaining budget before hitting the cap.
pub fn CostLedger::remaining(self : CostLedger) -> Double {
  let rem = self.limit - self.spent
  if rem < 0.0 {
    0.0
  } else {
    rem
  }
}

///|
/// Charge `cost` to the ledger, raising HTTP 429 `LlmError::Status` when the
/// charge would exceed `limit`.
pub fn CostLedger::charge(
  self : CostLedger,
  cost : Double,
) -> Unit raise @moonmuse.LlmError {
  if cost < 0.0 {
    return
  }
  if self.spent + cost > self.limit {
    raise @moonmuse.LlmError::Status(
      code=429,
      body="budget exceeded",
      retry_after=None,
    )
  }
  self.spent = self.spent + cost
}
