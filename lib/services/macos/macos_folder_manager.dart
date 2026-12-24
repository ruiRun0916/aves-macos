import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

/// Persists and manages the exact macOS folders the user chose to scan,
/// plus a zero-CPU-idle kernel FSEvents directory watcher that detects external
/// additions/removals (e.g. Resilio Sync / browser downloads) automatically.
class MacosFolderManager extends ChangeNotifier {
  static final MacosFolderManager instance = MacosFolderManager._();
  static const String _prefsKey = 'aves_macos_selected_folders_v1';

  MacosFolderManager._();

  List<String> _folders = [];
  bool _initialized = false;

  final List<StreamSubscription<FileSystemEvent>> _watchSubs = [];
  Timer? _watchDebounce;
  DateTime _suppressWatchUntil = DateTime.fromMillisecondsSinceEpoch(0);
  final StreamController<void> _externalChangesController = StreamController<void>.broadcast();

  List<String> get folders => List.unmodifiable(_folders);
  bool get isInitialized => _initialized;
  bool get hasFolders => _folders.isNotEmpty;

  /// Fires (debounced) when external processes add/remove media files inside watched folders.
  Stream<void> get onExternalFolderChanges => _externalChangesController.stream;

  /// Call before internal Aves file moves/deletes so we don't trigger a redundant background rescan.
  void suppressWatcherBriefly([Duration duration = const Duration(seconds: 3)]) {
    final until = DateTime.now().add(duration);
    if (until.isAfter(_suppressWatchUntil)) {
      _suppressWatchUntil = until;
    }
  }

  Future<void> init() async {
    if (_initialized) return;
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getStringList(_prefsKey) ?? [];
    _folders = saved.where((path) => Directory(path).existsSync()).toList();
    _initialized = true;
    _restartWatchers();
    notifyListeners();
  }

  void stopWatchers() {
    for (final sub in _watchSubs) {
      sub.cancel();
    }
    _watchSubs.clear();
    _watchDebounce?.cancel();
    _watchDebounce = null;
  }

  void _restartWatchers() {
    stopWatchers();

    if (!Platform.isMacOS || Platform.environment.containsKey('FLUTTER_TEST')) return;
    for (final folder in _folders) {
      final dir = Directory(folder);
      if (!dir.existsSync()) continue;
      try {
        final sub = dir.watch(recursive: true).listen(
          _onFileSystemEvent,
          onError: (_) {},
        );
        _watchSubs.add(sub);
      } catch (_) {}
    }
  }

  void _onFileSystemEvent(FileSystemEvent event) {
    if (DateTime.now().isBefore(_suppressWatchUntil)) return;
    final base = p.basename(event.path);
    // Ignore hidden dotfiles & Resilio Sync / browser temp files
    if (base.startsWith('.') || base.endsWith('.!sync') || base.endsWith('.tmp') || base.endsWith('.crdownload') || base.endsWith('.part')) {
      return;
    }
    _watchDebounce?.cancel();
    _watchDebounce = Timer(const Duration(milliseconds: 2200), () {
      if (DateTime.now().isBefore(_suppressWatchUntil)) return;
      if (!_externalChangesController.isClosed) {
        _externalChangesController.add(null);
      }
    });
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_prefsKey, _folders);
    _restartWatchers();
  }

  /// Opens the native macOS Finder folder selection dialog.
  Future<String?> pickFolderNative({String prompt = '选择要管理的图片文件夹'}) async {
    if (!Platform.isMacOS) return null;
    try {
      final escapedPrompt = prompt.replaceAll('"', '\\"');
      final result = await Process.run('osascript', [
        '-e',
        'POSIX path of (choose folder with prompt "$escapedPrompt")',
      ]);
      if (result.exitCode == 0) {
        var path = (result.stdout as String).trim();
        if (path.length > 1 && path.endsWith('/')) {
          path = path.substring(0, path.length - 1);
        }
        if (path.isNotEmpty && Directory(path).existsSync()) {
          return path;
        }
      }
    } catch (e) {
      debugPrint('MacosFolderManager pickFolderNative error: $e');
    }
    return null;
  }

  /// Replace all folders with a single chosen folder (ONLY scan this folder).
  Future<bool> chooseSingleFolder() async {
    final picked = await pickFolderNative(prompt: '选择要只访问的图片文件夹');
    if (picked == null) return false;
    _folders = [picked];
    await _save();
    notifyListeners();
    return true;
  }

  /// Add another folder to the scan list.
  Future<bool> addFolder() async {
    final picked = await pickFolderNative(prompt: '添加图片文件夹');
    if (picked == null) return false;
    if (!_folders.contains(picked)) {
      _folders = [..._folders, picked];
      await _save();
      notifyListeners();
      return true;
    }
    return false;
  }

  /// Remove a folder from the scan list.
  Future<void> removeFolder(String path) async {
    if (_folders.remove(path)) {
      await _save();
      notifyListeners();
    }
  }

  /// Clear all folders.
  Future<void> clearFolders() async {
    _folders = [];
    await _save();
    notifyListeners();
  }
}
