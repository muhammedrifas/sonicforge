import 'dart:convert';
import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import '../../../core/services/ffmpeg_service.dart';
import '../models/work_item.dart';

final worksRepositoryProvider = Provider<WorksRepository>((ref) {
  return WorksRepository(ffmpeg: ref.read(ffmpegServiceProvider));
});

final worksListProvider = StateNotifierProvider<WorksListNotifier, List<WorkItem>>((ref) {
  return WorksListNotifier(ref.read(worksRepositoryProvider));
});

class WorksRepository {
  final FfmpegService ffmpeg;
  final _uuid = const Uuid();

  WorksRepository({required this.ffmpeg});

  Future<Directory> getWorksDir() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, 'SonicForge_Works'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<File> _indexFile() async {
    final dir = await getWorksDir();
    return File(p.join(dir.path, 'works_index.json'));
  }

  Future<List<WorkItem>> loadAll() async {
    try {
      final f = await _indexFile();
      if (!await f.exists()) return [];
      final raw = await f.readAsString();
      if (raw.trim().isEmpty) return [];
      final list = (jsonDecode(raw) as List<dynamic>)
          .map((e) => WorkItem.fromJson(e as Map<String, dynamic>))
          .where((item) => File(item.filePath).existsSync())
          .toList();
      list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return list;
    } catch (_) {
      return [];
    }
  }

  Future<void> _saveIndex(List<WorkItem> items) async {
    final f = await _indexFile();
    await f.writeAsString(jsonEncode(items.map((e) => e.toJson()).toList()));
  }

  /// Generates a single persistent destination path inside `SonicForge_Works`
  /// so recordings are written once with zero duplicate copies.
  Future<String> buildCanonicalWorkPath(String baseName, String ext) async {
    final dir = await getWorksDir();
    final safeBase = baseName.replaceAll(RegExp(r'[^\w\-]+'), '_');
    final cleanExt = ext.replaceFirst('.', '').toLowerCase();
    final stamp = DateTime.now().millisecondsSinceEpoch % 1000000;
    return p.join(dir.path, '${safeBase}_$stamp.$cleanExt');
  }

  /// Registers an already-stored file in `works_index.json` without duplicating it.
  /// If [sourcePath] is still inside the temporary cache directory, moves it once into `SonicForge_Works`.
  Future<WorkItem> registerSingleWork({
    required String sourcePath,
    required String title,
    required WorkCategory category,
  }) async {
    final worksDir = await getWorksDir();
    String canonicalPath = sourcePath;

    if (!p.isWithin(worksDir.path, sourcePath)) {
      final ext = p.extension(sourcePath).replaceFirst('.', '');
      canonicalPath = await buildCanonicalWorkPath(title, ext.isEmpty ? 'm4a' : ext);
      final srcFile = File(sourcePath);
      try {
        await srcFile.rename(canonicalPath);
      } on FileSystemException {
        await srcFile.copy(canonicalPath);
        if (await srcFile.exists()) {
          await srcFile.delete();
        }
      }
    }

    final file = File(canonicalPath);
    final sizeBytes = await file.exists() ? await file.length() : 0;
    final info = await ffmpeg.inspectFile(canonicalPath);
    final ext = p.extension(canonicalPath).replaceFirst('.', '').toLowerCase();

    final item = WorkItem(
      id: _uuid.v4(),
      title: title,
      filePath: canonicalPath,
      category: category,
      format: ext.isEmpty ? 'm4a' : ext,
      durationMs: info.duration.inMilliseconds,
      sizeBytes: sizeBytes,
      createdAt: DateTime.now(),
    );

    final current = await loadAll();
    // Avoid duplicate index entries pointing to the same canonical file
    final updated = [
      item,
      ...current.where((e) => e.filePath != canonicalPath),
    ];
    await _saveIndex(updated);
    return item;
  }

  Future<void> deleteWork(String id) async {
    final current = await loadAll();
    final target = current.where((e) => e.id == id).firstOrNull;
    if (target != null) {
      final f = File(target.filePath);
      if (await f.exists()) {
        await f.delete();
      }
    }
    final remaining = current.where((e) => e.id != id).toList();
    await _saveIndex(remaining);
  }
}

class WorksListNotifier extends StateNotifier<List<WorkItem>> {
  final WorksRepository repo;

  WorksListNotifier(this.repo) : super(const []) {
    refresh();
  }

  Future<void> refresh() async {
    state = await repo.loadAll();
  }

  Future<WorkItem> addOrPromoteWork({
    required String sourcePath,
    required String title,
    required WorkCategory category,
  }) async {
    final item = await repo.registerSingleWork(
      sourcePath: sourcePath,
      title: title,
      category: category,
    );
    await refresh();
    return item;
  }

  Future<void> removeWork(String id) async {
    await repo.deleteWork(id);
    await refresh();
  }
}