import 'dart:math' as math;
import 'dart:typed_data';

import 'pdf_bytes.dart';

const hostPdfPreviewMaxBytes = 16 * 1024 * 1024;
const hostPdfLegacyMaxBytes = 8 * 1024 * 1024;
const hostPdfRangeChunkBytes = 256 * 1024;

enum HostPdfReadErrorKind { missing, tooLarge, changed, invalid }

class HostPdfReadException implements Exception {
  const HostPdfReadException(this.kind);
  final HostPdfReadErrorKind kind;
}

typedef HostPdfStat = Future<Map<String, dynamic>?> Function(String path);
typedef HostPdfRangeRead = Future<Uint8List> Function(
  String path,
  int offset,
  int length,
);
typedef HostPdfLegacyRead = Future<Uint8List> Function(
  String path,
  int maxBytes,
);

Future<Uint8List> readHostPdfPreview({
  required String path,
  required HostPdfStat stat,
  required HostPdfRangeRead readRange,
  required HostPdfLegacyRead legacyRead,
  int chunkSize = hostPdfRangeChunkBytes,
}) async {
  if (chunkSize <= 0 || chunkSize > 1024 * 1024) {
    throw ArgumentError.value(chunkSize, 'chunkSize');
  }
  final before = await stat(path);
  if (before == null || before['type'] != 'file') {
    throw const HostPdfReadException(HostPdfReadErrorKind.missing);
  }
  final rawSize = before['size'];
  if (rawSize == null) {
    final bytes = await legacyRead(path, hostPdfLegacyMaxBytes);
    if (bytes.length >= hostPdfLegacyMaxBytes) {
      throw const HostPdfReadException(HostPdfReadErrorKind.tooLarge);
    }
    _validatePdf(bytes);
    return bytes;
  }
  final size = rawSize is num ? rawSize.toInt() : -1;
  if (size < 0) throw const HostPdfReadException(HostPdfReadErrorKind.invalid);
  if (size > hostPdfPreviewMaxBytes) {
    throw const HostPdfReadException(HostPdfReadErrorKind.tooLarge);
  }
  if (size == 0) {
    throw const HostPdfReadException(HostPdfReadErrorKind.invalid);
  }

  final builder = BytesBuilder(copy: false);
  var offset = 0;
  while (offset < size) {
    final length = math.min(chunkSize, size - offset);
    final chunk = await readRange(path, offset, length);
    if (chunk.isEmpty || offset + chunk.length > size) {
      throw const HostPdfReadException(HostPdfReadErrorKind.changed);
    }
    builder.add(chunk);
    offset += chunk.length;
  }
  final bytes = builder.takeBytes();
  if (bytes.length != size) {
    throw const HostPdfReadException(HostPdfReadErrorKind.changed);
  }

  final after = await stat(path);
  if (after == null || after['type'] != 'file') {
    throw const HostPdfReadException(HostPdfReadErrorKind.changed);
  }
  final afterSize = after['size'];
  if (afterSize is! num || afterSize.toInt() != size) {
    throw const HostPdfReadException(HostPdfReadErrorKind.changed);
  }
  final beforeMtime = before['mtimeMs'];
  final afterMtime = after['mtimeMs'];
  if (beforeMtime is num && afterMtime is num && beforeMtime != afterMtime) {
    throw const HostPdfReadException(HostPdfReadErrorKind.changed);
  }
  _validatePdf(bytes);
  return bytes;
}

void _validatePdf(Uint8List bytes) {
  if (bytes.length > hostPdfPreviewMaxBytes) {
    throw const HostPdfReadException(HostPdfReadErrorKind.tooLarge);
  }
  if (bytes.isEmpty) {
    throw const HostPdfReadException(HostPdfReadErrorKind.invalid);
  }
  if (!sniffPdfMagic(bytes)) {
    throw const HostPdfReadException(HostPdfReadErrorKind.invalid);
  }
}
