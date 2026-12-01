import 'package:flutter/material.dart';

enum BasicAudioTool {
  trimLossless('Trim (Lossless)', 'Instant cut with zero re-encoding (-c copy)', Icons.content_cut),
  trimAccurate('Trim & Fades', 'Precise range selection with fade-in/out', Icons.tune),
  reverse('Reverse Audio', 'Reverse entire file or selected range', Icons.fast_rewind),
  extractVideo('Extract from Video', 'Pull audio from MP4, MKV, MOV, or WebM', Icons.movie_filter),
  loudness('Loudness & LUFS', 'EBU R128 normalization or safe gain boost', Icons.volume_up),
  pitchTempo('Pitch & Tempo', 'Adjust speed, semitones, or Slowed + Reverb', Icons.speed),
  silenceRemove('Auto-Silence Cut', 'Remove dead air & pauses automatically', Icons.hearing_disabled),
  channelFix('Channel Repair', 'Fix one-ear audio (Left/Right/Mono)', Icons.surround_sound),
  targetSize('Target Size Compress', 'Fit under target MB (e.g. 16 MB)', Icons.compress),
  denoise('Noise / Hum Clean', 'Offline FFT background noise reduction', Icons.graphic_eq),
  metadata('Tags & Privacy Strip', 'Edit ID3 tags or strip all metadata', Icons.label_off);

  final String label;
  final String subtitle;
  final IconData icon;
  const BasicAudioTool(this.label, this.subtitle, this.icon);
}

enum ChannelRepairMode { mono, duplicateLeft, duplicateRight }

enum BatchOperation { normalizeLufs, stripSilence, compress128k, stripMetadata }