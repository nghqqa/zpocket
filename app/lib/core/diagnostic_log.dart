import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart' show DebugPrintCallback, debugPrint, debugPrintThrottled, visibleForTesting;

/// 诊断日志内存环形缓冲（零落盘、零遥测）：
/// 在 `main()` 初始化阶段包装 `debugPrint`，自动捕获 `[protocol-drift]`、
/// `[v4]`、`[app]`、`[usage-reset]`、`[notify]`、`[frame-watchdog]` 等日志。
/// 导出前经 [redactDiagnosticLine] 强制脱敏。
class DiagnosticHeaderInfo {
  final String? appVersion;
  final String? buildNumber;
  final String? osVersion;
  final String? connectionMode;
  final String? desktopVersion;

  const DiagnosticHeaderInfo({
    this.appVersion,
    this.buildNumber,
    this.osVersion,
    this.connectionMode,
    this.desktopVersion,
  });
}

class _LogEntry {
  final String line;
  final int byteLength;

  const _LogEntry(this.line, this.byteLength);
}

final RegExp _bearerRe = RegExp(
  r'Bearer\s+[A-Za-z0-9._~+/=-]+',
  caseSensitive: false,
);
final RegExp _jwtRe = RegExp(
  r'eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+',
);
final RegExp _querySecretRe = RegExp(
  r'([?&](?:token|jwt|access_token|refresh_token|id_token|secret|api_key|apikey|key|code|session|session_id|password|passwd|auth|signature|sig)=)([^&#\s"'')]+)',
  caseSensitive: false,
);
final RegExp _jsonSecretRe = RegExp(
  r'("(?:token|jwt|access_token|refresh_token|id_token|secret|api_key|apiKey|apikey|password|passwd|authorization|session_token)"\s*:\s*")([^"]+)(")',
  caseSensitive: false,
);
final RegExp _kvSecretRe = RegExp(
  r'\b((?:api[_-]?key|access[_-]?token|refresh[_-]?token|id[_-]?token|password|passwd|secret|client_secret|account_jwt|token|jwt)\s*[:=]\s*)(?!\[REDACTED\])([^\s,;}"'']+)',
  caseSensitive: false,
);
final RegExp _apiKeyPrefixRe = RegExp(
  r'\b(?:sk|tp)-[A-Za-z0-9_-]{8,}\b',
);
final RegExp _winUserPathRe = RegExp(
  r'([A-Za-z]:\\+Users\\+)([^\\/\s"'':*?<>|]+)',
  caseSensitive: false,
);
final RegExp _winUserPathSlashRe = RegExp(
  r'([A-Za-z]:/+Users/+)([^\\/\s"'':*?<>|]+)',
  caseSensitive: false,
);
final RegExp _macUserPathRe = RegExp(
  r'(/Users/)([^/\s"'']+)',
);
final RegExp _linuxUserPathRe = RegExp(
  r'(/home/)([^/\s"'']+)',
);
final RegExp _emailRe = RegExp(
  r'[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}',
);
final RegExp _cnMobileRe = RegExp(
  r'(?<!\d)(?:\+?86[- ]?)?1[3-9]\d{9}(?!\d)',
);
final RegExp _uuidRe = RegExp(
  r'\b[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}\b',
);
final RegExp _longHexIdRe = RegExp(
  r'(?<![0-9a-fA-F])[0-9a-fA-F]{24,}(?![0-9a-fA-F])',
);
final RegExp _deviceIdKvRe = RegExp(
  r'(\b(?:deviceSid|device_id|deviceId|sid)\s*[:=]\s*"?)(?!\[REDACTED\])([A-Za-z0-9_-]{12,})',
  caseSensitive: false,
);

/// 单行诊断日志强制脱敏纯函数。
/// 保留日志标签、错误码、时间戳等排障信息，移除凭据、密钥、路径用户名、
/// 邮箱、手机号与长设备 ID。
String redactDiagnosticLine(String input) {
  var out = input;
  out = out.replaceAll(_bearerRe, 'Bearer [REDACTED]');
  out = out.replaceAll(_jwtRe, '[REDACTED]');
  out = out.replaceAllMapped(
    _querySecretRe,
    (m) => '${m.group(1)}[REDACTED]',
  );
  out = out.replaceAllMapped(
    _jsonSecretRe,
    (m) => '${m.group(1)}[REDACTED]${m.group(3)}',
  );
  out = out.replaceAllMapped(
    _kvSecretRe,
    (m) => '${m.group(1)}[REDACTED]',
  );
  out = out.replaceAll(_apiKeyPrefixRe, '[REDACTED]');
  out = out.replaceAllMapped(
    _winUserPathRe,
    (m) => '${m.group(1)}[REDACTED]',
  );
  out = out.replaceAllMapped(
    _winUserPathSlashRe,
    (m) => '${m.group(1)}[REDACTED]',
  );
  out = out.replaceAllMapped(
    _macUserPathRe,
    (m) => '${m.group(1)}[REDACTED]',
  );
  out = out.replaceAllMapped(
    _linuxUserPathRe,
    (m) => '${m.group(1)}[REDACTED]',
  );
  out = out.replaceAll(_emailRe, '[REDACTED]');
  out = out.replaceAll(_cnMobileRe, '[REDACTED]');
  out = out.replaceAll(_uuidRe, '[REDACTED]');
  out = out.replaceAll(_longHexIdRe, '[REDACTED]');
  out = out.replaceAllMapped(
    _deviceIdKvRe,
    (m) => '${m.group(1)}[REDACTED]',
  );
  return out;
}

