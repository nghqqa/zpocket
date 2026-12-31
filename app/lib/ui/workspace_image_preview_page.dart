import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart' hide Text;

import '../core/localized_text.dart';
import '../core/theme.dart';
import '../state/app_state.dart';
import 'file_save.dart';
import 'share_flow.dart' show formatArtifactBytes, shareBytesAsFile;
import 'workflow_runs_page.dart'
    show
        artifactImagePreviewMaxBytes,
        artifactLooksImageByExtension,
        sniffImageMagic;

/// 工作区图片直读预览上限（与 PDF 预览及产物图片预览对齐：16 MiB）。
const int kWorkspaceImagePreviewMaxBytes = artifactImagePreviewMaxBytes;

/// 是否为支持应用内直读预览的光栅图片扩展名（排除 `.svg` 等走文本/HTML 的类型）。
bool looksLikeImageFile(String path) => artifactLooksImageByExtension(path);

/// 校验字节是否包含合法的光栅图片魔数头（PNG/JPEG/GIF/WEBP/BMP）。
bool isValidRasterImageBytes(List<int> bytes) => sniffImageMagic(bytes);

enum _PreviewErrorKind {
  empty,
  oversized,
  invalidFormat,
  decodeFailed,
  loadFailed,
}

String _imageBaseName(String path) => path.split(RegExp(r'[\\/]')).last;

/// 工作区光栅图片直读预览页：复用现有 `file` 通道（`workspaceFileSize` +
/// `workspaceReadFileChunks`），强制 16 MiB 上限、魔数校验、解码异常降级，
/// 并支持双指缩放、双击还原、平移、保存到手机与分享。
class WorkspaceImagePreviewPage extends StatefulWidget {
  final String path;
  final AppState? app;

  /// 测试缝：注入大小查询与分段读取回调，便于无 RPC 桥单测。
  final Future<int> Function(String path)? fileSizeLoader;
  final Stream<List<int>> Function(String path)? chunkLoader;
  final Future<void> Function(BuildContext context, String fileName, Uint8List bytes)?
  onSaveBytesOverride;
  final Future<void> Function(BuildContext context, String path)?
  onSavePathOverride;
  final Future<void> Function(BuildContext context, String fileName, Uint8List bytes)?
  onShareOverride;

  const WorkspaceImagePreviewPage({
    super.key,
    required this.path,
    this.app,
    this.fileSizeLoader,
    this.chunkLoader,
    this.onSaveBytesOverride,
    this.onSavePathOverride,
    this.onShareOverride,
  });

  @override
  State<WorkspaceImagePreviewPage> createState() =>
      _WorkspaceImagePreviewPageState();
}

class _WorkspaceImagePreviewPageState extends State<WorkspaceImagePreviewPage> {
  final TransformationController _transformCtrl = TransformationController();
  bool _cancelled = false;
  bool _loading = true;
  int _totalBytes = 0;
  int _receivedBytes = 0;
  Uint8List? _bytes;
  _PreviewErrorKind? _errorKind;
  String? _errorDetail;

