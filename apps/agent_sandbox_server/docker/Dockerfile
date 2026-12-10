FROM dart:stable AS build

WORKDIR /repo
COPY pubspec.yaml ./
COPY packages/core/app_core ./packages/core/app_core
COPY packages/core/ai_agent_core ./packages/core/ai_agent_core
COPY apps/agent_sandbox_server ./apps/agent_sandbox_server

WORKDIR /repo/apps/agent_sandbox_server
RUN dart pub get --enforce-lockfile || dart pub get
RUN dart compile exe bin/server.dart -o /agent_sandbox_server

FROM debian:bookworm-slim
RUN useradd --create-home --uid 10001 --shell /bin/bash sandbox \
    && mkdir -p /workspace /tmp \
    && chown -R sandbox:sandbox /workspace /tmp

COPY --from=build /agent_sandbox_server /usr/local/bin/agent_sandbox_server

USER sandbox
WORKDIR /workspace
EXPOSE 8081

ENTRYPOINT ["/usr/local/bin/agent_sandbox_server"]
