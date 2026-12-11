import 'package:ai_agent_core/ai_agent_core.dart';
import 'package:material_ui/material_ui.dart';

/// Minimal single-button toggle allowing the user to switch between local and
/// cloud Agent execution.
///
/// All underlying Sandbox lifecycle, authentication, key forwarding, and tool
/// callback mechanics are intentionally hidden from the user.
final class AgentExecutionTargetToggle extends StatelessWidget {
  final AgentExecutionTarget target;
  final ValueChanged<AgentExecutionTarget> onChanged;
  final bool enabled;
  final String localLabel;
  final String cloudLabel;

  const AgentExecutionTargetToggle({
    super.key,
    required this.target,
    required this.onChanged,
    this.enabled = true,
    this.localLabel = '本地',
    this.cloudLabel = '云端',
  });

  bool get _isCloud => target == AgentExecutionTarget.cloud;

  void _toggle() {
    if (!enabled) return;
    onChanged(
      _isCloud ? AgentExecutionTarget.local : AgentExecutionTarget.cloud,
    );
  }

  @override
  Widget build(BuildContext context) {
    final label = _isCloud ? cloudLabel : localLabel;
    final icon = _isCloud ? Icons.cloud_outlined : Icons.smartphone_outlined;

    return Semantics(
      button: true,
      toggled: _isCloud,
      label: label,
      child: OutlinedButton.icon(
        key: const Key('agent_execution_target_toggle'),
        onPressed: enabled ? _toggle : null,
        icon: Icon(icon, size: 16),
        label: Text(label),
        style: OutlinedButton.styleFrom(
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        ),
      ),
    );
  }
}
