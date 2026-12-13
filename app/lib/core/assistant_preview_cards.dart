/// Agent 正文中的 PDF 文件引用与预览卡候选。
///
/// 只依赖纯 Dart，卡片是否存在、是否可读由 Host fileService 另行裁决。
library;

import 'dart:convert';

const _candidateLimit = 15;
const _visibleLimit = 10;

class AssistantPdfReference {
  const AssistantPdfReference({
    required this.rawPath,
    required this.path,
    required this.start,
    required this.end,
    required this.fromCitation,
  });

  final String rawPath;
  final String path;
  final int start;
  final int end;
  final bool fromCitation;

  String get fileName {
    final parts = path.split('/').where((part) => part.isNotEmpty).toList();
    return parts.isEmpty ? path : parts.last;
  }

  String get dedupeKey => assistantPdfPathKey(path);
}

String assistantPdfPathKey(String path) {
  final normalized = path.replaceAll('\\', '/');
  final windows =
      RegExp(r'^[A-Za-z]:/').hasMatch(normalized) ||
      normalized.startsWith('//');
  return windows ? normalized.toLowerCase() : normalized;
}

class AssistantPdfProjection {
  const AssistantPdfProjection({
    required this.visibleText,
    required this.plainText,
    required this.candidates,
  });

  final String visibleText;
  final String plainText;
  final List<AssistantPdfReference> candidates;
}

class _CitationDirective {
  const _CitationDirective({
    required this.start,
    required this.end,
    required this.path,
    required this.artifactKind,
  });

  final int start;
  final int end;
  final String? path;
  final String? artifactKind;
}

class _Quote {
  const _Quote(this.open, this.close);
  final String open;
  final String close;
}

final _directiveStart = RegExp(r'(?<!:):{1,3}zcode-file-citation\s*\{');
final _markdownLink = RegExp(
  r'\[[^\]\n]*\]\((<[^>\n]*>|(?:[^()\n]|\([^()\n]*\))+)\)',
);
final _fileUrl = RegExp(
  r'\bfile:\/\/[^\s<>()\]`"\x27*“”‘’，。！？；：、]+',
  caseSensitive: false,
);
final _delimitedPath = RegExp(
  r'([`"\x27“”‘’])([^`"\x27“”‘’\r\n]+?\.pdf(?::\d+(?::\d+)?)?)([`"\x27“”‘’])',
  caseSensitive: false,
  unicode: true,
);
final _plainPath = RegExp(
  r'(?:^|[\s("\x27`“”‘’,.;:!?，。！？；：、])((?:(?:\.{1,2}[\\/]|[a-zA-Z]:[\\/]|\/|[\p{L}\p{N}\p{M}\p{S}_.@()-]+[\\/])[\p{L}\p{N}\p{M}\p{S}_.@() -]+?(?:[\\/][\p{L}\p{N}\p{M}\p{S}_.@() -]+?)*|[\p{L}\p{N}\p{M}\p{S}_.@()-]+)\.pdf(?::\d+(?::\d+)?)?)(?=$|[\s)"\x27`“”‘’,.;:!?，。！？；：、])',
  caseSensitive: false,
  unicode: true,
);

