import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/transport/channel_client.dart';
import 'package:zpocket/transport/companion_client.dart';
import 'package:zpocket/transport/conversation.dart';
import 'package:zpocket/transport/ipc_codec.dart';
import 'package:zpocket/transport/rpc_frame_transport.dart';

class _RpcCall {
  _RpcCall(this.channel, this.method, this.args);
  final String channel;
  final String method;
  final List<Object?> args;
}

class _FakeBridge implements BridgeSession {
  _FakeBridge(this.responder) {
    channels = ChannelClient(sendBody: _send);
    final writer = ValueWriter();
    encodeValue(writer, [ChannelClient.resInitialize]);
    channels.handleMessage(writer.toBytes());
  }

  final Object? Function(String channel, String method, List<Object?> args)
  responder;
  late final ChannelClient channels;
  final calls = <_RpcCall>[];

  void _send(Uint8List body) {
    final reader = ValueReader(body);
    final header = decodeValue(reader) as List;
    final args = decodeValue(reader) as List;
    final id = (header[1] as num).toInt();
    final channel = header[2] as String;
    final method = header[3] as String;
    calls.add(_RpcCall(channel, method, args.cast<Object?>()));
    final writer = ValueWriter();
    encodeValue(writer, [ChannelClient.resPromiseSuccess, id]);
    encodeValue(writer, responder(channel, method, args.cast<Object?>()));
    channels.handleMessage(writer.toBytes());
  }

  @override
  Map<String, dynamic>? get projectIntent => null;
  @override
  Map<String, dynamic>? get taskIntent => null;
  @override
  final ValueNotifier<String?> degraded = ValueNotifier(null);
  @override
  final ValueNotifier<int> recovered = ValueNotifier(0);
  @override
  Future<void> waitHealthy({
    Duration timeout = const Duration(seconds: 45),
  }) async {}
  @override
  Map<String, dynamic> get bridge => const {};
  @override
  RpcFrameTransport get transport => throw UnimplementedError();
  @override
  String? get workspaceKey => '/demo';
  @override
  String? get initialTaskId => null;
  @override
  ConversationTransport conversation(
    Map<String, dynamic> scope, {
    void Function(String line)? onLog,
  }) => throw UnimplementedError();
  @override
  void dispose() {}
}

void main() {
  test('Host 文件预览走官方 file/system 频道与精确参数', () async {
    final bytes = Uint8List.fromList('%PDF-1.7'.codeUnits);
    final bridge = _FakeBridge((channel, method, args) {
      switch (method) {
        case 'checkFilesExist':
          return [
            {
              'path': args[0] is Map ? (args[0] as Map)['paths'][0] : null,
              'exists': true,
            },
          ];
        case 'stat':
          return {'type': 'file', 'size': bytes.length};
        case 'readFileRange':
          return bytes;
        case 'readMediaPreview':
          return {'dataBase64': base64.encode(bytes)};
        case 'info':
          return {'homedir': '/opt/sample-home'};
      }
      return null;
    });
    final transport = ConversationTransport(
      session: bridge,
      scope: const {'workspacePath': '/demo'},
    );

    final exists = await transport.hostCheckFilesExist(['/demo/a.pdf']);
    expect(exists.single['exists'], isTrue);
    expect(
      (await transport.hostFileStat('/demo/a.pdf'))?['size'],
      bytes.length,
    );
    expect(
      await transport.hostFileReadRange('/demo/a.pdf', offset: 0, length: 8),
      bytes,
    );
    expect(await transport.hostFileLegacyPreview('/demo/a.pdf', 1024), bytes);
    expect(await transport.hostHomePath(), '/opt/sample-home');

    expect(bridge.calls.map((call) => '${call.channel}.${call.method}'), [
      'file.checkFilesExist',
      'file.stat',
      'file.readFileRange',
      'file.readMediaPreview',
      'system.info',
    ]);
    expect(bridge.calls[0].args.single, {
      'paths': ['/demo/a.pdf'],
    });
    expect(bridge.calls[1].args.single, {'path': '/demo/a.pdf'});
    expect(bridge.calls[4].args, isEmpty);
    expect(bridge.calls[2].args.single, {
      'path': '/demo/a.pdf',
      'offset': 0,
      'length': 8,
    });
    expect(bridge.calls[3].args.single, {
      'path': '/demo/a.pdf',
      'maxBytes': 1024,
    });
  });

  test('非法 range 与错误返回形状 fail closed', () async {
    final bridge = _FakeBridge((channel, method, args) => 'wrong');
    final transport = ConversationTransport(session: bridge, scope: const {});
    expect(
      () => transport.hostFileReadRange('/demo/a.pdf', offset: -1, length: 1),
      throwsArgumentError,
    );
    await expectLater(
      transport.hostFileReadRange('/demo/a.pdf', offset: 0, length: 1),
      throwsFormatException,
    );
    await expectLater(
      transport.hostCheckFilesExist(['/demo/a.pdf']),
      throwsFormatException,
    );
    expect(
      () => transport.hostFileReadRange(
        '/demo/a.pdf',
        offset: 0,
        length: 1024 * 1024 + 1,
      ),
      throwsArgumentError,
    );
  });

  test('checkFilesExist 空列表零 RPC，超过 15 本地拒绝', () async {
    final bridge = _FakeBridge((channel, method, args) => const []);
    final transport = ConversationTransport(session: bridge, scope: const {});
    expect(await transport.hostCheckFilesExist(const []), isEmpty);
    expect(bridge.calls, isEmpty);
    expect(
      () => transport.hostCheckFilesExist(
        List.generate(16, (index) => '/demo/$index.pdf'),
      ),
      throwsArgumentError,
    );
    expect(bridge.calls, isEmpty);
  });

  test('stat null 合法，非 Map 与 legacy 错误形状 fail closed', () async {
    Object? statResult = 'wrong';
    final bridge = _FakeBridge((channel, method, args) {
      if (method == 'stat') return statResult;
      if (method == 'readMediaPreview') return {'dataBase64': 42};
      if (method == 'info') return {'homedir': ''};
      return null;
    });
    final transport = ConversationTransport(session: bridge, scope: const {});
    await expectLater(
      transport.hostFileStat('/demo/a.pdf'),
      throwsFormatException,
    );
    statResult = null;
    expect(await transport.hostFileStat('/demo/a.pdf'), isNull);
    await expectLater(
      transport.hostFileLegacyPreview('/demo/a.pdf', 1024),
      throwsFormatException,
    );
    expect(await transport.hostHomePath(), isNull);
  });

  test('readFileRange 接受普通 int List，拒绝非数值元素与坏 base64', () async {
    List<dynamic> result = <dynamic>[37, 80, 68, 70];
    final bridge = _FakeBridge((channel, method, args) {
      if (method == 'readFileRange') return result;
      if (method == 'readMediaPreview') return {'dataBase64': '%%%bad'};
      if (method == 'info') return 'wrong';
      return null;
    });
    final transport = ConversationTransport(session: bridge, scope: const {});
    expect(
      await transport.hostFileReadRange('/demo/a.pdf', offset: 0, length: 4),
      Uint8List.fromList(const [37, 80, 68, 70]),
    );
    result = [37, '80'];
    await expectLater(
      transport.hostFileReadRange('/demo/a.pdf', offset: 0, length: 2),
      throwsFormatException,
    );
    await expectLater(
      transport.hostFileLegacyPreview('/demo/a.pdf', 1024),
      throwsFormatException,
    );
    expect(await transport.hostHomePath(), isNull);
  });
}
