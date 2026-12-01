# SonicForge

A multi utility Android audio manager and editor built with **Flutter** and **Dart**. All audio inspection, processing, recording, and playback run locally on-device with no ads, telemetry, or cloud dependencies.

## Features (Current Build)

### Input & Capture
- **Pick Audio:** Load existing audio files from device storage and inspect technical metadata (codec, sample rate, channels, bitrate, duration).
- **Audio from Video:** Extract audio tracks from video files into a working buffer.
- **Record Live:** Capture live microphone audio directly into the working workspace.

### Basic Mode Workflow
1. **Input Audio:** Load an audio file, extract audio from a video, or record live; preview with waveform visualization, range selection, and a live playhead cursor.
2. **Operation & Preview:** Choose from operation chips and preview processed results before saving:
   - **Trim (Lossless)** (`-c copy` without re-encoding) & **Trim & Fades** (range selection with fade-in/fade-out)
   - **Reverse Audio** (full track or selected range)
   - **Loudness & LUFS** (EBU R128 loudness normalization or gain boost)
   - **Pitch & Tempo** (speed, semitone pitch shift, and Slowed + Reverb preset)
   - **Auto-Silence Cut** (threshold and minimum pause duration)
   - **Channel Repair** (`L -> Both`, `R -> Both`, or `Mono`)
   - **Target Size Compress** (bitrate calculation for a target size in MB)
   - **Noise / Hum Clean** (offline FFT denoising)
   - **Tags & Privacy Strip** (edit tags or strip metadata)
   - **Format Selection:** Export across `MP3`, `M4A`, `WAV`, `FLAC`, and `OGG` (defaulting to source format or `MP3` for extracted video audio).
   - **Explicit Chaining & Reset:** Promote processed previews to become the new working input or reset back to the original audio at any time.
3. **Save Output:** Save with a customizable file name, folder selection, sticky custom folder support, default folder reset, and Storage Access Framework (`saveFile`) fallback on Android.
- **Batch Queue:** Queue multiple audio files for sequential batch processing.

## Environment & Stack

- **Framework / Language:** Flutter `3.47.7`, Dart `3.13.5`, Kotlin `2.4.0`
- **Android Build:** Gradle `9.3.1`, Android Gradle Plugin (AGP) `9.1.0`, `compileSdk 36`, `targetSdk 36`, `minSdk 24`
- **Key Packages:** `flutter_riverpod`, `ffmpeg_kit_flutter_new_full`, `flutter_soloud`, `record`, `file_picker`, `path_provider`, `path`, `share_plus`, `permission_handler`, `uuid`

## Roadmap

- **Phase 3 — Live Loop & Performance Recorder:** Indefinite gapless A-B looping, real-time speed/pitch/FX modulation, seamless reverse playback, and chronological mixer-output recording.
- **Phase 4 — Advanced Multi-Track Timeline:** Non-destructive multi-track timeline editor with clip arrangement, undo/redo, per-track/master effects, and mixdown export.