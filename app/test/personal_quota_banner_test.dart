import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zpocket/core/l10n.dart';
import 'package:zpocket/core/theme.dart';
import 'package:zpocket/ui/quota_banner.dart';

/// 会话个人套餐额度横幅（官方桌面 4.2.0 personal-low/exhausted/credits）。
Map<String, dynamic> _snapshot({
  double fiveHourUsed = 95,
  double weeklyUsed = 50,
  bool valid = true,
  String scope = 'personal',
}) => {
  'authenticated': valid,
  'provider': {'id': 'account:bigmodel-individual-coding-plan'},
  'context': {'scope': scope},
  'subscription': {
    'details': [
      {'productName': 'Coding Pro'},
    ],
  },
  'quota': {
    'limits': [
      {
        'type': 'TOKENS_LIMIT',
        'unit': 3,
        'number': 5,
        'percentage': fiveHourUsed,
        'nextResetTime': 1700000000000,
      },
      {
        'type': 'TOKENS_LIMIT',
        'unit': 6,
        'percentage': weeklyUsed,
        'nextResetTime': 1700000000001,
      },
    ],
  },
};

Map<String, dynamic> _credits({double percent = 35, int count = 2}) => {
  'balance': {
    'remainingPercent': percent,
    'packageCount': count,
    'nearestExpireTime': null,
  },
};

QuotaBannerState? _state(
  Map<String, dynamic> snapshot, {
  Map<String, dynamic>? credits,
  bool rollout = false,
  String? errorCode,
  bool concurrent = false,
}) => buildPersonalQuotaBannerState(
  snapshot,
  activeProviderId: 'account:bigmodel-individual-coding-plan',
  credits: credits,
  creditsRolloutEnabled: rollout,
  creditsScope: 'scope-a',
  serverProviderLimitedBusinessCode: errorCode,
  personalConcurrentLimited: concurrent,
);

void main() {
  group('个人额度横幅纯函数', () {
    test('灰度关：剩余 5% 出低额提醒，不提加油包', () {
      final state = _state(_snapshot());
      expect(state, isNotNull);
      expect(state!.kind, QuotaBannerKind.personalLow);
      expect(state.personalRemainingPercent, 5);
      expect(state.showCreditsCopy, isFalse);
      expect(state.exhausted, isFalse);
    });

    test('灰度开且余额已知：低额提示耗尽后自动使用加油包', () {
      final state = _state(
        _snapshot(),
        credits: _credits(),
        rollout: true,
      );
      expect(state!.kind, QuotaBannerKind.personalLow);
      expect(state.showCreditsCopy, isTrue);
    });

    test('耗尽无可用加油包：personal-exhausted，不冒充已自动启用', () {
      final state = _state(
        _snapshot(fiveHourUsed: 100),
        credits: _credits(percent: 0),
        rollout: true,
      );
      expect(state!.kind, QuotaBannerKind.personalExhausted);
      expect(state.exhausted, isTrue);
      expect(state.personalRemainingPercent, 0);
    });

    test('耗尽且有可用加油包：personal-credits', () {
      final state = _state(
        _snapshot(fiveHourUsed: 100),
        credits: _credits(),
        rollout: true,
      );
      expect(state!.kind, QuotaBannerKind.personalCredits);
      expect(state.showCreditsCopy, isTrue);
    });

    test('1308/1310 只在余额已知时接管对应档；未知不接管', () {
      final five = _state(
        _snapshot(fiveHourUsed: 50),
        credits: _credits(),
        rollout: true,
        errorCode: '1308',
      );
      expect(five!.kind, QuotaBannerKind.personalCredits);
      expect(five.periodKey, contains('/3/'));
      final weekly = _state(
        _snapshot(fiveHourUsed: 50),
        credits: _credits(),
        rollout: true,
        errorCode: '1310',
      );
      expect(weekly!.periodKey, contains('/6/'));
      expect(
        _state(_snapshot(fiveHourUsed: 50), errorCode: '1308'),
        isNull,
        reason: '灰度关或余额未知时不把普通额度误报成耗尽',
      );
    });

    test('并发、团队、快照错账号、非个人 provider 都不出', () {
      expect(_state(_snapshot(), concurrent: true), isNull);
      expect(_state(_snapshot(scope: 'team')), isNull);
      expect(_state(_snapshot(valid: false)), isNull);
      expect(
        buildPersonalQuotaBannerState(
          _snapshot(),
          activeProviderId: 'account:bigmodel-start-plan',
        ),
        isNull,
      );
      expect(
        buildPersonalQuotaBannerState(
          _snapshot(),
          activeProviderId: 'account:zai-individual-coding-plan',
        ),
        isNull,
        reason: '快照与当前会话 provider 不一致时不能用旧额度',
      );
    });
  });

  group('个人额度横幅呈现', () {
    Future<void> pump(WidgetTester tester, QuotaBannerState state) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: QuotaBanner(
              state: state,
              dismissedKeys: const {},
              onDismiss: () {},
            ),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('三分支文案与关闭入口符合官方', (tester) async {
      await pump(
        tester,
        _state(_snapshot(), credits: _credits(), rollout: true)!,
      );
      expect(
        find.text('套餐额度剩余 5%，耗尽后自动使用加油包。'),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.close), findsOneWidget);

      await pump(
        tester,
        _state(_snapshot(fiveHourUsed: 100), credits: _credits(), rollout: true)!,
      );
      expect(
        find.text('套餐额度已耗尽，自动使用加油包，优先使用即将到期的。'),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('quota-banner-personalCredits')),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.close), findsOneWidget);

      await pump(
        tester,
        _state(
          _snapshot(fiveHourUsed: 100),
          credits: _credits(percent: 0),
          rollout: true,
        )!,
      );
      expect(find.text('套餐额度已耗尽，可加购、升级或等待重置。'), findsOneWidget);
    });

    testWidgets('英文界面三种文案都有译文', (tester) async {
      L10n.setTestLocale('en-US');
      addTearDown(() => L10n.setTestLocale('zh-CN'));
      await pump(
        tester,
        _state(_snapshot(), credits: _credits(), rollout: true)!,
      );
      expect(
        find.text('Plan quota: 5% left. Packs are used automatically when exhausted.'),
        findsOneWidget,
      );
      await pump(
        tester,
        _state(_snapshot(fiveHourUsed: 100), credits: _credits(), rollout: true)!,
      );
      expect(
        find.text('Plan quota exhausted. Packs are used automatically, earliest expiry first.'),
        findsOneWidget,
      );
      expect(find.textContaining('套餐额度'), findsNothing);
    });
  });
}