/// 把正文中的 file citation 投影为文件链接，并提取 PDF 卡片候选。
AssistantPdfProjection buildAssistantPdfProjection(
  String text, {
  required String workspacePath,
  String? hostHomePath,
  bool streaming = false,
}) {
  final lower = text.toLowerCase();
  final possiblePrefix =
      streaming &&
      RegExp(r':{1,3}[a-z-]*$', caseSensitive: false).hasMatch(text);
  if (!lower.contains('.pdf') &&
      !text.contains('zcode-file-citation') &&
      !text.contains('file://') &&
      !possiblePrefix) {
    return AssistantPdfProjection(
      visibleText: text,
      plainText: text,
      candidates: const [],
    );
  }
  final visibleSource = streaming ? _hideUnclosedCitationTail(text) : text;
  final codeRanges = assistantMarkdownCodeRanges(visibleSource);
  final directives = _extractCitations(visibleSource, codeRanges);
  final protectedRanges = <List<int>>[
    ...codeRanges,
    if (!streaming) ..._citationLikeRanges(visibleSource),
  ];
  final candidates = <AssistantPdfReference>[];

  if (!streaming) {
    for (final directive in directives) {
      final rawPath = directive.path;
      if (rawPath == null) continue;
      final path = _resolvePath(
        rawPath,
        workspacePath: workspacePath,
        hostHomePath: hostHomePath,
      );
      if (path == null || !_isPdf(path)) continue;
      if (directive.artifactKind != null) continue;
      candidates.add(
        AssistantPdfReference(
          rawPath: rawPath,
          path: path,
          start: directive.start,
          end: directive.end,
          fromCitation: true,
        ),
      );
    }

    void addGeneric(
      String rawPath,
      int start,
      int end, {
      bool allowHome = false,
    }) {
      if (_overlaps(start, end, protectedRanges)) return;
      protectedRanges.add([start, end]);
      if (!allowHome &&
          (rawPath.startsWith('~/') || rawPath.startsWith('~\\'))) {
        return;
      }
      final path = _resolvePath(
        rawPath,
        workspacePath: workspacePath,
        hostHomePath: hostHomePath,
      );
      if (path == null || !_isPdf(path)) return;
      candidates.add(
        AssistantPdfReference(
          rawPath: rawPath,
          path: path,
          start: start,
          end: end,
          fromCitation: false,
        ),
      );
    }

    for (final match in _markdownLink.allMatches(visibleSource)) {
      final raw = _normalizeMarkdownHref(match.group(1) ?? '');
      addGeneric(raw, match.start, match.end, allowHome: true);
    }
    for (final match in _fileUrl.allMatches(visibleSource)) {
      final raw = _cleanPath(match.group(0) ?? '');
      addGeneric(raw, match.start, match.end);
    }
    for (final match in _delimitedPath.allMatches(visibleSource)) {
      final raw = (match.group(2) ?? '').trim();
      if (!_balancedQuotes(match.group(1) ?? '', match.group(3) ?? '')) {
        protectedRanges.add([match.start, match.end]);
        continue;
      }
      final full = match.group(0) ?? raw;
      final offset = full.indexOf(raw);
      addGeneric(
        raw,
        match.start + (offset < 0 ? 0 : offset),
        match.end,
        allowHome: true,
      );
    }
    for (final match in _plainPath.allMatches(visibleSource)) {
      final raw = match.group(1) ?? '';
      final full = match.group(0) ?? raw;
      final start = match.start + full.lastIndexOf(raw);
      final end = start + raw.length;
      var beforeIndex = start - 1;
      while (beforeIndex >= 0 &&
          RegExp(r'\s').hasMatch(visibleSource[beforeIndex])) {
        beforeIndex--;
      }
      var afterIndex = end;
      while (afterIndex < visibleSource.length &&
          RegExp(r'\s').hasMatch(visibleSource[afterIndex])) {
        afterIndex++;
      }
      final before = beforeIndex >= 0 ? visibleSource[beforeIndex] : '';
      final after = afterIndex < visibleSource.length
          ? visibleSource[afterIndex]
          : '';
      if (_isQuoteCharacter(before) || _isQuoteCharacter(after)) {
        if (!_balancedQuotes(before, after)) {
          protectedRanges.add([start, end]);
          continue;
        }
      }
      addGeneric(raw, start, end);
    }
  }

  candidates.sort((left, right) => right.start.compareTo(left.start));
  final seen = <String>{};
  final ordered = <AssistantPdfReference>[];
  for (final candidate in candidates) {
    if (!seen.add(candidate.dedupeKey)) continue;
    ordered.add(candidate);
    if (ordered.length == _candidateLimit) break;
  }

  var visibleText = visibleSource;
  var plainText = visibleSource;
  for (final directive in directives.reversed) {
    final rawPath = directive.path;
    if (rawPath == null) continue;
    final resolved = _resolvePath(
      rawPath,
      workspacePath: workspacePath,
      hostHomePath: hostHomePath,
    );
    final leafSource = (resolved ?? _cleanPath(rawPath))
        .replaceAll('\\', '/')
        .split('/')
        .where((part) => part.isNotEmpty)
        .toList();
    final name = leafSource.isEmpty ? rawPath : leafSource.last;
    final label = name.replaceAll('[', r'\[').replaceAll(']', r'\]');
    final replacement = resolved == null || !_isPdf(resolved)
        ? label
        : '[$label](<$resolved>)';
    visibleText = visibleText.replaceRange(
      directive.start,
      directive.end,
      replacement,
    );
    plainText = plainText.replaceRange(directive.start, directive.end, label);
  }
  return AssistantPdfProjection(
    visibleText: visibleText,
    plainText: plainText,
    candidates: ordered,
  );
}