/// 生成导出文件名：`zpocket-diag-YYYYMMDD-HHmmss.log`。
String formatDiagnosticLogFileName(DateTime now) {
  String two(int v) => v.toString().padLeft(2, '0');
  return 'zpocket-diag-'
      '${now.year.toString().padLeft(4, '0')}${two(now.month)}${two(now.day)}-'
      '${two(now.hour)}${two(now.minute)}${two(now.second)}.log';
}

String _formatEntryTimestamp(DateTime now) {
  String two(int v) => v.toString().padLeft(2, '0');
  String three(int v) => v.toString().padLeft(3, '0');
  return '${two(now.hour)}:${two(now.minute)}:${two(now.second)}.${three(now.millisecond)}';
}

/// 纯内存有界环形日志缓冲。
class DiagnosticLogBuffer {
  static const int defaultMaxEntries = 800;
  static const int defaultMaxBytes = 256 * 1024;

  static final DiagnosticLogBuffer instance = DiagnosticLogBuffer();
  static bool _hookInstalled = false;

  final int maxEntries;
  final int maxBytes;
  final Queue<_LogEntry> _entries = Queue<_LogEntry>();
  int _totalBytes = 0;

  DiagnosticLogBuffer({
    this.maxEntries = defaultMaxEntries,
    this.maxBytes = defaultMaxBytes,
  });

  int get length => _entries.length;
  int get byteSize => _totalBytes;

  List<String> get entries =>
      List<String>.unmodifiable(_entries.map((e) => e.line));

  /// 包装 `debugPrint`（幂等）：先写入内存环形缓冲，再透传原实现。
  static void installDebugPrintHook() {
    if (_hookInstalled) return;
    _hookInstalled = true;
    final DebugPrintCallback previous = debugPrint;
    debugPrint = (String? message, {int? wrapWidth}) {
      if (message != null && message.isNotEmpty) {
        instance.record(message);
      }
      if (identical(previous, debugPrint)) {
        debugPrintThrottled(message, wrapWidth: wrapWidth);
      } else {
        previous(message, wrapWidth: wrapWidth);
      }
    };
  }

  @visibleForTesting
  static void resetHookFlagForTest() {
    _hookInstalled = false;
  }

  void record(String message, {DateTime? now}) {
    if (maxEntries <= 0 || maxBytes <= 0) return;
    final ts = _formatEntryTimestamp(now ?? DateTime.now());
    final lines = message.split('\n');
    for (final rawLine in lines) {
      var line = '[$ts] $rawLine';
      var encoded = utf8.encode(line);
      if (encoded.length > maxBytes) {
        final suffix = '...[truncated]';
        final suffixLen = utf8.encode(suffix).length;
        final keepBytes = maxBytes > suffixLen ? maxBytes - suffixLen : 0;
        line = '${utf8.decode(encoded.sublist(0, keepBytes), allowMalformed: true)}$suffix';
        encoded = utf8.encode(line);
      }
      _entries.addLast(_LogEntry(line, encoded.length));
      _totalBytes += encoded.length;
      while (_entries.length > maxEntries || _totalBytes > maxBytes) {
        final removed = _entries.removeFirst();
        _totalBytes -= removed.byteLength;
      }
    }
  }

  void clear() {
    _entries.clear();
    _totalBytes = 0;
  }

  /// 生成已脱敏的导出日志文本（含基础运行元信息头）。
  String exportText({
    DiagnosticHeaderInfo header = const DiagnosticHeaderInfo(),
    DateTime? exportedAt,
  }) {
    final ts = (exportedAt ?? DateTime.now()).toIso8601String();
    final version = _safeHeaderValue(header.appVersion, fallback: 'unknown');
    final build = _safeHeaderValue(header.buildNumber, fallback: 'unknown');
    final os = _safeHeaderValue(header.osVersion, fallback: 'unknown');
    final mode = _safeHeaderValue(header.connectionMode, fallback: 'unknown');
    final desktop = _safeHeaderValue(header.desktopVersion, fallback: 'unknown');

    final sb = StringBuffer()
      ..writeln('# ZPocket Diagnostic Log (redacted, in-memory only)')
      ..writeln('exportedAt: $ts')
      ..writeln('appVersion: $version')
      ..writeln('buildNumber: $build')
      ..writeln('osVersion: $os')
      ..writeln('connectionMode: $mode')
      ..writeln('desktopVersion: $desktop')
      ..writeln('entries: ${_entries.length}')
      ..writeln('---');
    for (final entry in _entries) {
      sb.writeln(redactDiagnosticLine(entry.line));
    }
    return sb.toString();
  }

  String _safeHeaderValue(String? raw, {required String fallback}) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty) return fallback;
    return redactDiagnosticLine(trimmed.replaceAll(RegExp(r'[\r\n]+'), ' '));
  }
}
