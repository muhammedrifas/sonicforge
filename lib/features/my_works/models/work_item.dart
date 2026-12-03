enum WorkCategory { recorded, saved }

class WorkItem {
  final String id;
  final String title;
  final String filePath;
  final WorkCategory category;
  final String format;
  final int durationMs;
  final int sizeBytes;
  final DateTime createdAt;

  const WorkItem({
    required this.id,
    required this.title,
    required this.filePath,
    required this.category,
    required this.format,
    required this.durationMs,
    required this.sizeBytes,
    required this.createdAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'filePath': filePath,
        'category': category.name,
        'format': format,
        'durationMs': durationMs,
        'sizeBytes': sizeBytes,
        'createdAt': createdAt.toIso8601String(),
      };

  factory WorkItem.fromJson(Map<String, dynamic> json) {
    final catName = json['category'] as String? ?? 'saved';
    return WorkItem(
      id: json['id'] as String,
      title: json['title'] as String? ?? 'Untitled',
      filePath: json['filePath'] as String,
      category: catName == 'recorded' ? WorkCategory.recorded : WorkCategory.saved,
      format: json['format'] as String? ?? 'm4a',
      durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
      sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ?? DateTime.now(),
    );
  }
}