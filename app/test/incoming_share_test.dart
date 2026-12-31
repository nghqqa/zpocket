import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/incoming_share.dart';

void main() {
  group('sanitizeSharedFileName', () {
    test('移除路径穿越与非法字符并保留扩展名', () {
      expect(sanitizeSharedFileName('../../etc/passwd'), '___etc_passwd');
      expect(sanitizeSharedFileName(r'dir\bad:name?.png'), 'dir_bad_name_.png');
      expect(sanitizeSharedFileName('   ...   '), 'shared-file');
      final longName = '${'a' * 100}.jpeg';
      final sanitized = sanitizeSharedFileName(longName);
      expect(sanitized.length, lessThanOrEqualTo(80));
      expect(sanitized.endsWith('.jpeg'), isTrue);
    });
  });

  group('combineShareText & appendSharedDraftText', () {
    test('合并 subject 与 text 且避免重复', () {
      expect(combineShareText(subject: '标题', text: '正文'), '标题\n正文');
      expect(combineShareText(subject: 'hello', text: 'say hello world'), 'say hello world');
      expect(combineShareText(subject: '只有标题', text: '   '), '只有标题');
      expect(combineShareText(subject: null, text: '只有正文'), '只有正文');
    });

    test('草稿追加绝不覆盖用户已有未发送草稿', () {
      expect(appendSharedDraftText('', '分享文本'), '分享文本');
      expect(appendSharedDraftText('   ', '分享文本'), '分享文本');
      expect(appendSharedDraftText('已有草稿', '分享文本'), '已有草稿\n分享文本');
      expect(appendSharedDraftText('已有草稿', '   '), '已有草稿');
    });
  });

  group('IncomingSharePayload.fromRaw', () {
    test('解析有效文本与文件，裁剪超数量与超大小项', () {
      final rawFiles = <Map<String, dynamic>>[
        for (var i = 0; i < 12; i++)
          {
            'path': '/cache/shared_inbox/$i.png',
            'name': '../file_$i.png',
            'mime': 'image/png',
            'size': 1024,
          },
        {
          'path': '/cache/shared_inbox/huge.bin',
          'name': 'huge.bin',
          'mime': 'application/octet-stream',
          'size': kIncomingShareMaxFileBytes + 1,
        },
      ];
      final payload = IncomingSharePayload.fromRaw({
        'subject': '分享主题',
        'text': 'https://example.com',
        'files': rawFiles,
      });
      expect(payload, isNotNull);
      expect(payload!.text, '分享主题\nhttps://example.com');
      expect(payload.files.length, kIncomingShareMaxFiles);
      expect(payload.files.first.name, '_file_0.png');
      expect(payload.droppedCount, 2);
      expect(payload.oversizedCount, 1);
    });

    test('空载荷与非法输入返回 null', () {
      expect(IncomingSharePayload.fromRaw(null), isNull);
      expect(IncomingSharePayload.fromRaw('invalid'), isNull);
      expect(IncomingSharePayload.fromRaw({'text': '   ', 'files': []}), isNull);
    });

    test('未解锁或未装载时禁止消费分享载荷', () {
      expect(canConsumeIncomingShare(loaded: false, appLocked: false), isFalse);
      expect(canConsumeIncomingShare(loaded: true, appLocked: true), isFalse);
      expect(canConsumeIncomingShare(loaded: true, appLocked: false), isTrue);
    });
  });
}
