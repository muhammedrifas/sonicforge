import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

final storageServiceProvider = Provider<StorageService>((ref) => StorageService());

class StorageService {
  String? _defaultExportDir;
  String? _customSaveDir;

  /// Always returns a private app-cache folder; never uses custom/export directories.
  Future<Directory> getWorkDir() async {
    final temp = await getTemporaryDirectory();
    final dir = Directory(p.join(temp.path, 'sonic_work'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// App-owned export directory (always writable without scoped-storage path blocks).
  Future<String> getDefaultExportDir() async {
    if (_defaultExportDir != null && _defaultExportDir!.isNotEmpty) {
      return _defaultExportDir!;
    }
    final base = await getExternalStorageDirectory() ?? await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(base.path, 'SonicForge_Exports'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _defaultExportDir = dir.path;
    return dir.path;
  }

  Future<File> _customDirPrefFile() async {
    final support = await getApplicationSupportDirectory();
    if (!await support.exists()) {
      await support.create(recursive: true);
    }
    return File(p.join(support.path, 'custom_save_dir.txt'));
  }

  Future<String?> getCustomSaveDir() async {
    if (_customSaveDir != null) return _customSaveDir;
    try {
      final f = await _customDirPrefFile();
      if (await f.exists()) {
        final saved = (await f.readAsString()).trim();
        if (saved.isNotEmpty) {
          _customSaveDir = saved;
          return saved;
        }
      }
    } catch (_) {}
    return null;
  }

  Future<String> getActiveSaveDir() async {
    final custom = await getCustomSaveDir();
    if (custom != null && custom.isNotEmpty) {
      return custom;
    }
    return getDefaultExportDir();
  }

  Future<void> setCustomSaveDir(String dirPath) async {
    final trimmed = dirPath.trim();
    if (trimmed.isEmpty) return;
    _customSaveDir = trimmed;
    try {
      final f = await _customDirPrefFile();
      await f.writeAsString(trimmed);
    } catch (_) {}
  }

  Future<void> clearCustomSaveDir() async {
    _customSaveDir = null;
    try {
      final f = await _customDirPrefFile();
      if (await f.exists()) {
        await f.delete();
      }
    } catch (_) {}
  }

  Future<String?> pickSingleMedia({bool allowVideo = false}) async {
    final result = await FilePicker.platform.pickFiles(
      type: allowVideo ? FileType.media : FileType.audio,
      allowMultiple: false,
    );
    return result?.files.single.path;
  }

  Future<List<String>> pickMultipleAudio() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.audio,
      allowMultiple: true,
    );
    return result?.paths.whereType<String>().toList() ?? [];
  }

  Future<String?> pickSaveDirectory() async {
    return FilePicker.platform.getDirectoryPath(dialogTitle: 'Choose save folder');
  }

  Future<String?> saveFileWithSaf({
    required File sourceFile,
    required String fileNameWithExt,
  }) async {
    final bytes = await sourceFile.readAsBytes();
    return FilePicker.platform.saveFile(
      dialogTitle: 'Save audio output',
      fileName: fileNameWithExt,
      bytes: bytes,
    );
  }

  /// Saves [sourceFile] to [targetFolder] if directly writable; otherwise falls back to
  /// SAF `saveFile` and, if needed, the default export folder.
  Future<String?> saveAudioFile({
    required File sourceFile,
    required String targetFolder,
    required String fileNameWithExt,
    required bool preferSaf,
  }) async {
    if (!await sourceFile.exists() || await sourceFile.length() == 0) {
      throw const FileSystemException('Source audio file is missing or empty.');
    }

    final cleanFolder = targetFolder.trim();
    final isContentUri = cleanFolder.startsWith('content://');

    if (!preferSaf && !isContentUri && cleanFolder.isNotEmpty) {
      try {
        final dir = Directory(cleanFolder);
        if (!await dir.exists()) {
          await dir.create(recursive: true);
        }
        final outPath = p.join(cleanFolder, fileNameWithExt);
        final copied = await sourceFile.copy(outPath);
        if (await copied.exists() && await copied.length() > 0) {
          return copied.path;
        }
      } on FileSystemException {
        // Fall through to SAF saveFile on scoped-storage permission errors
      }
    }

    final safResult = await saveFileWithSaf(
      sourceFile: sourceFile,
      fileNameWithExt: fileNameWithExt,
    );
    if (safResult != null && safResult.isNotEmpty) {
      return safResult;
    }

    return null;
  }

  Future<String> buildPreviewPath(String sourcePath, String tag, String ext) async {
    final workDir = await getWorkDir();
    final base = p.basenameWithoutExtension(sourcePath).replaceAll(RegExp(r'[^\w\-]+'), '_');
    final stamp = DateTime.now().microsecondsSinceEpoch % 1000000;
    final cleanExt = ext.replaceFirst('.', '').toLowerCase();
    return p.join(workDir.path, '${base}_${tag}_$stamp.$cleanExt');
  }

  Future<String> buildOutputPath(String sourcePath, String suffix, String ext) async {
    final dir = await getDefaultExportDir();
    final base = p.basenameWithoutExtension(sourcePath).replaceAll(RegExp(r'[^\w\-]+'), '_');
    final stamp = DateTime.now().millisecondsSinceEpoch % 100000;
    final cleanExt = ext.replaceFirst('.', '').toLowerCase();
    return p.join(dir, '${base}_${suffix}_$stamp.$cleanExt');
  }
}