AssistantPdfReference? resolveAssistantPdfReference(
  String rawPath, {
  required String workspacePath,
  String? hostHomePath,
}) {
  final path = _resolvePath(
    rawPath,
    workspacePath: workspacePath,
    hostHomePath: hostHomePath,
  );
  if (path == null || !_isPdf(path)) return null;
  return AssistantPdfReference(
    rawPath: rawPath,
    path: path,
    start: 0,
    end: 0,
    fromCitation: false,
  );
}

/// Host 存在性校验后的可见卡片；输入不得超过官方 15 个候选窗口。
List<AssistantPdfReference> visibleAssistantPdfReferences(
  List<AssistantPdfReference> candidates,
  Set<String> existingPaths,
) {
  final visible = <AssistantPdfReference>[];
  for (final candidate in candidates.take(_candidateLimit)) {
    if (!existingPaths.contains(candidate.dedupeKey)) continue;
    visible.add(candidate);
    if (visible.length == _visibleLimit) break;
  }
  return visible;
}

String _normalizeMarkdownHref(String source) {
  var href = source.trim();
  if (href.startsWith('<')) {
    final end = href.indexOf('>');
    if (end > 0) href = href.substring(1, end);
  } else {
    final titled = RegExp(r'''^(\S+)\s+(?:"[^"]*"|'[^']*')$''')
        .firstMatch(href);
    if (titled != null) href = titled.group(1)!;
  }
  return _stripBalancedQuotes(href);
}

const _commonUnixRootSegments = <String>{
  'Applications',
  'Library',
  'System',
  'Users',
  'Volumes',
  'bin',
  'boot',
  'dev',
  'etc',
  'home',
  'lib',
  'lib64',
  'media',
  'mnt',
  'opt',
  'private',
  'proc',
  'root',
  'run',
  'sbin',
  'srv',
  'sys',
  'tmp',
  'usr',
  'var',
};

String _cleanPath(String value) => value
    .trim()
    .replaceAll(RegExp(r'[.,;!?，。！？；：、]+$'), '')
    .replaceAll(RegExp(r'#L\d+(?:-L?\d+)?$', caseSensitive: false), '')
    .replaceAll(RegExp(r':\d+(?::\d+)?(?:-\d+)?(?:,\d+(?:-\d+)?)*$'), '');

bool isAssistantPdfFilePath(String path) =>
    _cleanPath(path).toLowerCase().endsWith('.pdf');

bool _isPdf(String path) => isAssistantPdfFilePath(path);

bool _isQuoteCharacter(String value) =>
    value == '"' ||
    value == "'" ||
    value == '`' ||
    value == '“' ||
    value == '”' ||
    value == '‘' ||
    value == '’';

bool _isInsideWorkspaceRoot(String path, String workspacePath) {
  final normalized = path.replaceAll('\\', '/').replaceAll(RegExp(r'/+$'), '');
  final root = workspacePath
      .replaceAll('\\', '/')
      .replaceAll(RegExp(r'/+$'), '');
  return normalized == root || normalized.startsWith('$root/');
}

