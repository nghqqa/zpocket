import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/host_pdf_preview.dart';

final _pdfBytes = Uint8List.fromList('%PDF-1.7\n1 0 obj\n%%EOF'.codeUnits);

void main() {
  group('Host PDF 分块读取', () {
    test('点击时先 stat，再按范围拉取并验证完整字节', () async {
      final calls = <String>[];
      final result = await readHostPdfPreview(
        path: '/demo/a.pdf',
        chunkSize: 5,
        stat: (path) async {
          calls.add('stat');
          return {'type': 'file', 'size': _pdfBytes.length, 'mtimeMs': 1};
        },
        readRange: (path, offset, length) async {
          calls.add('read:$offset:$length');
          return Uint8List.fromList(_pdfBytes.sublist(offset, offset + length));
        },
        legacyRead: (path, maxBytes) async => throw StateError('不应走旧通道'),
      );
      expect(result, _pdfBytes);
      expect(calls.first, 'stat');
      expect(
        calls.where((call) => call.startsWith('read:')).length,
        greaterThan(1),
      );
      expect(calls.last, 'stat', reason: '读完后核对同尺寸与修改时间');
    });

    test('超过 16MiB 在任何 range 读取前拦截', () async {
      var reads = 0;
      await expectLater(
        readHostPdfPreview(
          path: '/demo/large.pdf',
          stat: (path) async => {
            'type': 'file',
            'size': hostPdfPreviewMaxBytes + 1,
          },
          readRange: (path, offset, length) async {
            reads++;
            return Uint8List(0);
          },
          legacyRead: (path, maxBytes) async => Uint8List(0),
        ),
        throwsA(
          isA<HostPdfReadException>().having(
            (error) => error.kind,
            'kind',
            HostPdfReadErrorKind.tooLarge,
          ),
        ),
      );
      expect(reads, 0);
    });

    test('空块、越过声明尺寸均报内容变化，不死循环不预览半份', () async {
      for (final bytes in <Uint8List>[Uint8List(0), _pdfBytes]) {
        await expectLater(
          readHostPdfPreview(
            path: '/demo/changed.pdf',
            stat: (path) async => {
              'type': 'file',
              'size': _pdfBytes.length + 1,
            },
            readRange: (path, offset, length) async => bytes,
            legacyRead: (path, maxBytes) async => Uint8List(0),
          ),
          throwsA(
            isA<HostPdfReadException>().having(
              (error) => error.kind,
              'kind',
              HostPdfReadErrorKind.changed,
            ),
          ),
        );
      }
    });

    test('读取期间同尺寸但 mtime 改变也拒绝', () async {
      var stats = 0;
      await expectLater(
        readHostPdfPreview(
          path: '/demo/changed.pdf',
          stat: (path) async => {
            'type': 'file',
            'size': _pdfBytes.length,
            'mtimeMs': ++stats,
          },
          readRange: (path, offset, length) async =>
              Uint8List.fromList(_pdfBytes.sublist(offset, offset + length)),
          legacyRead: (path, maxBytes) async => Uint8List(0),
        ),
        throwsA(isA<HostPdfReadException>()),
      );
    });

    test('目录、空文件与非 PDF 魔数被拒绝', () async {
      final statValues = <Map<String, dynamic>>[
        {'type': 'directory'},
        {'type': 'file', 'size': 0},
        {'type': 'file', 'size': 4},
      ];
      for (final statValue in statValues) {
        await expectLater(
          readHostPdfPreview(
            path: '/demo/a.pdf',
            stat: (path) async => statValue,
            readRange: (path, offset, length) async =>
                Uint8List.fromList([1, 2, 3, 4]),
            legacyRead: (path, maxBytes) async => Uint8List(0),
          ),
          throwsA(isA<HostPdfReadException>()),
        );
      }
    });

    test('非 PDF 魔数、stat null 与非法 chunkSize 均 fail closed', () async {
      await expectLater(
        readHostPdfPreview(
          path: '/demo/fake.pdf',
          stat: (path) async => {'type': 'file', 'size': 8},
          readRange: (path, offset, length) async =>
              Uint8List.fromList('NOTPDF!!'.codeUnits),
          legacyRead: (path, maxBytes) async => Uint8List(0),
        ),
        throwsA(
          isA<HostPdfReadException>().having(
            (error) => error.kind,
            'kind',
            HostPdfReadErrorKind.invalid,
          ),
        ),
      );
      await expectLater(
        readHostPdfPreview(
          path: '/demo/missing.pdf',
          stat: (path) async => null,
          readRange: (path, offset, length) async => Uint8List(0),
          legacyRead: (path, maxBytes) async => Uint8List(0),
        ),
        throwsA(isA<HostPdfReadException>()),
      );
      for (final chunkSize in [0, 1024 * 1024 + 1]) {
        await expectLater(
          readHostPdfPreview(
            path: '/demo/a.pdf',
            chunkSize: chunkSize,
            stat: (path) async => null,
            readRange: (path, offset, length) async => Uint8List(0),
            legacyRead: (path, maxBytes) async => Uint8List(0),
          ),
          throwsArgumentError,
        );
      }
    });

    test('旧 Host 的兼容通道收满 8MiB 即判超限，不递交截断 PDF', () async {
      final truncated = Uint8List(hostPdfLegacyMaxBytes);
      truncated.setRange(0, 5, '%PDF-'.codeUnits);
      await expectLater(
        readHostPdfPreview(
          path: '/demo/legacy.pdf',
          stat: (path) async => {'type': 'file'},
          readRange: (path, offset, length) async => Uint8List(0),
          legacyRead: (path, maxBytes) async => truncated,
        ),
        throwsA(
          isA<HostPdfReadException>().having(
            (error) => error.kind,
            'kind',
            HostPdfReadErrorKind.tooLarge,
          ),
        ),
      );
    });

    test('旧 Host 缺 stat.size 时使用 8MiB 兼容通道', () async {
      var rangeReads = 0;
      final result = await readHostPdfPreview(
        path: '/demo/old.pdf',
        stat: (path) async => {'type': 'file'},
        readRange: (path, offset, length) async {
          rangeReads++;
          return Uint8List(0);
        },
        legacyRead: (path, maxBytes) async {
          expect(maxBytes, hostPdfLegacyMaxBytes);
          return _pdfBytes;
        },
      );
      expect(result, _pdfBytes);
      expect(rangeReads, 0);
    });
  });
}
