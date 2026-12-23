///|
test "moonconf formal laws" {
  assert_true(@laws.law_layer_precedence_monotonic(1, 2, 3))
  assert_true(@laws.law_resolved_count_bounded(4, 8))
}
