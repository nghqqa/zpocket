import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/diagnostic_log.dart';

void main() {
  group('DiagnosticLogBuffer 容量上限', () {
    test('超过 maxEntries 时按 FIFO 淘汰最早条目', () {
      final buf = DiagnosticLogBuffer(maxEntries: 3, maxBytes: 4096);
      for (var i = 1; i <= 5; i++) {
        buf.record('[app] msg-$i', now: DateTime(2026, 12, 31, 10, 0, i));
      }
      expect(buf.length, 3);
      expect(buf.entries.first, contains('msg-3'));
      expect(buf.entries.last, contains('msg-5'));
    });

    test('超过 maxBytes 时淘汰旧条目并截断超长单行', () {
      final buf = DiagnosticLogBuffer(maxEntries: 100, maxBytes: 120);
      buf.record('a' * 50, now: DateTime(2026, 12, 31, 10, 0, 1));
      buf.record('b' * 50, now: DateTime(2026, 12, 31, 10, 0, 2));
      buf.record('c' * 50, now: DateTime(2026, 12, 31, 10, 0, 3));
      expect(buf.byteSize, lessThanOrEqualTo(120));
      expect(buf.entries.any((e) => e.contains('a' * 20)), isFalse);
      expect(buf.entries.last, contains('c' * 20));

      buf.record('z' * 500, now: DateTime(2026, 12, 31, 10, 0, 4));
      expect(buf.byteSize, lessThanOrEqualTo(120));
      expect(buf.entries.last, contains('[truncated]'));
    });
  });

  group('redactDiagnosticLine 强制脱敏', () {
    test('脱敏 Bearer 与 JWT', () {
      const jwt = 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiIxMjM0NSJ9.SflKxwRJSMeKKF2QT4fwpMeJf36POk6yJV_adQssw5c';
      expect(
        redactDiagnosticLine('Authorization: Bearer $jwt'),
        'Authorization: Bearer [REDACTED]',
      );
      expect(
        redactDiagnosticLine('[v4] raw jwt=$jwt ok'),
        '[v4] raw jwt=[REDACTED] ok',
      );
    });

    test('脱敏 URL query 敏感参数', () {
      const url = 'wss://zcode.z.ai/ws?token=abc123&jwt=xyz&secret=s1&key=k1&code=c1&session=sess1&ok=1';
      final redacted = redactDiagnosticLine(url);
      expect(redacted, contains('token=[REDACTED]'));
      expect(redacted, contains('jwt=[REDACTED]'));
      expect(redacted, contains('secret=[REDACTED]'));
      expect(redacted, contains('key=[REDACTED]'));
      expect(redacted, contains('code=[REDACTED]'));
      expect(redacted, contains('session=[REDACTED]'));
      expect(redacted, contains('ok=1'));
      expect(redacted, isNot(contains('abc123')));
      expect(redacted, isNot(contains('sess1')));
    });

    test('脱敏常见 API Key 与 JSON/KV 凭据', () {
      expect(
        redactDiagnosticLine('using sk-1234567890abcdef for req'),
        'using [REDACTED] for req',
      );
      expect(
        redactDiagnosticLine('{"api_key":"secret-value-999","status":"ok"}'),
        '{"api_key":"[REDACTED]","status":"ok"}',
      );
      expect(
        redactDiagnosticLine('api_key=my_secret_key_123'),
        'api_key=[REDACTED]',
      );
      expect(
        redactDiagnosticLine('mimo tp-abcdefgh123456'),
        'mimo [REDACTED]',
      );
    });

    test('脱敏 Windows/macOS/Linux 用户路径中的用户名段', () {
      expect(
        redactDiagnosticLine(r'C:\Users\Alice\proj\main.dart'),
        r'C:\Users\[REDACTED]\proj\main.dart',
      );
      expect(
        redactDiagnosticLine('C:/Users/Bob/repo/app.dart'),
        'C:/Users/[REDACTED]/repo/app.dart',
      );
      expect(
        redactDiagnosticLine('/Users/Charlie/Desktop/a.png'),
        '/Users/[REDACTED]/Desktop/a.png',
      );
      expect(
        redactDiagnosticLine('/home/dave/code/index.ts'),
        '/home/[REDACTED]/code/index.ts',
      );
    });

    test('脱敏邮箱、手机号与长设备 ID/UUID', () {
      expect(
        redactDiagnosticLine('user=alice@example.com phone=13812345678'),
        'user=[REDACTED] phone=[REDACTED]',
      );
      expect(
        redactDiagnosticLine('id=550e8400-e29b-41d4-a716-446655440000'),
        'id=[REDACTED]',
      );
      expect(
        redactDiagnosticLine('hash=0123456789abcdef0123456789abcdef'),
        'hash=[REDACTED]',
      );
      expect(
        redactDiagnosticLine('deviceSid=dev_abcdef123456789'),
        'deviceSid=[REDACTED]',
      );
    });

    test('保留正常诊断标签与错误信息', () {
      const line = '[protocol-drift] unknown frame kind=foo code=4001 retry=2';
      expect(redactDiagnosticLine(line), line);
      const line2 = '[usage-reset] status=200 duration=145ms';
      expect(redactDiagnosticLine(line2), line2);
      const line3 = '[frame-watchdog] idle=18s recreate=1';
      expect(redactDiagnosticLine(line3), line3);
    });
  });

  group('导出格式与 debugPrint 钩子', () {
    test('导出文件名符合 zpocket-diag-YYYYMMDD-HHmmss.log', () {
      expect(
        formatDiagnosticLogFileName(DateTime(2026, 12, 31, 9, 5, 7)),
        'zpocket-diag-20261231-090507.log',
      );
    });

    test('exportText 包含基础元信息且对日志行脱敏', () {
      final buf = DiagnosticLogBuffer();
      buf.record(r'[app] err path=C:\Users\SecretUser\x.dart token=abc123');
      final text = buf.exportText(
        header: const DiagnosticHeaderInfo(
          appVersion: '1.11.0',
          buildNumber: '2026123101',
          osVersion: 'android 15',
          connectionMode: 'Relay',
          desktopVersion: '4.2.3',
        ),
        exportedAt: DateTime(2026, 12, 31, 12, 0, 0),
      );
      expect(text, contains('appVersion: 1.11.0'));
      expect(text, contains('buildNumber: 2026123101'));
      expect(text, contains('osVersion: android 15'));
      expect(text, contains('connectionMode: Relay'));
      expect(text, contains('desktopVersion: 4.2.3'));
      expect(text, isNot(contains('SecretUser')));
      expect(text, isNot(contains('abc123')));
      expect(text, contains('[REDACTED]'));
    });

    test('installDebugPrintHook 捕获并透传原回调', () {
      final prev = debugPrint;
      final seen = <String?>[];
      DiagnosticLogBuffer.instance.clear();
      DiagnosticLogBuffer.resetHookFlagForTest();
      debugPrint = (String? msg, {int? wrapWidth}) => seen.add(msg);
      addTearDown(() {
        debugPrint = prev;
        DiagnosticLogBuffer.resetHookFlagForTest();
        DiagnosticLogBuffer.instance.clear();
      });

      DiagnosticLogBuffer.installDebugPrintHook();
      debugPrint('[v4] test hook line');
      expect(seen, ['[v4] test hook line']);
      expect(
        DiagnosticLogBuffer.instance.entries.any(
          (e) => e.contains('[v4] test hook line'),
        ),
        isTrue,
      );
    });
  });
}
