import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'package:flutter/material.dart' hide Text;

import '../core/assistant_preview_cards.dart';
import '../core/host_pdf_preview.dart';
import '../core/localized_text.dart';
import '../core/theme.dart';
import '../platform/capabilities.dart';
import '../state/app_state.dart';
import '../state/app_state_scope.dart';
import 'artifact_pdf_page.dart';
import 'workspace_path_actions.dart';

/// 会话页拥有的短生命周期校验缓存；正文重建与虚拟滚动不重复打 Host。
class AssistantPdfPreviewCache {
  static const _maxEntries = 50;
  AssistantPdfPreviewCache({int Function()? nowMs})
    : _nowMs = nowMs ?? (() => DateTime.now().millisecondsSinceEpoch);
  final int Function() _nowMs;
  final _entries =
      <String, ({int createdAt, Future<List<AssistantPdfReference>> future})>{};
  final _homes = <String, Future<String?>>{};
  final _opening = <String>{};

  static String scopeKey(
    AppState app,
    String workspacePath,
    String sessionId,
    String logEpoch,
  ) {
    final bridge = app.bridge;
    final hostKey = bridge == null
        ? 'stub'
        : '${identityHashCode(bridge)}:${bridge.recovered.value}';
    return [
      hostKey,
      '${app.activeWorkspace?['workspaceIdentity'] ?? ''}',
      workspacePath,
      sessionId,
      logEpoch,
    ].join('|');
  }

  Future<String?> hostHome(
    AppState app,
    String workspacePath,
    String scopeKey,
  ) {
    if (app.phase != LinkPhase.online) return Future.value(null);
    final key = '$scopeKey|$workspacePath';
    final existing = _homes[key];
    if (existing != null) return existing;
    late final Future<String?> created;
    created = app
        .hostHomePath()
        .then((home) {
          if (home == null || home.isEmpty) _homes.remove(key);
          return home;
        })
        .catchError((_) {
          _homes.remove(key);
          return null;
        });
    _homes[key] = created;
    if (_homes.length > 20) _homes.remove(_homes.keys.first);
    return created;
  }

  Future<List<AssistantPdfReference>> validate({
    required AppState app,
    required String text,
    required String workspacePath,
    required String sessionId,
    required String logEpoch,
    required Map<String, dynamic>? header,
  }) {
    if (app.phase != LinkPhase.online || workspacePath.trim().isEmpty) {
      return Future.value(const []);
    }
    final scopeKey = AssistantPdfPreviewCache.scopeKey(
      app,
      workspacePath,
      sessionId,
      logEpoch,
    );
    final key = [
      scopeKey,
      header?['rowId'],
      header?['entityId'],
      app.phase.name,
      sha256.convert(utf8.encode(text)).toString(),
    ].join('\u0000');
    final existing = _entries.remove(key);
    if (existing != null && _nowMs() - existing.createdAt < 60 * 1000) {
      _entries[key] = existing;
      return existing.future;
    }
    late final Future<List<AssistantPdfReference>> created;
    created = () async {
      try {
        final needsHome =
            (text.toLowerCase().contains('.pdf') ||
                text.contains('zcode-file-citation')) &&
            (text.contains('~/') || text.contains(r'~\'));
        final home = needsHome
            ? await hostHome(app, workspacePath, scopeKey)
            : null;
        final projection = buildAssistantPdfProjection(
          text,
          workspacePath: workspacePath,
          hostHomePath: home,
        );
        final candidates = projection.candidates;
        if (candidates.isEmpty) return const <AssistantPdfReference>[];
        final response = await app.hostCheckFilesExist([
          for (final candidate in candidates) candidate.path,
        ]);
        final existingPaths = <String>{
          for (final item in response)
            if (item['exists'] == true)
              assistantPdfPathKey('${item['path'] ?? ''}'),
        };
        return visibleAssistantPdfReferences(candidates, existingPaths);
      } catch (_) {
        if (identical(_entries[key]?.future, created)) _entries.remove(key);
        rethrow;
      }
    }();
    _entries[key] = (createdAt: _nowMs(), future: created);
    if (_entries.length > _maxEntries) _entries.remove(_entries.keys.first);
    return created;
  }

  Future<void> open(
    BuildContext context,
    AssistantPdfReference reference,
  ) async {
    if (!_opening.add(reference.dedupeKey)) return;
    try {
      await openAssistantPdfReference(context, reference);
    } finally {
      _opening.remove(reference.dedupeKey);
    }
  }
}

class AssistantPdfPreviewCards extends StatelessWidget {
  const AssistantPdfPreviewCards({
    super.key,
    required this.text,
    required this.workspacePath,
    required this.sessionId,
    required this.logEpoch,
    required this.header,
    required this.cache,
  });

  final String text;
  final String workspacePath;
  final String sessionId;
  final String logEpoch;
  final Map<String, dynamic>? header;
  final AssistantPdfPreviewCache cache;

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final future = cache.validate(
      app: app,
      text: text,
      workspacePath: workspacePath,
      sessionId: sessionId,
      logEpoch: logEpoch,
      header: header,
    );
    return FutureBuilder<List<AssistantPdfReference>>(
      key: ValueKey(text),
      future: future,
      builder: (context, snapshot) {
        final references = snapshot.data;
        if (references == null || references.isEmpty) {
          return const SizedBox.shrink();
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final reference in references)
              AssistantPdfCard(reference: reference, cache: cache),
          ],
        );
      },
    );
  }
}

