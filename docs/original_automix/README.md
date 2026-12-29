# Original AutoMix source integration

This is the exact original-engine port, not a replacement beat matcher. The original upstream is
[VertexSelection/automix-engine](https://github.com/VertexSelection/automix-engine/tree/b2d4df969e4d999905145cb17bc48b137b666b8b).
Its source has been faithfully translated into the separately identified LGPL-2.1 native component:
`android/app/src/originalAutoMixPrivate/cpp/`. Translation and Android interoperability changes
are identified in the component's source headers. Original engine source and model artifacts
were privately retained for reproducibility. The included LGPL-2.1 license applies to the direct
port component, and does not replace SoulStream's existing license statement.
No model weights, prebuilt native libraries, or original third-party library source archive are included.

Pinned original dependencies:
- CUE-DETR: disco-eth/cue-detr revision caca89ab48f3187a98beb0fdf782e7f0626dcad2,
  processor facebook/detr-resnet-50 revision 1d5f47bd3bdd2c4bbfa585418ffe6da5028b4c0b.
- Official HTDemucs checkpoint 955717e8-8726e21a.th.
- Rubber Band R3 4.0.0 commit 1d95888bec3ae0a17c0c4af791810d5a63f6bc35
  (GPL-2.0-or-later or commercial license; not distributed here).
- FFmpeg 7.1.6 (LGPL-2.1-or-later configuration), original soxr 1.2.0 source,
  ONNX Runtime Android 1.27.0. These third-party components are not copied into the repository.

## Verification and unavailable-runtime behavior

The original trained model path, native algorithm stages and complete rendering were tested privately.
A synthetic non-musical input's full original versus Java/native replay had the same 4,783,545
44.1 kHz stereo frames, maximum difference of two PCM24 steps, and all eight original QA decisions
matched. The device-native arm64/API 23 libraries compiled successfully, but real Android runtime
playback, latency, temperature and state switching have not been validated.

This preview's normal build includes only an unavailable-runtime MethodChannel shim. It has no
ORT runtime dependency, native AutoMix binaries or model artifacts. AutoMix preference and
ordinary playback are unchanged, including existing fallback crossfade. The Dart device-test
flag defaults false and even if present cannot enable an uninstalled engine. No music or model
download behavior is introduced.

The Flutter regression tests cover the original timestamp map, bad-QA fallback, invalid path/token,
normal-build gate and existing crossfade policy; native model/renderer parity tests were separate
private host tests. Do not interpret a Dart tests-only pass as physical Android proof.

## Private device QA path (not a release)
A future explicitly authorized isolated preview must provide:
- SOULSTREAM_ORIGINAL_AUTOMIX_PRIVATE_RUNTIME=true and a local
  SOULSTREAM_ORIGINAL_AUTOMIX_NATIVE_DIR containing verified arm64-v8a libraries.
- Locally provided verified private model files in the app-private original-automix-models
  directory, after reviewing the exact model distribution terms and appropriate license obligations.
- The Dart device-test define only in a private preview. No model assets or public CI artifacts
  are configured here.

Private Android runtime requires license-compliant packaging of Rubber Band and any model weights.
No new repository, public host URL, or distribution arrangements are established by this source
integration. Test through explicitly authorized local recordings; the worker never retrieves remote
music. Profile preparation speed and native source map on the physical device, verify playback
handoff and cancellation and do not enable ordinary releases until device testing actually passes.
