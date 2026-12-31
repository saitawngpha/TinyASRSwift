# TinyASRSwift — agent notes

SPM wrapper of dkaraush/tinyasr (Rust, Apache-2.0). Binary target `CTinyASR` (xcframework: iOS arm64, sim arm64+x86_64,
macOS arm64+x86_64, static) + Swift target `TinyASR`. Used by NoveTaiASR. User builds it on GitHub Actions only.

- `scripts/build-xcframework.sh`: sparse-clones tinyasr at TINYASR_COMMIT, cargo builds 5 targets, lipo, xcframework +
  zip + checksum into `build/`. Local quick build without rustup: `NO_RUSTUP=1 RUSTFLAGS=--sysroot <dir> RUST_TARGETS="…"`
  (font-editor's rust-dist + rust-std tarballs, as done on 2026-12-31).
- `Package.swift`: `let release = nil` until `.github/workflows/release.yml` (workflow_dispatch: version, tinyasr commit)
  rewrites it with the release URL + checksum, commits, tags, publishes. `TINYASR_LOCAL_BINARY=1` forces `build/`.
- `.github/workflows/ci.yml`: build + `swift test` + iOS builds on push/PR; xcframework uploaded as artifact.
- Tests need no model; `ModelTests` runs when TINYASR_TEST_MODEL/VAD/AUDIO/LANGUAGE(/EXPECTED) are set.
- iOS 17+ (AVAudioApplication), macOS 13+. No git init here: the user creates and pushes the repo.
- A private repo can't serve the release zip to SPM without auth → keep this repo public (it holds no secrets).
