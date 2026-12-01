class AudioFileInfo {
  final String path;
  final String name;
  final Duration duration;
  final String codec;
  final int sampleRate;
  final int channels;
  final int bitrateBps;
  final int fileSizeBytes;

  const AudioFileInfo({
    required this.path,
    required this.name,
    required this.duration,
    required this.codec,
    required this.sampleRate,
    required this.channels,
    required this.bitrateBps,
    required this.fileSizeBytes,
  });

  String get channelLabel => channels == 1 ? 'Mono' : '${channels}ch Stereo';
  String get bitrateKbps => '${(bitrateBps / 1000).round()} kbps';
}