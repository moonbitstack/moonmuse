///|
test "SemanticCache and CostLedger enforce threshold and budget cap" {
  let sc : @layers.SemanticCache[String] = @layers.SemanticCache::new(
    threshold=0.95,
  )
  sc.put([1.0, 0.0], "cached-answer")
  assert_eq(sc.lookup([0.99, 0.05]), Some("cached-answer"))
  assert_eq(sc.lookup([0.8, 0.6]), None)
  assert_eq(sc.lookup([0.0, 1.0]), None)
  assert_eq(sc.hits(), 1)
  assert_eq(sc.misses(), 2)

  let ledger = @layers.CostLedger::new(10.0)
  ledger.charge(6.0)
  assert_true((ledger.remaining() - 4.0).abs() < 1.0e-9)
  let over : Result[Unit, @moonmuse.LlmError] = Ok(ledger.charge(5.0)) catch {
    e => Err(e)
  }
  assert_true(over is Err(@moonmuse.LlmError::Status(code=429, ..)))
  assert_true((ledger.spent() - 6.0).abs() < 1.0e-9)
}
