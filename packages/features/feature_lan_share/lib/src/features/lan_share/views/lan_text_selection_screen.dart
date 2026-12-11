import 'package:app_ui/app_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../domain/lan_share_ports.dart';

class LanTextSelectionScreen extends StatelessWidget {
  const LanTextSelectionScreen({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<LanShareSettingsPort>();
    final strings = settings.strings;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppPageAppBar(
        title: Text(strings.lanShareSelectToCopy),
        centerTitle: true,
      ),
      body: AppPageSurface(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24.0),
          child: SizedBox(
            width: double.infinity,
            child: SelectableText(
              text,
              style: theme.textTheme.bodyLarge?.copyWith(height: 1.6),
            ),
          ),
        ),
      ),
    );
  }
}