class AssistantPdfCard extends StatefulWidget {
  const AssistantPdfCard({
    super.key,
    required this.reference,
    required this.cache,
  });
  final AssistantPdfReference reference;
  final AssistantPdfPreviewCache cache;

  @override
  State<AssistantPdfCard> createState() => _AssistantPdfCardState();
}

class _AssistantPdfCardState extends State<AssistantPdfCard> {
  bool _busy = false;

  Future<void> _open() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.cache.open(context, widget.reference);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.reference.fileName;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Semantics(
        container: true,
        button: true,
        enabled: !_busy,
        excludeSemantics: true,
        label: '$name · ${tr('文档 · PDF')} · ${tr('点按预览')}',
        child: Material(
          color: context.colors.card,
          borderRadius: BorderRadius.circular(AppRadius.sm),
          child: InkWell(
            key: ValueKey('assistant-pdf-card-${widget.reference.dedupeKey}'),
            borderRadius: BorderRadius.circular(AppRadius.sm),
            onTap: _busy ? null : _open,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 52, maxWidth: 520),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 24,
                      height: 24,
                      child: _busy
                          ? const CircularProgressIndicator(strokeWidth: 2)
                          : Icon(
                              Icons.picture_as_pdf_outlined,
                              size: 24,
                              color: context.colors.brandAccent,
                            ),
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            name,
                            translate: false,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: AppType.uiCaption,
                              fontWeight: FontWeight.w500,
                              color: context.colors.foreground,
                            ),
                          ),
                          Text(
                            tr('文档 · PDF'),
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: AppType.uiXs,
                              color: context.colors.foregroundSubtlest,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(
                      Icons.chevron_right,
                      size: 18,
                      color: context.colors.foregroundSubtlest,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> openAssistantPdfReference(
  BuildContext context,
  AssistantPdfReference reference,
) async {
  final app = AppStateScope.of(context);
  final messenger = ScaffoldMessenger.of(context);
  void show(String text) => messenger.showSnackBar(
    SnackBar(content: Text(tr(text)), duration: const Duration(seconds: 3)),
  );
  if (app.phase != LinkPhase.online) {
    show('当前未连接电脑，无法预览 PDF');
    return;
  }
  if (!ZpCapabilities.supportsInAppPdfPreview) {
    show('当前设备不支持应用内 PDF 预览，请在电脑端查看');
    return;
  }
  try {
    final bytes = await readHostPdfPreview(
      path: reference.path,
      stat: app.hostFileStat,
      readRange: (path, offset, length) =>
          app.hostFileReadRange(path, offset: offset, length: length),
      legacyRead: app.hostFileLegacyPreview,
    );
    if (!context.mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ArtifactPdfPage(
          title: reference.fileName,
          bytes: bytes,
          // ZPocket 文件下载：聊天里的 PDF 引用此前经路径动作面板「保存到
          // 手机」可达；上游 v1.1.1 改为直读预览后，保存入口随页保留——走
          // 流式落盘（T3），不用内存里的整包预览字节。
          onSave: () {
            if (!context.mounted) return;
            unawaited(saveWorkspaceFileToPhone(context, reference.path));
          },
        ),
      ),
    );
  } on HostPdfReadException catch (error) {
    if (!context.mounted) return;
    switch (error.kind) {
      case HostPdfReadErrorKind.tooLarge:
        show('PDF 超过 16MB，暂不支持应用内预览，可在电脑端查看');
      case HostPdfReadErrorKind.missing:
        show('该 PDF 已不存在或无法读取');
      case HostPdfReadErrorKind.changed:
        show('PDF 在读取期间发生变化，请重试');
      case HostPdfReadErrorKind.invalid:
        show('无法预览 PDF：文件为空或格式无效');
    }
  } catch (_) {
    if (context.mounted) show('PDF 读取失败，请重试或在电脑端查看');
  }
}
