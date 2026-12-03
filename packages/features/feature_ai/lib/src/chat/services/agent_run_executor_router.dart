import 'package:ai_agent_core/ai_agent_core.dart';

/// Selects between local and cloud [AgentRunExecutor] based on
/// [AgentRunRequest.target].
///
/// Fails closed if [AgentExecutionTarget.cloud] is requested when no cloud
/// executor is configured (never silently falls back to local execution).
final class AgentRunExecutorRouter {
  final AgentRunExecutor localExecutor;
  final AgentRunExecutor? cloudExecutor;

  const AgentRunExecutorRouter({
    required this.localExecutor,
    this.cloudExecutor,
  });

  bool get supportsCloud => cloudExecutor != null;

  AgentRunExecutor resolve(AgentExecutionTarget target) {
    switch (target) {
      case AgentExecutionTarget.local:
        return localExecutor;
      case AgentExecutionTarget.cloud:
        final cloud = cloudExecutor;
        if (cloud == null) {
          throw StateError(
            'Cloud Agent execution was requested but no CloudAgentPort is configured.',
          );
        }
        return cloud;
    }
  }

  Stream<AgentRunEvent> run(AgentRunRequest request, AgentRunControl control) {
    return resolve(request.target).run(request, control);
  }
}
