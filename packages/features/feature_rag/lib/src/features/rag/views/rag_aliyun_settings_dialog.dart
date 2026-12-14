import 'package:app_ui/app_ui.dart' show AppDialog, AppTextSize;
import 'package:material_ui/material_ui.dart';

import 'rag_screen_strings.dart';

/// 阿里云 DashScope 设置对话框：读取当前 API Key、切换明文/密文、保存后关闭。
///
/// 从 `rag_knowledge_screen.dart` 拆出：密钥输入是独立的交互职责，页面只负责在
/// AppBar 里发起它。密钥的读写通过回调注入，对话框不认识 ViewModel 与存储层，
/// 也不得把密钥写进日志或页面状态。
Future<void> showRagAliyunSettingsDialog({
  required BuildContext context,
  required RagScreenStrings strings,
  required Future<String?> Function() loadApiKey,
  required Future<void> Function(String apiKey) saveApiKey,
}) async {
  final currentKey = await loadApiKey() ?? '';
  final controller = TextEditingController(text: currentKey);
  var isObscured = true;

  if (!context.mounted) return;

  try {
    await AppDialog.present(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AppDialog.alert(
          title: Text(strings.aliyunSettings),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  strings.aliyunHint,
                  style: const TextStyle(fontSize: AppTextSize.metadata),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: controller,
                  obscureText: isObscured,
                  decoration: InputDecoration(
                    labelText: strings.aliyunApiKey,
                    hintText: strings.aliyunApiKeyExample,
                    suffixIcon: IconButton(
                      icon: Icon(
                        isObscured ? Icons.visibility : Icons.visibility_off,
                      ),
                      onPressed: () {
                        setState(() => isObscured = !isObscured);
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(strings.cancel),
            ),
            ElevatedButton(
              onPressed: () async {
                await saveApiKey(controller.text.trim());
                if (context.mounted) Navigator.pop(context);
              },
              child: Text(strings.save),
            ),
          ],
        ),
      ),
    );
  } finally {
    controller.dispose();
  }
}