String _decodeFilePathUriEscapes(String value) {
  if (!value.contains('%')) return value;
  // Uri.decodeFull 会把未编码的中文判成非法 URI 并整串拒绝；文件路径里
  // “中文 + %20”是真实形态，必须逐段解码而不是整串校验。
  final bytes = <int>[];
  final raw = StringBuffer();
  void flushRaw() {
    if (raw.isEmpty) return;
    bytes.addAll(utf8.encode(raw.toString()));
    raw.clear();
  }

  var index = 0;
  while (index < value.length) {
    final character = value[index];
    if (character != '%') {
      raw.write(character);
      index++;
      continue;
    }
    if (index + 2 >= value.length) {
      raw.write(character);
      index++;
      continue;
    }
    final byte = int.tryParse(value.substring(index + 1, index + 3), radix: 16);
    if (byte == null) {
      raw.write(character);
      index++;
      continue;
    }
    flushRaw();
    if (byte == 0x2F || byte == 0x5C) {
      // 保留路径分隔符的转义形态，避免 %2F 被当成目录分隔符。
      bytes.addAll(ascii.encode(value.substring(index, index + 3)));
    } else {
      bytes.add(byte);
    }
    index += 3;
  }
  flushRaw();
  try {
    return utf8.decode(bytes, allowMalformed: true);
  } on Object {
    return value;
  }
}

String _stripBalancedQuotes(String value) {
  if (value.length < 2) return value;
  final first = value[0];
  final last = value[value.length - 1];
  return _balancedQuotes(first, last)
      ? value.substring(1, value.length - 1)
      : value;
}

bool _balancedQuotes(String open, String close) =>
    (open == '"' && close == '"') ||
    (open == "'" && close == "'") ||
    (open == '`' && close == '`') ||
    (open == '“' && close == '”') ||
    (open == '‘' && close == '’');

Quote? _quoteAt(String character) {
  if (character == '"' || character == "'") {
    return _Quote(character, character);
  }
  if (character == '“') return const _Quote('“', '”');
  if (character == '‘') return const _Quote('‘', '’');
  return null;
}

// Alias keeps the parser call sites terse without exposing quote internals.
typedef Quote = _Quote;

List<List<int>> _citationLikeRanges(String source) {
  final ranges = <List<int>>[];
  final pattern = RegExp(r'(?<!:):+zcode-file-citation\s*\{');
  for (final match in pattern.allMatches(source)) {
    final openBrace = source.indexOf('{', match.start);
    if (openBrace < 0) continue;
    final close = _directiveClose(source, openBrace);
    final newline = source.indexOf('\n', openBrace + 1);
    final end = close >= 0
        ? close + 1
        : (newline < 0 ? source.length : newline);
    ranges.add([match.start, end]);
  }
  return ranges;
}

List<_CitationDirective> _extractCitations(
  String source,
  List<List<int>> codeRanges,
) {
  final directives = <_CitationDirective>[];
  var consumedUntil = 0;
  for (final match in _directiveStart.allMatches(source)) {
    final start = match.start;
    if (start < consumedUntil || _overlaps(start, match.end, codeRanges)) {
      continue;
    }
    final openBrace = source.indexOf('{', start);
    if (openBrace < 0) continue;
    final closeBrace = _directiveClose(source, openBrace);
    if (closeBrace < 0) continue;
    final end = closeBrace + 1;
    consumedUntil = end;
    final parameters = _directiveParameters(
      source.substring(openBrace + 1, closeBrace),
    );
    if (parameters == null) continue;
    final path = parameters['path']?.trim();
    directives.add(
      _CitationDirective(
        start: start,
        end: end,
        path: path == null || path.isEmpty ? null : path,
        artifactKind: parameters['artifact_kind'],
      ),
    );
  }
  return directives;
}

