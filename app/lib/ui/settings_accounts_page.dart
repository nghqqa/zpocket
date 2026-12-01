import 'package:flutter/material.dart' hide Text;

import '../core/localized_text.dart';
import 'account_wiring_view.dart';

/// 账号管理页（多账号批 2026-10-25 起；2026-11-28 account-wiring-1 改为
/// 账号↔电脑连线图）：一屏看全哪个账号连在哪台电脑上，账号与电脑的
/// 操作都在图上点（见 [AccountWiringView]）。
///
/// 语义提醒：删除账号只清凭据不动电脑档案——档案会在下次连接时按绑定
/// 账号取凭据，账号已删则连不上（图上归到「账号已删除」一组）。
class SettingsAccountsPage extends StatelessWidget {
  const SettingsAccountsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('账号与电脑')),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          child: Center(
            // 宽屏（展开态）下连线图不随窗口无限拉宽。
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 660),
              child: const AccountWiringView(),
            ),
          ),
        ),
      ),
    );
  }
}
