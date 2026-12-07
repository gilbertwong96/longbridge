%{
  min_mass: 55,
  min_occurrences: 2,
  ignore: ["deps/**", "_build/**", "node_modules/**", "lib/generated/longbridge_protos.ex"],
  excluded_macros: [:schema, :pipe_through, :plug],
  normalize_pipes: true
}
