# TinyASR for Swift

**TinyASR Lib for iOS in Swift Package Manager:** offline speech recognition on iPhone, from a prebuilt xcframework.

Swift package around [dkaraush/tinyasr](https://github.com/dkaraush/tinyasr), an on-device speech recognizer
(Rust, C API). The Rust library ships as a prebuilt `CTinyASR.xcframework` that GitHub Actions builds: no Rust on your Mac.

- `CTinyASR`: the C API (`tinyasr.h`, `tinylid.h`) as a binary target: iOS 17+ device and simulator, macOS 13+.
- `TinyASR`: Swift API: `TinyASREngine` (actor: live sessions and files), `RecognitionEvent`, `LiveTranscript`,
  `AudioFileReader` (any AVAudioFile format → 16 kHz mono), `MicrophoneCapture` (iOS).

## Use it

Xcode → File → Add Package Dependencies → `https://github.com/<owner>/TinyASRSwift`, product **TinyASR**.

```swift
import TinyASR

let engine = TinyASREngine(modelURL: Bundle.main.url(forResource: "shn", withExtension: "tzf")!,
                           vadURL: Bundle.main.url(forResource: "silero_vad", withExtension: "onnx")!)

// A file
let words = try await engine.transcribe(try AudioFileReader(url: fileURL), language: "th")
print(words.joinedText)

// Live
try await engine.startLive(language: "th")
var transcript = LiveTranscript()
for await chunk in try MicrophoneCapture().start() { transcript.apply(await engine.push(chunk.samples)) }
transcript.apply(await engine.finishLive())
```

Models are not part of the package: bundle a `.tzf` (uncompressed) and `silero_vad.onnx` in your app.
One language per recognition: one of `try await engine.languages()`.

## Release (GitHub Actions only)

1. Push this repository to GitHub.
2. Actions → **Release** → Run workflow, with a version (`0.1.0`) and the tinyasr commit.
   It builds the five Rust targets, tests, commits the release URL + checksum into `Package.swift`, tags the version
   and attaches `CTinyASR.xcframework.zip` to the GitHub release.
3. In the app, depend on the package from that version.

**CI** builds and tests every push and pull request; the xcframework is an artifact of each run.

The repository must be public for SPM to download the release asset without credentials. For a private repository,
add a `~/.netrc` entry for `api.github.com` (and Xcode → Settings → Accounts) so Xcode can fetch it.

## Local build (optional)

`scripts/build-xcframework.sh` (needs rustup), then `TINYASR_LOCAL_BINARY=1 swift test`. Before the first release
`Package.swift` always uses the local `build/CTinyASR.xcframework`.

## Licence

Apache 2.0, like tinyasr (`LICENSE`; also inside the xcframework as `LICENSE-tinyasr.txt`).