int _directiveClose(String source, int openBrace) {
  _Quote? quote;
  var escaped = false;
  for (var index = openBrace + 1; index < source.length; index++) {
    final character = source[index];
    if (quote != null) {
      if (quote.open != quote.close && character == '\n') return -1;
      if (escaped) {
        escaped = false;
      } else if (character == '\\') {
        escaped = true;
      } else if (character == quote.close) {
        quote = null;
      }
      continue;
    }
    final nextQuote = _quoteAt(character);
    if (nextQuote != null) {
      quote = nextQuote;
    } else if (character == '}') {
      return index;
    }
  }
  return -1;
}

Map<String, String>? _directiveParameters(String source) {
  final result = <String, String>{};
  var index = 0;
  while (index < source.length) {
    while (index < source.length && RegExp(r'[\s,]').hasMatch(source[index])) {
      index++;
    }
    if (index >= source.length) return result;
    final nameMatch = RegExp(r'^[a-zA-Z_][a-zA-Z\d_-]*')
        .firstMatch(source.substring(index));
    if (nameMatch == null) return null;
    final name = nameMatch.group(0)!;
    index += name.length;
    while (index < source.length && RegExp(r'\s').hasMatch(source[index])) {
      index++;
    }
    if (index >= source.length || source[index] != '=') return null;
    index++;
    while (index < source.length && RegExp(r'\s').hasMatch(source[index])) {
      index++;
    }
    if (index >= source.length) return null;

    String value;
    final quote = _quoteAt(source[index]);
    if (quote != null) {
      final parsed = _quotedValue(source, index, quote);
      if (parsed == null) return null;
      value = parsed.$1;
      index = parsed.$2;
    } else {
      final start = index;
      while (index < source.length &&
          !RegExp(r'[\s,]').hasMatch(source[index])) {
        index++;
      }
      value = source.substring(start, index);
      if (value.isEmpty) return null;
    }
    if (index < source.length && !RegExp(r'[\s,]').hasMatch(source[index])) {
      return null;
    }
    result[name] = value;
  }
  return result;
}

(String, int)? _quotedValue(String source, int start, _Quote quote) {
  final buffer = StringBuffer();
  var index = start + 1;
  while (index < source.length) {
    final character = source[index];
    if (character == quote.close) return (buffer.toString(), index + 1);
    if (character == '\\' && index + 1 < source.length) {
      final escaped = source[index + 1];
      if (escaped == quote.open || escaped == quote.close || escaped == '\\') {
        buffer.write(escaped);
      } else {
        buffer
          ..write('\\')
          ..write(escaped);
      }
      index += 2;
      continue;
    }
    buffer.write(character);
    index++;
  }
  return null;
}

String? _resolvePath(
  String rawPath, {
  required String workspacePath,
  String? hostHomePath,
}) {
  var value = _stripBalancedQuotes(rawPath.trim());
  if (value.isEmpty ||
      value.startsWith('http://') ||
      value.startsWith('https://')) {
    return null;
  }
  if (RegExp(r'^file:\/\/', caseSensitive: false).hasMatch(value)) {
    return _fileUrlPath(value);
  }
  value = _cleanPath(_decodeFilePathUriEscapes(value));
  if (RegExp(r'^~(?:[\\/]|[^\\/]+[\\/])').hasMatch(value)) {
    final home = hostHomePath?.trim();
    if (home == null || home.isEmpty || !value.startsWith('~/')) {
      if (home == null || home.isEmpty || !value.startsWith('~\\')) {
        if (!RegExp(r'^~[\\/]').hasMatch(value)) return null;
      }
    }
    if (home == null || home.isEmpty) return null;
    return _joinRelative(home, value.substring(2));
  }
  if (value.startsWith('/') &&
      !value.startsWith('//') &&
      !RegExp(r'^/[A-Za-z]:/').hasMatch(value)) {
    final first = value.substring(1).split('/').first;
    if (!_commonUnixRootSegments.contains(first) &&
        !_isInsideWorkspaceRoot(value, workspacePath)) {
      return _joinRelative(workspacePath, value.substring(1));
    }
  }
  if (_absoluteParts(value) != null) return _normalizeAbsolute(value);
  return _joinRelative(workspacePath, value);
}

