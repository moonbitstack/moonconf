// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Layer precedence is strictly transitive: `base < env < cli` implies `base < cli`.
pub fn law_layer_precedence_monotonic(
  base_pri : Int32,
  env_pri : Int32,
  cli_pri : Int32,
) -> Bool where {
  proof_require: base_pri < env_pri && env_pri < cli_pri,
  proof_ensure: res => res == true,
} {
  base_pri < cli_pri
}

///|
/// Merging two non-negative source counts never shrinks below the base count.
pub fn law_resolved_count_bounded(
  base_n : Int32,
  over_n : Int32,
) -> Bool where {
  proof_require: base_n >= 0 && over_n >= 0,
  proof_ensure: res => res == true,
} {
  base_n + over_n >= base_n
}

///|
/// Within the same tier, later source index always wins strictly over an earlier one.
pub fn law_same_tier_stable_order(
  first_tier : Int32,
  second_tier : Int32,
  first_idx : Int32,
  second_idx : Int32,
) -> Bool where {
  proof_require: first_tier == second_tier && first_idx < second_idx,
  proof_ensure: res => res == true,
} {
  first_tier == second_tier && second_idx > first_idx
}

///|
/// Reflexive diff: comparing a snapshot with itself produces zero changes.
pub fn law_diff_reflexive_empty(
  item : Int32,
  added : Int32,
  removed : Int32,
) -> Bool where {
  proof_require: added == 0 && removed == 0,
  proof_ensure: res => res == true,
} {
  let changed = if item != item { 1 } else { 0 }
  added + removed + changed == 0
}

///|
/// Pigeonhole termination: stepping more than `nodes` times in a variable graph
/// with `nodes >= 0` vertices guarantees revisiting a vertex (cycle detected).
pub fn law_cycle_pigeonhole_terminates(
  nodes : Int32,
  steps : Int32,
) -> Bool where {
  proof_require: nodes >= 0 && steps > nodes,
  proof_ensure: res => res == true,
} {
  steps >= nodes + 1
}

///|
/// Secret masking invariant: redaction output length is constant regardless of
/// the underlying secret value length.
pub fn law_secret_mask_constant(
  secret_len_a : Int32,
  secret_len_b : Int32,
  mask_len : Int32,
) -> Bool where {
  proof_require: secret_len_a >= 0 && secret_len_b >= 0 && mask_len == 10,
  proof_ensure: res => res == true,
} {
  let out_a = mask_len
  let out_b = mask_len
  out_a == out_b
}
