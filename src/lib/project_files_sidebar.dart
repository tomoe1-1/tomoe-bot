import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'theme.dart';

class ProjectFilesSection extends StatefulWidget {
  final List<Map<String, dynamic>> folders;
  final ValueChanged<List<Map<String, dynamic>>> onFoldersChanged;
  final ValueChanged<String> onInsertToChat;
  final String? workspaceRoot;

  const ProjectFilesSection({
    super.key,
    required this.folders,
    required this.onFoldersChanged,
    required this.onInsertToChat,
    this.workspaceRoot,
  });

  @override
  State<ProjectFilesSection> createState() => _ProjectFilesSectionState();
}

class _ProjectFilesSectionState extends State<ProjectFilesSection> {
  static const _accent = Color(0xFF91E6DF);
  bool _sectionExpanded = true;
  bool _workspaceExpanded = true;
  final Set<String> _expandedDirs = <String>{};
  final Map<String, List<FileSystemEntity>> _dirCache = <String, List<FileSystemEntity>>{};
  String? _resolvedRoot;

  @override
  void initState() {
    super.initState();
    _resolvedRoot = _detectWorkspaceRoot();
  }

  String? _detectWorkspaceRoot() {
    if (widget.workspaceRoot != null && widget.workspaceRoot!.isNotEmpty) {
      return widget.workspaceRoot;
    }
    try {
      final exeDir = File(Platform.resolvedExecutable).parent;
      final exeName = Platform.resolvedExecutable.toLowerCase();
      if (!exeName.contains('flutter_tester') && exeDir.existsSync()) {
        if (Directory('${exeDir.path}${Platform.pathSeparator}src').existsSync() ||
            File('${exeDir.path}${Platform.pathSeparator}tomoe-bot-state.json').existsSync()) {
          return exeDir.path;
        }
      }
      final cwd = Directory.current;
      if (cwd.existsSync()) {
        if (Directory('${cwd.path}${Platform.pathSeparator}lib').existsSync() &&
            cwd.parent.existsSync() &&
            File('${cwd.parent.path}${Platform.pathSeparator}tomoe-bot-state.json').existsSync()) {
          return cwd.parent.path;
        }
        return cwd.path;
      }
    } catch (_) {}
    return null;
  }

  List<FileSystemEntity> _listDirectory(String path, {bool isRoot = false}) {
    final cached = _dirCache[path];
    if (cached != null) return cached;
    try {
      final dir = Directory(path);
      if (!dir.existsSync()) return const [];
      final raw = dir.listSync(followLinks: false);
      final dirs = <Directory>[];
      final files = <File>[];
      for (final entity in raw) {
        final name = _baseName(entity.path);
        if (name.isEmpty || name.startsWith('.')) continue;
        if (entity is Directory) {
          if (const {'build', '.dart_tool', 'node_modules', '__pycache__', '.git'}.contains(name)) {
            continue;
          }
          if (isRoot && (name.startsWith('deoas_') || name.startsWith('demon_') || name.startsWith('hunt_'))) {
            continue;
          }
          dirs.add(entity);
        } else if (entity is File) {
          if (isRoot && _isNoisyRootFile(name)) continue;
          files.add(entity);
        }
      }
      dirs.sort((a, b) => _baseName(a.path).toLowerCase().compareTo(_baseName(b.path).toLowerCase()));
      files.sort((a, b) => _baseName(a.path).toLowerCase().compareTo(_baseName(b.path).toLowerCase()));
      final combined = <FileSystemEntity>[...dirs.take(24), ...files.take(32)];
      _dirCache[path] = combined;
      return combined;
    } catch (_) {
      return const [];
    }
  }

  bool _isNoisyRootFile(String name) {
    final lower = name.toLowerCase();
    if (lower.startsWith('_')) return true;
    if (lower.contains('.bak-') || lower.endsWith('.dll') || lower.endsWith('.exe') || lower.endsWith('.lock') || lower.endsWith('.tmp')) {
      return true;
    }
    if (lower.endsWith('_final.json') || lower.endsWith('_start.json') || lower.endsWith('_events.json') || lower.endsWith('_events.jsonl')) {
      return true;
    }
    if (lower.endsWith('.png') && (lower.startsWith('after_') || lower.startsWith('dt_') || lower.startsWith('tn_') || lower.startsWith('debug_'))) {
      return true;
    }
    return false;
  }

  String _baseName(String path) {
    final normalized = path.replaceAll('\\', '/');
    final idx = normalized.lastIndexOf('/');
    return idx >= 0 ? normalized.substring(idx + 1) : normalized;
  }