String? _fileUrlPath(String value) {
  try {
    final uri = Uri.parse(value);
    if (uri.scheme.toLowerCase() != 'file') return null;
    var path = Uri.decodeFull(uri.path);
    if (RegExp(r'^/[A-Za-z]:/').hasMatch(path)) path = path.substring(1);
    if (uri.host.isNotEmpty && uri.host != 'localhost') {
      path = '//${uri.host}$path';
    }
    return _normalizeAbsolute(path);
  } catch (_) {
    return null;
  }
}

({String prefix, List<String> segments, int rootDepth})? _absoluteParts(
  String value,
) {
  final path = value.replaceAll('\\', '/');
  if (RegExp(r'^[A-Za-z]:/').hasMatch(path)) {
    return (
      prefix: '${path.substring(0, 2)}/',
      segments: path
          .substring(3)
          .split('/')
          .where((e) => e.isNotEmpty)
          .toList(),
      rootDepth: 0,
    );
  }
  if (path.startsWith('//')) {
    return (
      prefix: '//',
      segments: path
          .substring(2)
          .split('/')
          .where((e) => e.isNotEmpty)
          .toList(),
      rootDepth: 2,
    );
  }
  if (path.startsWith('/')) {
    return (
      prefix: '/',
      segments: path
          .substring(1)
          .split('/')
          .where((e) => e.isNotEmpty)
          .toList(),
      rootDepth: 0,
    );
  }
  if (RegExp(r'^/[A-Za-z]:/').hasMatch(path)) {
    return _absoluteParts(path.substring(1));
  }
  return null;
}

String _joinParts(String prefix, List<String> segments) {
  if (segments.isEmpty) return prefix;
  if (prefix == '/' || prefix == '//') return '$prefix${segments.join('/')}';
  return '$prefix${segments.join('/')}';
}

String? _normalizeAbsolute(String value) {
  final parts = _absoluteParts(value);
  if (parts == null) return null;
  final segments = <String>[...parts.segments];
  for (var index = 0; index < segments.length;) {
    final segment = segments[index];
    if (segment == '.') {
      segments.removeAt(index);
      continue;
    }
    if (segment == '..') {
      // UNC 的 server/share 是根的一部分，不能借 `..` 把共享名吃掉。
      if (index <= parts.rootDepth) return null;
      segments.removeRange(index - 1, index + 1);
      index--;
      continue;
    }
    index++;
  }
  if (segments.length < parts.rootDepth) return null;
  return _joinParts(parts.prefix, segments);
}

String? _joinRelative(String workspacePath, String rawPath) {
  final base = _absoluteParts(workspacePath);
  if (base == null) return null;
  final segments = <String>[...base.segments];
  final baseDepth = segments.length;
  for (final segment in rawPath.replaceAll('\\', '/').split('/')) {
    if (segment.isEmpty || segment == '.') continue;
    if (segment == '..') {
      if (segments.length <= baseDepth) return null;
      segments.removeLast();
      continue;
    }
    segments.add(segment);
  }
  return _joinParts(base.prefix, segments);
}

bool _overlaps(int start, int end, List<List<int>> ranges) =>
    ranges.any((range) => start < range[1] && end > range[0]);

