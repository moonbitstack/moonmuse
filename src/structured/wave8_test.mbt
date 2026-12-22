///|
test "repair_partial_json closes unclosed strings, arrays, and objects" {
  let p1 = @structured.repair_partial_json("{\"name\": \"ali")
  assert_eq(p1, "{\"name\": \"ali\"}")
  let p2 = @structured.repair_partial_json("{\"items\": [1, 2,")
  assert_eq(p2, "{\"items\": [1, 2]}")
  assert_eq(@structured.repair_partial_json(""), "{}")
}
