/// Android 系统分享接收载荷（`ACTION_SEND` / `ACTION_SEND_MULTIPLE`）。
///
/// 原生侧已将 `content://` URI 安全拷贝到应用私有缓存目录 `cache/shared_inbox/`，
/// 并限制单文件 ≤20MB、总数 ≤10 个；Dart 侧再次按相同边界做防御性解析与裁剪。
library;

import 'dart:io' show File;

const int kIncomingShareMaxFiles = 10;
const int kIncomingShareMaxFileBytes = 20 * 1024 * 1024;

/// 清洗分享文件名，移除路径分隔符、穿越片段与控制字符。
String sanitizeSharedFileName(String raw) {
  var name = raw.replaceAll(RegExp(r'[\\/\x00-\x1F:*?"<>|]'), '_').trim();
  name = name.replaceAll(RegExp(r'^[. ]+|[. ]+$'), '');
  while (name.contains('..')) {
    name = name.replaceAll('..', '_');
  }
  name = name.replaceAll(RegExp(r'^[. ]+|[. ]+$'), '');
  if (name.isEmpty) return 'shared-file';
  if (name.length > 80) {
    final dot = name.lastIndexOf('.');
    final ext = dot > 0 && name.length - dot <= 12 ? name.substring(dot) : '';
    name = '${name.substring(0, 80 - ext.length)}$ext';
  }
  return name;
}

/// 合并系统分享的标题（subject）与正文（text），避免重复拼接。
String combineShareText({String? subject, String? text}) {
  final s = subject?.trim() ?? '';
  final t = text?.trim() ?? '';
  if (s.isEmpty) return t;
  if (t.isEmpty) return s;
  if (t.contains(s)) return t;
  return '$s\n$t';
}

/// 把分享文本安全追加到目标会话草稿（绝不静默覆盖用户已有草稿）。
String appendSharedDraftText(String existingDraft, String incomingText) {
  final incoming = incomingText.trim();
  if (incoming.isEmpty) return existingDraft;
  if (existingDraft.trim().isEmpty) return incoming;
  return '$existingDraft\n$incoming';
}

/// 是否允许消费待处理分享载荷：必须已完成装载且未处于应用锁锁定态。
bool canConsumeIncomingShare({
  required bool loaded,
  required bool appLocked,
}) => loaded && !appLocked;

/// 安全清理应用私有 `cache/shared_inbox/` 下的已消费或已取消临时文件。
void cleanupSharedInboxFiles(Iterable<IncomingShareFile> files) {
  for (final f in files) {
    if (f.path.contains('shared_inbox')) {
      try {
        final file = File(f.path);
        if (file.existsSync()) file.deleteSync();
      } on Object catch (_) {}
    }
  }
}

class IncomingShareFile {
  final String path;
  final String name;
  final String mime;
  final int size;

  const IncomingShareFile({
    required this.path,
    required this.name,
    required this.mime,
    required this.size,
  });

  String get extension {
    final dot = name.lastIndexOf('.');
    if (dot < 0 || dot + 1 >= name.length) return '';
    return name.substring(dot + 1).toLowerCase();
  }
}

class IncomingSharePayload {
  final String text;
  final List<IncomingShareFile> files;
  final int droppedCount;
  final int oversizedCount;

  const IncomingSharePayload({
    this.text = '',
    this.files = const [],
    this.droppedCount = 0,
    this.oversizedCount = 0,
  });

  bool get isEmpty =>
      text.trim().isEmpty &&
      files.isEmpty &&
      droppedCount == 0 &&
      oversizedCount == 0;

  bool get hasUsableContent => text.trim().isNotEmpty || files.isNotEmpty;

  /// 从原生 `MethodChannel` 传入的 Map 做防御性解析与上限裁剪。
  static IncomingSharePayload? fromRaw(
    dynamic raw, {
    int maxFiles = kIncomingShareMaxFiles,
    int maxFileBytes = kIncomingShareMaxFileBytes,
  }) {
    if (raw is! Map) return null;
    final subject = raw['subject'] is String ? raw['subject'] as String : null;
    final rawText = raw['text'] is String ? raw['text'] as String : null;
    final text = combineShareText(subject: subject, text: rawText);
    var droppedCount = _nonNegInt(raw['droppedCount']);
    var oversizedCount = _nonNegInt(raw['oversizedCount']);
    final files = <IncomingShareFile>[];
    final rawFiles = raw['files'];
    if (rawFiles is List) {
      for (final item in rawFiles) {
        if (item is! Map) continue;
        final path = '${item['path'] ?? ''}'.trim();
        if (path.isEmpty) continue;
        final size = _nonNegInt(item['size']);
        if (size > maxFileBytes) {
          oversizedCount++;
          continue;
        }
        if (files.length >= maxFiles) {
          droppedCount++;
          continue;
        }
        final rawName = '${item['name'] ?? ''}'.trim();
        final mime = '${item['mime'] ?? ''}'.trim();
        files.add(
          IncomingShareFile(
            path: path,
            name: sanitizeSharedFileName(rawName),
            mime: mime.isEmpty ? 'application/octet-stream' : mime,
            size: size,
          ),
        );
      }
    }
    final payload = IncomingSharePayload(
      text: text,
      files: List<IncomingShareFile>.unmodifiable(files),
      droppedCount: droppedCount,
      oversizedCount: oversizedCount,
    );
    return payload.isEmpty ? null : payload;
  }

  static int _nonNegInt(dynamic v) {
    if (v is int) return v < 0 ? 0 : v;
    if (v is num) {
      final n = v.toInt();
      return n < 0 ? 0 : n;
    }
    return 0;
  }
}