  IconData _fileIcon(String name) {
    final lower = name.toLowerCase();
    if (lower.endsWith('.dart') || lower.endsWith('.py') || lower.endsWith('.js') || lower.endsWith('.ts')) {
      return Icons.code_rounded;
    }
    if (lower.endsWith('.json') || lower.endsWith('.yaml') || lower.endsWith('.yml')) {
      return Icons.data_object_rounded;
    }
    if (lower.endsWith('.md') || lower.endsWith('.txt') || lower.endsWith('.log')) {
      return Icons.description_outlined;
    }
    if (lower.endsWith('.png') || lower.endsWith('.jpg') || lower.endsWith('.jpeg') || lower.endsWith('.webp')) {
      return Icons.image_outlined;
    }
    return Icons.insert_drive_file_outlined;
  }

  List<Map<String, dynamic>> _cloneFolders() => widget.folders
      .map((f) => {
            ...f,
            'files': ((f['files'] as List?) ?? const [])
                .whereType<Map>()
                .map((item) => Map<String, dynamic>.from(item))
                .toList(),
          })
      .toList();

  Future<void> _createFolder() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: const Color(0xF511161F),
        title: const Text('新建项目收纳夹', style: TextStyle(fontSize: 15)),
        content: SizedBox(
          width: 320,
          child: TextField(
            controller: controller,
            autofocus: true,
            decoration: const InputDecoration(
              hintText: '例如：日常配置、阴阳师资料、脚本',
              filled: true,
              fillColor: Color(0x66080C12),
            ),
            onSubmitted: (v) => Navigator.pop(c, v.trim()),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(c, controller.text.trim()), child: const Text('创建')),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.isEmpty || !mounted) return;
    final next = _cloneFolders();
    next.add({
      'id': 'pf-${DateTime.now().microsecondsSinceEpoch}',
      'name': name,
      'collapsed': false,
      'files': <Map<String, dynamic>>[],
    });
    widget.onFoldersChanged(next);
  }

  Future<void> _renameFolder(int index) async {
    final current = '${widget.folders[index]['name'] ?? ''}';
    final controller = TextEditingController(text: current);
    final name = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: const Color(0xF511161F),
        title: const Text('重命名收纳夹', style: TextStyle(fontSize: 15)),
        content: SizedBox(
          width: 320,
          child: TextField(
            controller: controller,
            autofocus: true,
            decoration: const InputDecoration(filled: true, fillColor: Color(0x66080C12)),
            onSubmitted: (v) => Navigator.pop(c, v.trim()),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(c, controller.text.trim()), child: const Text('保存')),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.isEmpty || !mounted) return;
    final next = _cloneFolders();
    next[index]['name'] = name;
    widget.onFoldersChanged(next);
  }

  Future<void> _pickFilesIntoFolder([int? folderIndex]) async {
    try {
      final result = await FilePicker.platform.pickFiles(allowMultiple: true);
      if (result == null || result.files.isEmpty || !mounted) return;
      final next = _cloneFolders();
      var targetIdx = folderIndex;
      if (targetIdx == null) {
        if (next.isEmpty) {
          next.add({
            'id': 'pf-${DateTime.now().microsecondsSinceEpoch}',
            'name': '常用文件',
            'collapsed': false,
            'files': <Map<String, dynamic>>[],
          });
        }
        targetIdx = 0;
      }
      final files = (next[targetIdx]['files'] as List).cast<Map<String, dynamic>>();
      for (final f in result.files) {
        final path = f.path;
        if (path == null || path.isEmpty) continue;
        if (!files.any((existing) => existing['path'] == path)) {
          files.add({'name': f.name, 'path': path});
        }
      }
      next[targetIdx]['collapsed'] = false;
      widget.onFoldersChanged(next);
    } catch (_) {}
  }

  void _toggleFolderCollapsed(int index) {
    final next = _cloneFolders();
    next[index]['collapsed'] = !(next[index]['collapsed'] == true);
    widget.onFoldersChanged(next);
  }

  void _deleteFolder(int index) {
    final next = _cloneFolders();
    next.removeAt(index);
    widget.onFoldersChanged(next);
  }

  void _removeFileFromFolder(int folderIndex, int fileIndex) {
    final next = _cloneFolders();
    final files = (next[folderIndex]['files'] as List).cast<Map<String, dynamic>>();
    if (fileIndex >= 0 && fileIndex < files.length) {
      files.removeAt(fileIndex);
      widget.onFoldersChanged(next);
    }
  }

  Future<void> _openFilePreview(String path, String displayName) async {
    final file = File(path);
    final exists = file.existsSync();
    final lower = displayName.toLowerCase();
    final isImage = lower.endsWith('.png') || lower.endsWith('.jpg') || lower.endsWith('.jpeg') || lower.endsWith('.webp');
    String? previewText;
    String? previewError;
    if (!exists) {
      previewError = '文件不存在或已被移动：$path';
    } else if (!isImage) {
      try {
        final stat = file.statSync();
        if (stat.size > 256 * 1024) {
          final bytes = await file.openRead(0, 64 * 1024).fold<List<int>>(<int>[], (a, b) => a..addAll(b));
          previewText = '${String.fromCharCodes(bytes)}\n\n…（文件较大，仅预览前 64 KB）';
        } else {
          previewText = await file.readAsString();
        }
      } catch (e) {
        previewError = '无法以文本方式预览该文件：$e';
      }
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: const Color(0xF511161F),
        title: Row(
          children: [
            Icon(_fileIcon(displayName), size: 18, color: _accent),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 620,
          height: 380,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SelectableText(
                path,
                style: const TextStyle(fontSize: 11, color: Colors.white54),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xAA080C12),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: kTomoeLine),
                  ),
                  child: previewError != null
                      ? Center(child: Text(previewError, style: const TextStyle(color: Colors.orangeAccent, fontSize: 12.5)))
                      : isImage
                          ? InteractiveViewer(child: Image.file(file, fit: BoxFit.contain))
                          : SingleChildScrollView(
                              child: SelectableText(
                                previewText ?? '',
                                style: const TextStyle(fontSize: 12, height: 1.45, color: kTomoeText, fontFamily: 'Consolas'),
                              ),
                            ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          if (Platform.isWindows && exists)
            TextButton.icon(
              onPressed: () {
                Process.start('explorer.exe', ['/select,', path]);
              },
              icon: const Icon(Icons.folder_open_rounded, size: 16),
              label: const Text('定位文件'),
            ),
          FilledButton.tonalIcon(
            onPressed: () {
              Navigator.pop(c);
              widget.onInsertToChat('请帮我查看这个项目文件：$path');
            },
            icon: const Icon(Icons.chat_bubble_outline_rounded, size: 15),
            label: const Text('引用到对话'),
          ),
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('关闭')),
        ],
      ),
    );
  }

  Widget _buildWorkspaceEntries(String dirPath, int depth) {
    final entries = _listDirectory(dirPath, isRoot: depth == 0);
    if (entries.isEmpty) {
      return Padding(
        padding: EdgeInsets.only(left: 16.0 + depth * 12, top: 2, bottom: 4),
        child: const Text('（空目录）', style: TextStyle(fontSize: 11, color: Colors.white30)),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final entity in entries)
          if (entity is Directory) ...[
            _buildTreeRow(
              depth: depth,
              icon: _expandedDirs.contains(entity.path) ? Icons.folder_open_rounded : Icons.folder_outlined,
              iconColor: const Color(0xFF7DD4D2),
              label: _baseName(entity.path),
              chevron: _expandedDirs.contains(entity.path)
                  ? Icons.keyboard_arrow_down_rounded
                  : Icons.keyboard_arrow_right_rounded,
              onTap: () {
                setState(() {
                  if (_expandedDirs.contains(entity.path)) {
                    _expandedDirs.remove(entity.path);
                  } else if (depth < 3) {
                    _expandedDirs.add(entity.path);
                  }
                });
              },
            ),
            if (_expandedDirs.contains(entity.path) && depth < 3) _buildWorkspaceEntries(entity.path, depth + 1),
          ] else if (entity is File)
            _buildTreeRow(
              depth: depth,
              icon: _fileIcon(_baseName(entity.path)),
              iconColor: Colors.white54,
              label: _baseName(entity.path),
              onTap: () => _openFilePreview(entity.path, _baseName(entity.path)),
            ),
      ],
    );
  }

  Widget _buildTreeRow({
    required int depth,
    required IconData icon,
    required Color iconColor,
    required String label,
    IconData? chevron,
    VoidCallback? onTap,
    Widget? trailing,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.fromLTRB(6.0 + depth * 11, 5, 4, 5),
        child: Row(
          children: [
            if (chevron != null) ...[
              Icon(chevron, size: 14, color: Colors.white38),
              const SizedBox(width: 2),
            ] else
              const SizedBox(width: 16),
            Icon(icon, size: 14, color: iconColor),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: Colors.white70),
              ),
            ),
            if (trailing != null) trailing,
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final root = _resolvedRoot;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: () => setState(() => _sectionExpanded = !_sectionExpanded),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Icon(
                        _sectionExpanded ? Icons.keyboard_arrow_down_rounded : Icons.keyboard_arrow_right_rounded,
                        size: 14,
                        color: Colors.white38,
                      ),
                      const SizedBox(width: 3),
                      const Text(
                        '项目文件',
                        style: TextStyle(
                          fontSize: 10.5,
                          letterSpacing: 2,
                          color: Colors.white38,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: '新建项目收纳夹',
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
              onPressed: _createFolder,
              icon: const Icon(Icons.create_new_folder_outlined, size: 14, color: Colors.white54),
            ),
            IconButton(
              tooltip: '收纳本地文件',
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
              onPressed: () => _pickFilesIntoFolder(),
              icon: const Icon(Icons.note_add_outlined, size: 14, color: Colors.white54),
            ),
            IconButton(
              tooltip: '刷新工作区目录',
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
              onPressed: () => setState(() {
                _dirCache.clear();
                _resolvedRoot = _detectWorkspaceRoot();
              }),
              icon: const Icon(Icons.refresh_rounded, size: 14, color: Colors.white54),
            ),
          ],
        ),
        if (_sectionExpanded) ...[
          const SizedBox(height: 6),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                for (int i = 0; i < widget.folders.length; i++) ...[
                  Builder(
                    builder: (_) {
                      final folder = widget.folders[i];
                      final collapsed = folder['collapsed'] == true;
                      final files = (folder['files'] as List? ?? const []).whereType<Map>().toList();
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildTreeRow(
                            depth: 0,
                            icon: collapsed ? Icons.folder_outlined : Icons.folder_open_rounded,
                            iconColor: _accent,
                            label: '${folder['name'] ?? '未命名项目'} (${files.length})',
                            chevron: collapsed ? Icons.keyboard_arrow_right_rounded : Icons.keyboard_arrow_down_rounded,
                            onTap: () => _toggleFolderCollapsed(i),
                            trailing: PopupMenuButton<String>(
                              tooltip: '收纳夹操作',
                              padding: EdgeInsets.zero,
                              iconSize: 14,
                              icon: const Icon(Icons.more_horiz, size: 14, color: Colors.white38),
                              onSelected: (action) {
                                if (action == 'add') _pickFilesIntoFolder(i);
                                if (action == 'rename') _renameFolder(i);
                                if (action == 'delete') _deleteFolder(i);
                              },
                              itemBuilder: (_) => const [
                                PopupMenuItem(value: 'add', child: Text('添加文件')),
                                PopupMenuItem(value: 'rename', child: Text('重命名')),
                                PopupMenuItem(value: 'delete', child: Text('删除收纳夹')),
                              ],
                            ),
                          ),
                          if (!collapsed) ...[
                            if (files.isEmpty)
                              Padding(
                                padding: const EdgeInsets.only(left: 26, top: 2, bottom: 4),
                                child: InkWell(
                                  onTap: () => _pickFilesIntoFolder(i),
                                  child: const Text('+ 点击添加文件', style: TextStyle(fontSize: 11, color: Colors.white30)),
                                ),
                              )
                            else
                              for (int j = 0; j < files.length; j++)
                                _buildTreeRow(
                                  depth: 1,
                                  icon: _fileIcon('${files[j]['name'] ?? ''}'),
                                  iconColor: Colors.white60,
                                  label: '${files[j]['name'] ?? _baseName('${files[j]['path'] ?? ''}')}',
                                  onTap: () => _openFilePreview(
                                    '${files[j]['path'] ?? ''}',
                                    '${files[j]['name'] ?? _baseName('${files[j]['path'] ?? ''}')}',
                                  ),
                                  trailing: InkWell(
                                    onTap: () => _removeFileFromFolder(i, j),
                                    child: const Padding(
                                      padding: EdgeInsets.all(2),
                                      child: Icon(Icons.close_rounded, size: 12, color: Colors.white30),
                                    ),
                                  ),
                                ),
                          ],
                        ],
                      );
                    },
                  ),
                ],
                if (root != null) ...[
                  _buildTreeRow(
                    depth: 0,
                    icon: _workspaceExpanded ? Icons.inventory_2_outlined : Icons.inventory_2_outlined,
                    iconColor: kTomoeCyanSoft,
                    label: '工作区 (${_baseName(root)})',
                    chevron: _workspaceExpanded
                        ? Icons.keyboard_arrow_down_rounded
                        : Icons.keyboard_arrow_right_rounded,
                    onTap: () => setState(() => _workspaceExpanded = !_workspaceExpanded),
                  ),
                  if (_workspaceExpanded) _buildWorkspaceEntries(root, 1),
                ],
              ],
            ),
          ),
        ] else
          const Spacer(),
      ],
    );
  }
}
