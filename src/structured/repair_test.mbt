///|
test "structured: repair_partial_json closes strings, arrays, braces and trailing comma" {
  assert_eq(@structured.repair_partial_json(""), "{}")
  assert_eq(
    @structured.repair_partial_json("{\"name\":\"ali"),
    "{\"name\":\"ali\"}",
  )
  assert_eq(
    @structured.repair_partial_json("{\"items\":[1,2,"),
    "{\"items\":[1,2]}",
  )
}
