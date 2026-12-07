[
  layers: [
    core: "Longbridge.*",
    adapters: "Longbridge.Adapters.*"
  ],
  deps: [
    forbidden: []
  ],
  source: [
    forbidden_modules: [],
    forbidden_files: []
  ],
  calls: [
    forbidden: []
  ],
  checks: [
    # Generated protobuf modules live in lib/generated/, outside these roots.
    # reach 2.8.4 scopes its checks with a positive path list only, and its
    # dead-code check honours no baseline, `ignore` rule or `# reach:disable-*`
    # directive, so keeping generated code out of the source set is the only
    # way to stop it reporting Protox.check_generator_version/1 as unused.
    source_paths: ["lib/longbridge", "lib/longbridge.ex", "test/support"]
  ]
]
