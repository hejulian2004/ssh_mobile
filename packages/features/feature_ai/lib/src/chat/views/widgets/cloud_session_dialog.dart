import 'package:app_ui/app_ui.dart' show AppDialog;
import 'package:material_ui/material_ui.dart';
import '../../viewmodels/ai_chat_viewmodel.dart';
import 'ai_strings.dart';

extension CloudLabels on AiStrings {
  bool get _english => language.name == 'en';
  String get localAgent => _english ? 'Local' : '本地';
  String get cloudAgent => _english ? 'Cloud' : '云端';
  String get cloudBoundary =>
      _english ? 'Only text since switching is shared' : '仅发送切换后的新文本';

  /// 标记云端仅能读取此分隔线之后的消息。
  String get cloudDivider => _english
      ? 'Switched to Cloud · Only new text is shared'
      : '已切换至云端 · 仅发送此后的新文本';
  String get cloudTextOnly => _english
      ? 'Cloud mode accepts new text messages. Remove attachments and turn off plan mode.'
      : '云端模式仅支持新文本消息，请移除附件并关闭计划模式。';
  String get retryCloud => _english ? 'Reconnect' : '重新连接';
  String get cloudLogin => _english ? 'Sign in' : '登录';
  String get registerAgent => _english ? 'Register' : '注册';
  String get emailLabel => _english ? 'Email' : '邮箱';
  String get passwordLabel => _english ? 'Password' : '密码';
  String get cloudFailure => _english
      ? 'Could not switch. Check account and connection.'
      : '切换失败，请检查账号和连接。';
  String consent(String host) => _english
      ? 'Send new text in plaintext to the sandbox at $host and your model provider. Your API key is forwarded to the sandbox in memory. Approved tool results are shared after redaction. Messages from before switching and attachments are excluded.'
      : '新文本将以明文进入 $host 的云端沙箱和模型服务。模型 API Key 会传入沙箱内存。审批通过的工具结果将脱敏后上传。不会发送切换前的聊天历史和附件。';
}

/// Bind consent to the conversation and destination captured before showing UI.
class AgentSwitch {
  const AgentSwitch(this.chatId, {required this.cloud, this.login = false});
  final String chatId;
  final bool cloud;
  final bool login;
}

/// Switch only after authentication and consent for the same cloud session.
Future<bool> switchAgent(
  BuildContext context,
  AiChatViewModel vm,
  AgentSwitch request,
  AiStrings strings,
) async {
  final AgentSwitch(chatId: id, :cloud, :login) = request;
  try {
    if (cloud) {
      final session = vm.cloudSession!;
      final needsLogin = login || !await session.hasSession();
      if (!context.mounted) return false;
      if (!identical(session, vm.cloudSession)) return false;
      if (needsLogin || !vm.cloudConsent) {
        var email = '';
        var password = '';
        final register = await showDialog<bool>(
          context: context,
          builder: (ctx) => AppDialog(
            title: strings.cloudAgent,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(strings.consent(session.host)),
                  if (needsLogin) ...[
                    TextField(
                      keyboardType: TextInputType.emailAddress,
                      onChanged: (s) => email = s,
                      decoration: InputDecoration(
                        labelText: strings.emailLabel,
                      ),
                    ),
                    TextField(
                      obscureText: true,
                      enableSuggestions: false,
                      autocorrect: false,
                      onChanged: (s) => password = s,
                      decoration: InputDecoration(
                        labelText: strings.passwordLabel,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(strings.cancel),
              ),
              if (needsLogin)
                TextButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: Text(strings.registerAgent),
                ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(
                  needsLogin ? strings.cloudLogin : strings.cloudAgent,
                ),
              ),
            ],
          ),
        );
        if (register == null ||
            !context.mounted ||
            !identical(session, vm.cloudSession))
          return false;
        if (needsLogin) {
          vm.invalidateCloudConsent();
          await session.authenticate(email, password, register: register);
          if (!identical(session, vm.cloudSession)) return false;
        }
      }
    }
    if (!context.mounted) return false;
    await vm.switchExecution(id, cloud);
    return true;
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(strings.cloudFailure)));
    }
    return false;
  }
}

/// 展示账号状态，并在用户要求时重新认证。
Future<void> showCloudAccount(
  BuildContext context,
  AiStrings strings,
  AiChatViewModel vm,
) async {
  final session = vm.cloudSession;
  final id = vm.activeChatId;
  if (session == null || id == null) return;
  final signedIn = await session.hasSession().catchError((_) => false);

  /// 对话框返回后确认原会话仍有效。
  bool current() =>
      context.mounted &&
      identical(vm.cloudSession, session) &&
      vm.activeChatId == id &&
      vm.activeChat?.cloudExecution == true &&
      !vm.sending;
  if (!current()) return;
  final login = await showDialog<bool>(
    context: context,
    builder: (ctx) => AppDialog(
      title: strings.cloudAccount,
      child: Text(session.host),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: Text(MaterialLocalizations.of(ctx).closeButtonLabel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(signedIn ? strings.signInAgain : strings.cloudLogin),
        ),
      ],
    ),
  );
  if (login == true && context.mounted && current()) {
    await switchAgent(
      context,
      vm,
      AgentSwitch(id, cloud: true, login: true),
      strings,
    );
  }
}