  String get _fileName => _imageBaseName(widget.path);

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _cancelled = true;
    _transformCtrl.dispose();
    super.dispose();
  }

  Future<int> _querySize() {
    final override = widget.fileSizeLoader;
    if (override != null) return override(widget.path);
    final app = widget.app;
    if (app == null) return Future.error(StateError('未连接电脑'));
    return app.workspaceFileSize(widget.path);
  }

  Stream<List<int>> _readChunks() {
    final override = widget.chunkLoader;
    if (override != null) return override(widget.path);
    final app = widget.app;
    if (app == null) return Stream.error(StateError('未连接电脑'));
    return app.workspaceReadFileChunks(widget.path);
  }

  Future<void> _load() async {
    if (!mounted || _cancelled) return;
    setState(() {
      _loading = true;
      _totalBytes = 0;
      _receivedBytes = 0;
      _bytes = null;
      _errorKind = null;
      _errorDetail = null;
    });
    try {
      final total = await _querySize();
      if (!mounted || _cancelled) return;
      if (total <= 0) {
        setState(() {
          _loading = false;
          _errorKind = _PreviewErrorKind.empty;
        });
        return;
      }
      if (total > kWorkspaceImagePreviewMaxBytes) {
        setState(() {
          _loading = false;
          _totalBytes = total;
          _errorKind = _PreviewErrorKind.oversized;
        });
        return;
      }
      setState(() {
        _totalBytes = total;
      });
      final builder = BytesBuilder(copy: false);
      var received = 0;
      await for (final chunk in _readChunks()) {
        if (!mounted || _cancelled) return;
        received += chunk.length;
        if (received > kWorkspaceImagePreviewMaxBytes) {
          setState(() {
            _loading = false;
            _receivedBytes = received;
            _errorKind = _PreviewErrorKind.oversized;
          });
          return;
        }
        builder.add(chunk);
        setState(() {
          _receivedBytes = received;
        });
      }
      if (!mounted || _cancelled) return;
      final bytes = builder.takeBytes();
      if (bytes.isEmpty) {
        setState(() {
          _loading = false;
          _errorKind = _PreviewErrorKind.empty;
        });
        return;
      }
      if (!isValidRasterImageBytes(bytes)) {
        setState(() {
          _loading = false;
          _bytes = bytes;
          _errorKind = _PreviewErrorKind.invalidFormat;
        });
        return;
      }
      setState(() {
        _loading = false;
        _bytes = bytes;
      });
    } on Object catch (e) {
      if (!mounted || _cancelled) return;
      setState(() {
        _loading = false;
        _errorKind = _PreviewErrorKind.loadFailed;
        _errorDetail = '$e';
      });
    }
  }

  void _resetZoom() {
    _transformCtrl.value = Matrix4.identity();
  }

  Future<void> _saveToPhone() async {
    final bytes = _bytes;
    if (bytes != null && bytes.isNotEmpty) {
      final override = widget.onSaveBytesOverride;
      if (override != null) {
        await override(context, _fileName, bytes);
        return;
      }
      await saveBytesToPhone(
        context,
        fileName: _fileName,
        bytes: bytes,
        mimeType: mimeForFileName(_fileName),
      );
      return;
    }
    final pathOverride = widget.onSavePathOverride;
    if (pathOverride != null) {
      await pathOverride(context, widget.path);
      return;
    }
    final app = widget.app;
    if (app == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('未连接电脑'))),
      );
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    var cancelled = false;
    try {
      final temp = await downloadWorkspaceFileToTemp(
        app,
        path: widget.path,
        cancelled: () => cancelled || _cancelled,
      );
      try {
        if (!mounted) return;
        final savedPath = await saveFileToDownloadsFolder(
          tempPath: temp.path,
          fileName: _fileName,
          mimeType: mimeForFileName(_fileName),
        );
        if (!mounted) return;
        messenger.showSnackBar(
          SnackBar(
            content: Text('${tr('已保存到手机：')}$savedPath'),
            duration: const Duration(seconds: 4),
          ),
        );
      } finally {
        try {
          temp.deleteSync();
        } on Object catch (_) {}
      }
    } on Object catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text('${tr('保存失败，请重试')}：$e'),
          duration: const Duration(seconds: 3),
        ),
      );
    }
  }

  Future<void> _share() async {
    final bytes = _bytes;
    if (bytes == null || bytes.isEmpty) return;
    final override = widget.onShareOverride;
    if (override != null) {
      await override(context, _fileName, bytes);
      return;
    }
    await shareBytesAsFile(context, _fileName, bytes);
  }

  @override
  Widget build(BuildContext context) {
    final canShare = _bytes != null && _bytes!.isNotEmpty;
    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        backgroundColor: context.colors.header,
        surfaceTintColor: Colors.transparent,
        title: Text(
          _fileName,
          translate: false,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            key: const ValueKey('workspace-image-save'),
            tooltip: tr('保存到手机'),
            icon: const Icon(Icons.download_outlined, size: 20),
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onPressed: _loading ? null : () => unawaited(_saveToPhone()),
          ),
          IconButton(
            key: const ValueKey('workspace-image-share'),
            tooltip: tr('分享'),
            icon: const Icon(Icons.ios_share, size: 20),
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onPressed: canShare ? () => unawaited(_share()) : null,
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: context.colors.border),
        ),
      ),
      body: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_loading) {
      final ratio =
          _totalBytes > 0 ? (_receivedBytes / _totalBytes).clamp(0.0, 1.0) : null;
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 40,
                height: 40,
                child: CircularProgressIndicator(
                  value: ratio,
                  strokeWidth: 2.5,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                _totalBytes > 0
                    ? '${formatArtifactBytes(_receivedBytes)} / ${formatArtifactBytes(_totalBytes)}'
                    : tr('正在读取图片…'),
                translate: _totalBytes <= 0,
                style: TextStyle(
                  fontSize: AppType.uiCaption,
                  fontFamily: _totalBytes > 0 ? 'monospace' : null,
                  color: context.colors.foregroundSubtle,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final errorKind = _errorKind;
    if (errorKind != null) {
      final (icon, title, detail) = switch (errorKind) {
        _PreviewErrorKind.oversized => (
          Icons.photo_size_select_large_outlined,
          tr('图片超过 16 MB，无法直接预览'),
          _totalBytes > 0
              ? '${formatArtifactBytes(_totalBytes)} · ${tr('可保存到手机用系统相册查看')}'
              : tr('可保存到手机用系统相册查看'),
        ),
        _PreviewErrorKind.invalidFormat => (
          Icons.broken_image_outlined,
          tr('文件不是有效的图片或已损坏'),
          tr('可保存到手机用其他应用检查或打开'),
        ),
        _PreviewErrorKind.decodeFailed => (
          Icons.broken_image_outlined,
          tr('图片解码失败'),
          tr('该图片格式不受支持或数据损坏，可保存到手机查看'),
        ),
        _PreviewErrorKind.empty => (
          Icons.image_not_supported_outlined,
          tr('图片文件为空'),
          tr('无法在应用内预览空文件'),
        ),
        _PreviewErrorKind.loadFailed => (
          Icons.error_outline,
          tr('图片读取失败'),
          _errorDetail ?? tr('请稍后重试或保存到手机查看'),
        ),
      };
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 48,
                color: context.colors.foregroundSubtlest,
              ),
              const SizedBox(height: 16),
              Text(
                title,
                translate: false,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: AppType.uiLg,
                  fontWeight: FontWeight.w600,
                  color: context.colors.foreground,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                detail,
                translate: false,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: AppType.uiCaption,
                  color: context.colors.foregroundSubtle,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 20),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  if (errorKind != _PreviewErrorKind.empty)
                    OutlinedButton.icon(
                      key: const ValueKey('workspace-image-error-save'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(120, 48),
                      ),
                      onPressed: () => unawaited(_saveToPhone()),
                      icon: const Icon(Icons.download_outlined, size: 18),
                      label: Text(tr('保存到手机')),
                    ),
                  if (errorKind == _PreviewErrorKind.loadFailed)
                    TextButton(
                      key: const ValueKey('workspace-image-retry'),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(88, 48),
                      ),
                      onPressed: () => unawaited(_load()),
                      child: Text(tr('重试')),
                    ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    final bytes = _bytes;
    if (bytes == null || bytes.isEmpty) {
      return const SizedBox.shrink();
    }
    return GestureDetector(
      key: const ValueKey('workspace-image-gesture'),
      onDoubleTap: _resetZoom,
      child: InteractiveViewer(
        key: const ValueKey('workspace-image-viewer'),
        transformationController: _transformCtrl,
        minScale: 1,
        maxScale: 8,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(AppRadius.sm),
                border: Border.all(color: context.colors.borderFaint),
              ),
              padding: const EdgeInsets.all(2),
              child: Image.memory(
                bytes,
                cacheWidth: 2048,
                fit: BoxFit.contain,
                errorBuilder: (ctx, error, stackTrace) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (!mounted || _cancelled) return;
                    if (_errorKind != _PreviewErrorKind.decodeFailed) {
                      setState(() {
                        _errorKind = _PreviewErrorKind.decodeFailed;
                      });
                    }
                  });
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
