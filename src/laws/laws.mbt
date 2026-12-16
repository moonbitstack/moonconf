// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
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
pub fn law_resolved_count_bounded(
  base_n : Int32,
  over_n : Int32,
) -> Bool where {
  proof_require: base_n >= 0 && over_n >= 0,
  proof_ensure: res => res == true,
} {
  base_n + over_n >= base_n
}