List<List<int>> assistantMarkdownCodeRanges(String source) {
  if (!source.contains('`') &&
      !source.contains('~') &&
      !RegExp(
        r'<(?:code|pre)(?:\s|>)',
        caseSensitive: false,
      ).hasMatch(source)) {
    return const [];
  }
  final ranges = <List<int>>[];
  for (final match in RegExp(
    r'<(code|pre)(?:\s[^>]*)?>[\s\S]*?</\1\s*>',
    caseSensitive: false,
  ).allMatches(source)) {
    ranges.add([match.start, match.end]);
  }
  var fenceStart = -1;
  var fenceCharacter = '';
  var fenceLength = 0;
  var lineStart = 0;
  while (lineStart < source.length) {
    final newline = source.indexOf('\n', lineStart);
    final lineEnd = newline < 0 ? source.length : newline + 1;
    final line = source.substring(
      lineStart,
      newline < 0 ? source.length : newline,
    );
    final marker = RegExp(r'^ {0,3}(`{3,}|~{3,})').firstMatch(line)?.group(1);
    if (marker != null) {
      if (fenceStart < 0) {
        fenceStart = lineStart;
        fenceCharacter = marker[0];
        fenceLength = marker.length;
      } else if (marker[0] == fenceCharacter && marker.length >= fenceLength) {
        ranges.add([fenceStart, lineEnd]);
        fenceStart = -1;
      }
    }
    lineStart = lineEnd;
  }
  if (fenceStart >= 0) ranges.add([fenceStart, source.length]);
  for (var index = 0; index < source.length; index++) {
    if (source[index] != '`' || _overlaps(index, index + 1, ranges)) continue;
    var length = 1;
    while (index + length < source.length && source[index + length] == '`') {
      length++;
    }
    final marker = '`' * length;
    final close = source.indexOf(marker, index + length);
    if (close >= 0) {
      ranges.add([index, close + length]);
      index = close + length - 1;
    }
  }
  ranges.sort((left, right) => left[0].compareTo(right[0]));
  final merged = <List<int>>[];
  for (final range in ranges) {
    final last = merged.isEmpty ? null : merged.last;
    if (last != null && range[0] <= last[1]) {
      last[1] = range[1] > last[1] ? range[1] : last[1];
    } else {
      merged.add([range[0], range[1]]);
    }
  }
  return merged;
}

String _hideUnclosedCitationTail(String source) {
  final codeRanges = assistantMarkdownCodeRanges(source);
  for (final match in _directiveStart.allMatches(source)) {
    if (_overlaps(match.start, match.end, codeRanges)) continue;
    final openBrace = source.indexOf('{', match.start);
    if (openBrace < 0 || _directiveClose(source, openBrace) >= 0) continue;
    final tail = source.substring(openBrace + 1);
    _Quote? quote;
    var escaped = false;
    var brokenSmartQuote = false;
    for (var index = 0; index < tail.length; index++) {
      final character = tail[index];
      final current = quote;
      if (current != null) {
        if (current.open != current.close && character == '\n') {
          brokenSmartQuote = true;
          break;
        }
        if (escaped) {
          escaped = false;
        } else if (character == '\\') {
          escaped = true;
        } else if (character == current.close) {
          quote = null;
        }
      } else {
        quote = _quoteAt(character);
      }
    }
    final parameterPrefix =
        !brokenSmartQuote &&
        (_directiveParameters(tail) != null ||
            quote != null ||
            RegExp(r'(?:^|[\s,])[a-zA-Z_][a-zA-Z\d_-]*\s*(?:=\s*)?$')
                .hasMatch(tail));
    if (parameterPrefix) return source.substring(0, match.start);
  }
  for (var index = source.length - 1; index >= 0; index--) {
    if (source[index] != ':' || (index > 0 && source[index - 1] == ':')) {
      continue;
    }
    if (_overlaps(index, index + 1, codeRanges)) continue;
    final suffix = source.substring(index);
    const name = 'zcode-file-citation';
    final single = ':$name';
    final canonical = '::$name';
    final triple = ':::$name';
    final matches =
        (suffix.length >= 2 && canonical.startsWith(suffix)) ||
        (suffix.length >= 3 && triple.startsWith(suffix)) ||
        (suffix.length >= ':zcode'.length && single.startsWith(suffix));
    if (matches) return source.substring(0, index);
  }
  return source;
}
