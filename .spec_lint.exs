[
  # protox output: its `encode/1` specs declare a literal `iodata()` return while
  # the compiler infers the protox runtime's dynamic `{:ok, ...} | {:error, ...}`.
  ignore: [~r/^Longbridge\.(Control|Quote|Trade)\.V1\./],
  warnings_as_errors: true
]
