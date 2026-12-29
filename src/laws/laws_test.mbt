///|
test "moonconf formal laws" {
  assert_true(@laws.law_layer_precedence_monotonic(1, 2, 3))
  assert_true(@laws.law_resolved_count_bounded(4, 8))
  assert_true(@laws.law_same_tier_stable_order(2, 2, 0, 1))
  assert_true(@laws.law_diff_reflexive_empty(42, 0, 0))
  assert_true(@laws.law_cycle_pigeonhole_terminates(3, 4))
  assert_true(@laws.law_secret_mask_constant(4, 128, 10))
}
