// This is a generated file - do not edit.
//
// Generated from cloud_agent.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_relative_imports

import 'dart:core' as $core;

import 'package:fixnum/fixnum.dart' as $fixnum;
import 'package:protobuf/protobuf.dart' as $pb;

import 'cloud_agent.pbenum.dart';

export 'package:protobuf/protobuf.dart' show GeneratedMessageGenericExtensions;

export 'cloud_agent.pbenum.dart';

enum ClientFrame_Kind {
  runStart,
  approvalDecision,
  clientToolResult,
  cancelRun,
  resumeRun,
  provideKey,
  ping,
  notSet
}

class ClientFrame extends $pb.GeneratedMessage {
  factory ClientFrame({
    $core.int? version,
    $core.String? runId,
    RunStart? runStart,
    ApprovalDecision? approvalDecision,
    ClientToolResult? clientToolResult,
    CancelRun? cancelRun,
    ResumeRun? resumeRun,
    ProvideKey? provideKey,
    Ping? ping,
  }) {
    final result = ClientFrame._();
    if (version != null) result.version = version;
    if (runId != null) result.runId = runId;
    if (runStart != null) result.runStart = runStart;
    if (approvalDecision != null) result.approvalDecision = approvalDecision;
    if (clientToolResult != null) result.clientToolResult = clientToolResult;
    if (cancelRun != null) result.cancelRun = cancelRun;
    if (resumeRun != null) result.resumeRun = resumeRun;
    if (provideKey != null) result.provideKey = provideKey;
    if (ping != null) result.ping = ping;
    return result;
  }

  ClientFrame._();

  factory ClientFrame.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ClientFrame()..mergeFromBuffer(data, registry);
  factory ClientFrame.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ClientFrame()..mergeFromJson(json, registry);

  static const $core.Map<$core.int, ClientFrame_Kind> _ClientFrame_KindByTag = {
    10: ClientFrame_Kind.runStart,
    11: ClientFrame_Kind.approvalDecision,
    12: ClientFrame_Kind.clientToolResult,
    13: ClientFrame_Kind.cancelRun,
    14: ClientFrame_Kind.resumeRun,
    15: ClientFrame_Kind.provideKey,
    16: ClientFrame_Kind.ping,
    0: ClientFrame_Kind.notSet
  };
  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ClientFrame',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'cloud_agent.v1'),
      createEmptyInstance: ClientFrame.$_createMessage)
    ..oo(0, [10, 11, 12, 13, 14, 15, 16])
    ..aI(1, _omitFieldNames ? '' : 'version', fieldType: $pb.PbFieldType.OU3)
    ..aOS(2, _omitFieldNames ? '' : 'runId')
    ..aOM<RunStart>(10, _omitFieldNames ? '' : 'runStart',
        subBuilder: RunStart.$_createMessage)
    ..aOM<ApprovalDecision>(11, _omitFieldNames ? '' : 'approvalDecision',
        subBuilder: ApprovalDecision.$_createMessage)
    ..aOM<ClientToolResult>(12, _omitFieldNames ? '' : 'clientToolResult',
        subBuilder: ClientToolResult.$_createMessage)
    ..aOM<CancelRun>(13, _omitFieldNames ? '' : 'cancelRun',
        subBuilder: CancelRun.$_createMessage)
    ..aOM<ResumeRun>(14, _omitFieldNames ? '' : 'resumeRun',
        subBuilder: ResumeRun.$_createMessage)
    ..aOM<ProvideKey>(15, _omitFieldNames ? '' : 'provideKey',
        subBuilder: ProvideKey.$_createMessage)
    ..aOM<Ping>(16, _omitFieldNames ? '' : 'ping',
        subBuilder: Ping.$_createMessage)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ClientFrame clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ClientFrame copyWith(void Function(ClientFrame) updates) =>
      super.copyWith((message) => updates(message as ClientFrame))
          as ClientFrame;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use ClientFrame() / ClientFrame.new instead')
  static ClientFrame create() => ClientFrame._();
  static $pb.GeneratedMessage $_createMessage() => ClientFrame._();
  @$core.override
  ClientFrame createEmptyInstance() => ClientFrame._();
  @$core.pragma('dart2js:noInline')
  static ClientFrame getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<ClientFrame>(
          ClientFrame.$_createMessage);
  static ClientFrame? _defaultInstance;

  @$pb.TagNumber(10)
  @$pb.TagNumber(11)
  @$pb.TagNumber(12)
  @$pb.TagNumber(13)
  @$pb.TagNumber(14)
  @$pb.TagNumber(15)
  @$pb.TagNumber(16)
  ClientFrame_Kind whichKind() => _ClientFrame_KindByTag[$_whichOneof(0)]!;
  @$pb.TagNumber(10)
  @$pb.TagNumber(11)
  @$pb.TagNumber(12)
  @$pb.TagNumber(13)
  @$pb.TagNumber(14)
  @$pb.TagNumber(15)
  @$pb.TagNumber(16)
  void clearKind() => $_clearField($_whichOneof(0));

  @$pb.TagNumber(1)
  $core.int get version => $_getIZ(0);
  @$pb.TagNumber(1)
  set version($core.int value) => $_setUnsignedInt32(0, value);
  @$pb.TagNumber(1)
  $core.bool hasVersion() => $_has(0);
  @$pb.TagNumber(1)
  void clearVersion() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get runId => $_getSZ(1);
  @$pb.TagNumber(2)
  set runId($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasRunId() => $_has(1);
  @$pb.TagNumber(2)
  void clearRunId() => $_clearField(2);

  @$pb.TagNumber(10)
  RunStart get runStart => $_getN(2);
  @$pb.TagNumber(10)
  set runStart(RunStart value) => $_setField(10, value);
  @$pb.TagNumber(10)
  $core.bool hasRunStart() => $_has(2);
  @$pb.TagNumber(10)
  void clearRunStart() => $_clearField(10);
  @$pb.TagNumber(10)
  RunStart ensureRunStart() => $_ensure(2);

  @$pb.TagNumber(11)
  ApprovalDecision get approvalDecision => $_getN(3);
  @$pb.TagNumber(11)
  set approvalDecision(ApprovalDecision value) => $_setField(11, value);
  @$pb.TagNumber(11)
  $core.bool hasApprovalDecision() => $_has(3);
  @$pb.TagNumber(11)
  void clearApprovalDecision() => $_clearField(11);
  @$pb.TagNumber(11)
  ApprovalDecision ensureApprovalDecision() => $_ensure(3);

  @$pb.TagNumber(12)
  ClientToolResult get clientToolResult => $_getN(4);
  @$pb.TagNumber(12)
  set clientToolResult(ClientToolResult value) => $_setField(12, value);
  @$pb.TagNumber(12)
  $core.bool hasClientToolResult() => $_has(4);
  @$pb.TagNumber(12)
  void clearClientToolResult() => $_clearField(12);
  @$pb.TagNumber(12)
  ClientToolResult ensureClientToolResult() => $_ensure(4);

  @$pb.TagNumber(13)
  CancelRun get cancelRun => $_getN(5);
  @$pb.TagNumber(13)
  set cancelRun(CancelRun value) => $_setField(13, value);
  @$pb.TagNumber(13)
  $core.bool hasCancelRun() => $_has(5);
  @$pb.TagNumber(13)
  void clearCancelRun() => $_clearField(13);
  @$pb.TagNumber(13)
  CancelRun ensureCancelRun() => $_ensure(5);

  @$pb.TagNumber(14)
  ResumeRun get resumeRun => $_getN(6);
  @$pb.TagNumber(14)
  set resumeRun(ResumeRun value) => $_setField(14, value);
  @$pb.TagNumber(14)
  $core.bool hasResumeRun() => $_has(6);
  @$pb.TagNumber(14)
  void clearResumeRun() => $_clearField(14);
  @$pb.TagNumber(14)
  ResumeRun ensureResumeRun() => $_ensure(6);

  @$pb.TagNumber(15)
  ProvideKey get provideKey => $_getN(7);
  @$pb.TagNumber(15)
  set provideKey(ProvideKey value) => $_setField(15, value);
  @$pb.TagNumber(15)
  $core.bool hasProvideKey() => $_has(7);
  @$pb.TagNumber(15)
  void clearProvideKey() => $_clearField(15);
  @$pb.TagNumber(15)
  ProvideKey ensureProvideKey() => $_ensure(7);

  @$pb.TagNumber(16)
  Ping get ping => $_getN(8);
  @$pb.TagNumber(16)
  set ping(Ping value) => $_setField(16, value);
  @$pb.TagNumber(16)
  $core.bool hasPing() => $_has(8);
  @$pb.TagNumber(16)
  void clearPing() => $_clearField(16);
  @$pb.TagNumber(16)
  Ping ensurePing() => $_ensure(8);
}

enum ServerFrame_Kind {
  ready,
  textDelta,
  traceEvent,
  approvalRequest,
  clientToolCall,
  runStateChanged,
  runCompleted,
  protocolError,
  pong,
  notSet
}

class ServerFrame extends $pb.GeneratedMessage {
  factory ServerFrame({
    $core.int? version,
    $fixnum.Int64? seq,
    $core.String? runId,
    $fixnum.Int64? timestampMs,
    Ready? ready,
    TextDelta? textDelta,
    TraceEvent? traceEvent,
    ApprovalRequest? approvalRequest,
    ClientToolCall? clientToolCall,
    RunStateChanged? runStateChanged,
    RunCompleted? runCompleted,
    ProtocolError? protocolError,
    Pong? pong,
  }) {
    final result = ServerFrame._();
    if (version != null) result.version = version;
    if (seq != null) result.seq = seq;
    if (runId != null) result.runId = runId;
    if (timestampMs != null) result.timestampMs = timestampMs;
    if (ready != null) result.ready = ready;
    if (textDelta != null) result.textDelta = textDelta;
    if (traceEvent != null) result.traceEvent = traceEvent;
    if (approvalRequest != null) result.approvalRequest = approvalRequest;
    if (clientToolCall != null) result.clientToolCall = clientToolCall;
    if (runStateChanged != null) result.runStateChanged = runStateChanged;
    if (runCompleted != null) result.runCompleted = runCompleted;
    if (protocolError != null) result.protocolError = protocolError;
    if (pong != null) result.pong = pong;
    return result;
  }

  ServerFrame._();

  factory ServerFrame.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ServerFrame()..mergeFromBuffer(data, registry);
  factory ServerFrame.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ServerFrame()..mergeFromJson(json, registry);

  static const $core.Map<$core.int, ServerFrame_Kind> _ServerFrame_KindByTag = {
    10: ServerFrame_Kind.ready,
    11: ServerFrame_Kind.textDelta,
    12: ServerFrame_Kind.traceEvent,
    13: ServerFrame_Kind.approvalRequest,
    14: ServerFrame_Kind.clientToolCall,
    15: ServerFrame_Kind.runStateChanged,
    16: ServerFrame_Kind.runCompleted,
    17: ServerFrame_Kind.protocolError,
    18: ServerFrame_Kind.pong,
    0: ServerFrame_Kind.notSet
  };
  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ServerFrame',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'cloud_agent.v1'),
      createEmptyInstance: ServerFrame.$_createMessage)
    ..oo(0, [10, 11, 12, 13, 14, 15, 16, 17, 18])
    ..aI(1, _omitFieldNames ? '' : 'version', fieldType: $pb.PbFieldType.OU3)
    ..a<$fixnum.Int64>(2, _omitFieldNames ? '' : 'seq', $pb.PbFieldType.OU6,
        defaultOrMaker: $fixnum.Int64.ZERO)
    ..aOS(3, _omitFieldNames ? '' : 'runId')
    ..aInt64(4, _omitFieldNames ? '' : 'timestampMs')
    ..aOM<Ready>(10, _omitFieldNames ? '' : 'ready',
        subBuilder: Ready.$_createMessage)
    ..aOM<TextDelta>(11, _omitFieldNames ? '' : 'textDelta',
        subBuilder: TextDelta.$_createMessage)
    ..aOM<TraceEvent>(12, _omitFieldNames ? '' : 'traceEvent',
        subBuilder: TraceEvent.$_createMessage)
    ..aOM<ApprovalRequest>(13, _omitFieldNames ? '' : 'approvalRequest',
        subBuilder: ApprovalRequest.$_createMessage)
    ..aOM<ClientToolCall>(14, _omitFieldNames ? '' : 'clientToolCall',
        subBuilder: ClientToolCall.$_createMessage)
    ..aOM<RunStateChanged>(15, _omitFieldNames ? '' : 'runStateChanged',
        subBuilder: RunStateChanged.$_createMessage)
    ..aOM<RunCompleted>(16, _omitFieldNames ? '' : 'runCompleted',
        subBuilder: RunCompleted.$_createMessage)
    ..aOM<ProtocolError>(17, _omitFieldNames ? '' : 'protocolError',
        subBuilder: ProtocolError.$_createMessage)
    ..aOM<Pong>(18, _omitFieldNames ? '' : 'pong',
        subBuilder: Pong.$_createMessage)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ServerFrame clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ServerFrame copyWith(void Function(ServerFrame) updates) =>
      super.copyWith((message) => updates(message as ServerFrame))
          as ServerFrame;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use ServerFrame() / ServerFrame.new instead')
  static ServerFrame create() => ServerFrame._();
  static $pb.GeneratedMessage $_createMessage() => ServerFrame._();
  @$core.override
  ServerFrame createEmptyInstance() => ServerFrame._();
  @$core.pragma('dart2js:noInline')
  static ServerFrame getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<ServerFrame>(
          ServerFrame.$_createMessage);
  static ServerFrame? _defaultInstance;

  @$pb.TagNumber(10)
  @$pb.TagNumber(11)
  @$pb.TagNumber(12)
  @$pb.TagNumber(13)
  @$pb.TagNumber(14)
  @$pb.TagNumber(15)
  @$pb.TagNumber(16)
  @$pb.TagNumber(17)
  @$pb.TagNumber(18)
  ServerFrame_Kind whichKind() => _ServerFrame_KindByTag[$_whichOneof(0)]!;
  @$pb.TagNumber(10)
  @$pb.TagNumber(11)
  @$pb.TagNumber(12)
  @$pb.TagNumber(13)
  @$pb.TagNumber(14)
  @$pb.TagNumber(15)
  @$pb.TagNumber(16)
  @$pb.TagNumber(17)
  @$pb.TagNumber(18)
  void clearKind() => $_clearField($_whichOneof(0));

  @$pb.TagNumber(1)
  $core.int get version => $_getIZ(0);
  @$pb.TagNumber(1)
  set version($core.int value) => $_setUnsignedInt32(0, value);
  @$pb.TagNumber(1)
  $core.bool hasVersion() => $_has(0);
  @$pb.TagNumber(1)
  void clearVersion() => $_clearField(1);

  @$pb.TagNumber(2)
  $fixnum.Int64 get seq => $_getI64(1);
  @$pb.TagNumber(2)
  set seq($fixnum.Int64 value) => $_setInt64(1, value);
  @$pb.TagNumber(2)
  $core.bool hasSeq() => $_has(1);
  @$pb.TagNumber(2)
  void clearSeq() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get runId => $_getSZ(2);
  @$pb.TagNumber(3)
  set runId($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasRunId() => $_has(2);
  @$pb.TagNumber(3)
  void clearRunId() => $_clearField(3);

  @$pb.TagNumber(4)
  $fixnum.Int64 get timestampMs => $_getI64(3);
  @$pb.TagNumber(4)
  set timestampMs($fixnum.Int64 value) => $_setInt64(3, value);
  @$pb.TagNumber(4)
  $core.bool hasTimestampMs() => $_has(3);
  @$pb.TagNumber(4)
  void clearTimestampMs() => $_clearField(4);

  @$pb.TagNumber(10)
  Ready get ready => $_getN(4);
  @$pb.TagNumber(10)
  set ready(Ready value) => $_setField(10, value);
  @$pb.TagNumber(10)
  $core.bool hasReady() => $_has(4);
  @$pb.TagNumber(10)
  void clearReady() => $_clearField(10);
  @$pb.TagNumber(10)
  Ready ensureReady() => $_ensure(4);

  @$pb.TagNumber(11)
  TextDelta get textDelta => $_getN(5);
  @$pb.TagNumber(11)
  set textDelta(TextDelta value) => $_setField(11, value);
  @$pb.TagNumber(11)
  $core.bool hasTextDelta() => $_has(5);
  @$pb.TagNumber(11)
  void clearTextDelta() => $_clearField(11);
  @$pb.TagNumber(11)
  TextDelta ensureTextDelta() => $_ensure(5);

  @$pb.TagNumber(12)
  TraceEvent get traceEvent => $_getN(6);
  @$pb.TagNumber(12)
  set traceEvent(TraceEvent value) => $_setField(12, value);
  @$pb.TagNumber(12)
  $core.bool hasTraceEvent() => $_has(6);
  @$pb.TagNumber(12)
  void clearTraceEvent() => $_clearField(12);
  @$pb.TagNumber(12)
  TraceEvent ensureTraceEvent() => $_ensure(6);

  @$pb.TagNumber(13)
  ApprovalRequest get approvalRequest => $_getN(7);
  @$pb.TagNumber(13)
  set approvalRequest(ApprovalRequest value) => $_setField(13, value);
  @$pb.TagNumber(13)
  $core.bool hasApprovalRequest() => $_has(7);
  @$pb.TagNumber(13)
  void clearApprovalRequest() => $_clearField(13);
  @$pb.TagNumber(13)
  ApprovalRequest ensureApprovalRequest() => $_ensure(7);

  @$pb.TagNumber(14)
  ClientToolCall get clientToolCall => $_getN(8);
  @$pb.TagNumber(14)
  set clientToolCall(ClientToolCall value) => $_setField(14, value);
  @$pb.TagNumber(14)
  $core.bool hasClientToolCall() => $_has(8);
  @$pb.TagNumber(14)
  void clearClientToolCall() => $_clearField(14);
  @$pb.TagNumber(14)
  ClientToolCall ensureClientToolCall() => $_ensure(8);

  @$pb.TagNumber(15)
  RunStateChanged get runStateChanged => $_getN(9);
  @$pb.TagNumber(15)
  set runStateChanged(RunStateChanged value) => $_setField(15, value);
  @$pb.TagNumber(15)
  $core.bool hasRunStateChanged() => $_has(9);
  @$pb.TagNumber(15)
  void clearRunStateChanged() => $_clearField(15);
  @$pb.TagNumber(15)
  RunStateChanged ensureRunStateChanged() => $_ensure(9);

  @$pb.TagNumber(16)
  RunCompleted get runCompleted => $_getN(10);
  @$pb.TagNumber(16)
  set runCompleted(RunCompleted value) => $_setField(16, value);
  @$pb.TagNumber(16)
  $core.bool hasRunCompleted() => $_has(10);
  @$pb.TagNumber(16)
  void clearRunCompleted() => $_clearField(16);
  @$pb.TagNumber(16)
  RunCompleted ensureRunCompleted() => $_ensure(10);

  @$pb.TagNumber(17)
  ProtocolError get protocolError => $_getN(11);
  @$pb.TagNumber(17)
  set protocolError(ProtocolError value) => $_setField(17, value);
  @$pb.TagNumber(17)
  $core.bool hasProtocolError() => $_has(11);
  @$pb.TagNumber(17)
  void clearProtocolError() => $_clearField(17);
  @$pb.TagNumber(17)
  ProtocolError ensureProtocolError() => $_ensure(11);

  @$pb.TagNumber(18)
  Pong get pong => $_getN(12);
  @$pb.TagNumber(18)
  set pong(Pong value) => $_setField(18, value);
  @$pb.TagNumber(18)
  $core.bool hasPong() => $_has(12);
  @$pb.TagNumber(18)
  void clearPong() => $_clearField(18);
  @$pb.TagNumber(18)
  Pong ensurePong() => $_ensure(12);
}

class Ready extends $pb.GeneratedMessage {
  factory Ready({
    $core.String? accountId,
    $core.String? sandboxId,
    $core.int? heartbeatIntervalS,
    $core.int? awaitingClientTimeoutS,
  }) {
    final result = Ready._();
    if (accountId != null) result.accountId = accountId;
    if (sandboxId != null) result.sandboxId = sandboxId;
    if (heartbeatIntervalS != null)
      result.heartbeatIntervalS = heartbeatIntervalS;
    if (awaitingClientTimeoutS != null)
      result.awaitingClientTimeoutS = awaitingClientTimeoutS;
    return result;
  }

  Ready._();

  factory Ready.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      Ready()..mergeFromBuffer(data, registry);
  factory Ready.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      Ready()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'Ready',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'cloud_agent.v1'),
      createEmptyInstance: Ready.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'accountId')
    ..aOS(2, _omitFieldNames ? '' : 'sandboxId')
    ..aI(3, _omitFieldNames ? '' : 'heartbeatIntervalS',
        fieldType: $pb.PbFieldType.OU3)
    ..aI(4, _omitFieldNames ? '' : 'awaitingClientTimeoutS',
        fieldType: $pb.PbFieldType.OU3)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Ready clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Ready copyWith(void Function(Ready) updates) =>
      super.copyWith((message) => updates(message as Ready)) as Ready;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use Ready() / Ready.new instead')
  static Ready create() => Ready._();
  static $pb.GeneratedMessage $_createMessage() => Ready._();
  @$core.override
  Ready createEmptyInstance() => Ready._();
  @$core.pragma('dart2js:noInline')
  static Ready getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<Ready>(Ready.$_createMessage);
  static Ready? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get accountId => $_getSZ(0);
  @$pb.TagNumber(1)
  set accountId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasAccountId() => $_has(0);
  @$pb.TagNumber(1)
  void clearAccountId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get sandboxId => $_getSZ(1);
  @$pb.TagNumber(2)
  set sandboxId($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasSandboxId() => $_has(1);
  @$pb.TagNumber(2)
  void clearSandboxId() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.int get heartbeatIntervalS => $_getIZ(2);
  @$pb.TagNumber(3)
  set heartbeatIntervalS($core.int value) => $_setUnsignedInt32(2, value);
  @$pb.TagNumber(3)
  $core.bool hasHeartbeatIntervalS() => $_has(2);
  @$pb.TagNumber(3)
  void clearHeartbeatIntervalS() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.int get awaitingClientTimeoutS => $_getIZ(3);
  @$pb.TagNumber(4)
  set awaitingClientTimeoutS($core.int value) => $_setUnsignedInt32(3, value);
  @$pb.TagNumber(4)
  $core.bool hasAwaitingClientTimeoutS() => $_has(3);
  @$pb.TagNumber(4)
  void clearAwaitingClientTimeoutS() => $_clearField(4);
}

class RunStart extends $pb.GeneratedMessage {
  factory RunStart({
    $core.String? chatId,
    $core.String? model,
    $core.String? providerBaseUrl,
    $core.String? apiFormat,
    $core.String? apiKey,
    $core.String? userRequest,
    $core.String? messagesJson,
    $core.Iterable<$core.String>? allowedTools,
    $core.Iterable<TargetBindingSnapshot>? targetBindings,
    $core.Iterable<$core.String>? memorySources,
    $core.bool? planMode,
    $core.bool? hasApprovedPlan,
    $core.String? approvedPlanJson,
    $core.bool? forceContextCompression,
    $core.String? language,
  }) {
    final result = RunStart._();
    if (chatId != null) result.chatId = chatId;
    if (model != null) result.model = model;
    if (providerBaseUrl != null) result.providerBaseUrl = providerBaseUrl;
    if (apiFormat != null) result.apiFormat = apiFormat;
    if (apiKey != null) result.apiKey = apiKey;
    if (userRequest != null) result.userRequest = userRequest;
    if (messagesJson != null) result.messagesJson = messagesJson;
    if (allowedTools != null) result.allowedTools.addAll(allowedTools);
    if (targetBindings != null) result.targetBindings.addAll(targetBindings);
    if (memorySources != null) result.memorySources.addAll(memorySources);
    if (planMode != null) result.planMode = planMode;
    if (hasApprovedPlan != null) result.hasApprovedPlan = hasApprovedPlan;
    if (approvedPlanJson != null) result.approvedPlanJson = approvedPlanJson;
    if (forceContextCompression != null)
      result.forceContextCompression = forceContextCompression;
    if (language != null) result.language = language;
    return result;
  }

  RunStart._();

  factory RunStart.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      RunStart()..mergeFromBuffer(data, registry);
  factory RunStart.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      RunStart()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'RunStart',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'cloud_agent.v1'),
      createEmptyInstance: RunStart.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'chatId')
    ..aOS(2, _omitFieldNames ? '' : 'model')
    ..aOS(3, _omitFieldNames ? '' : 'providerBaseUrl')
    ..aOS(4, _omitFieldNames ? '' : 'apiFormat')
    ..aOS(5, _omitFieldNames ? '' : 'apiKey')
    ..aOS(6, _omitFieldNames ? '' : 'userRequest')
    ..aOS(7, _omitFieldNames ? '' : 'messagesJson')
    ..pPS(8, _omitFieldNames ? '' : 'allowedTools')
    ..pPM<TargetBindingSnapshot>(9, _omitFieldNames ? '' : 'targetBindings',
        subBuilder: TargetBindingSnapshot.$_createMessage)
    ..pPS(10, _omitFieldNames ? '' : 'memorySources')
    ..aOB(11, _omitFieldNames ? '' : 'planMode')
    ..aOB(12, _omitFieldNames ? '' : 'hasApprovedPlan')
    ..aOS(13, _omitFieldNames ? '' : 'approvedPlanJson')
    ..aOB(14, _omitFieldNames ? '' : 'forceContextCompression')
    ..aOS(15, _omitFieldNames ? '' : 'language')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  RunStart clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  RunStart copyWith(void Function(RunStart) updates) =>
      super.copyWith((message) => updates(message as RunStart)) as RunStart;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use RunStart() / RunStart.new instead')
  static RunStart create() => RunStart._();
  static $pb.GeneratedMessage $_createMessage() => RunStart._();
  @$core.override
  RunStart createEmptyInstance() => RunStart._();
  @$core.pragma('dart2js:noInline')
  static RunStart getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<RunStart>(RunStart.$_createMessage);
  static RunStart? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get chatId => $_getSZ(0);
  @$pb.TagNumber(1)
  set chatId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasChatId() => $_has(0);
  @$pb.TagNumber(1)
  void clearChatId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get model => $_getSZ(1);
  @$pb.TagNumber(2)
  set model($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasModel() => $_has(1);
  @$pb.TagNumber(2)
  void clearModel() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get providerBaseUrl => $_getSZ(2);
  @$pb.TagNumber(3)
  set providerBaseUrl($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasProviderBaseUrl() => $_has(2);
  @$pb.TagNumber(3)
  void clearProviderBaseUrl() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get apiFormat => $_getSZ(3);
  @$pb.TagNumber(4)
  set apiFormat($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasApiFormat() => $_has(3);
  @$pb.TagNumber(4)
  void clearApiFormat() => $_clearField(4);

  /// Ephemeral BYOK secret; held in Sandbox process memory only, never persisted or logged.
  @$pb.TagNumber(5)
  $core.String get apiKey => $_getSZ(4);
  @$pb.TagNumber(5)
  set apiKey($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasApiKey() => $_has(4);
  @$pb.TagNumber(5)
  void clearApiKey() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.String get userRequest => $_getSZ(5);
  @$pb.TagNumber(6)
  set userRequest($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasUserRequest() => $_has(5);
  @$pb.TagNumber(6)
  void clearUserRequest() => $_clearField(6);

  @$pb.TagNumber(7)
  $core.String get messagesJson => $_getSZ(6);
  @$pb.TagNumber(7)
  set messagesJson($core.String value) => $_setString(6, value);
  @$pb.TagNumber(7)
  $core.bool hasMessagesJson() => $_has(6);
  @$pb.TagNumber(7)
  void clearMessagesJson() => $_clearField(7);

  @$pb.TagNumber(8)
  $pb.PbList<$core.String> get allowedTools => $_getList(7);

  @$pb.TagNumber(9)
  $pb.PbList<TargetBindingSnapshot> get targetBindings => $_getList(8);

  @$pb.TagNumber(10)
  $pb.PbList<$core.String> get memorySources => $_getList(9);

  @$pb.TagNumber(11)
  $core.bool get planMode => $_getBF(10);
  @$pb.TagNumber(11)
  set planMode($core.bool value) => $_setBool(10, value);
  @$pb.TagNumber(11)
  $core.bool hasPlanMode() => $_has(10);
  @$pb.TagNumber(11)
  void clearPlanMode() => $_clearField(11);

  @$pb.TagNumber(12)
  $core.bool get hasApprovedPlan => $_getBF(11);
  @$pb.TagNumber(12)
  set hasApprovedPlan($core.bool value) => $_setBool(11, value);
  @$pb.TagNumber(12)
  $core.bool hasHasApprovedPlan() => $_has(11);
  @$pb.TagNumber(12)
  void clearHasApprovedPlan() => $_clearField(12);

  @$pb.TagNumber(13)
  $core.String get approvedPlanJson => $_getSZ(12);
  @$pb.TagNumber(13)
  set approvedPlanJson($core.String value) => $_setString(12, value);
  @$pb.TagNumber(13)
  $core.bool hasApprovedPlanJson() => $_has(12);
  @$pb.TagNumber(13)
  void clearApprovedPlanJson() => $_clearField(13);

  @$pb.TagNumber(14)
  $core.bool get forceContextCompression => $_getBF(13);
  @$pb.TagNumber(14)
  set forceContextCompression($core.bool value) => $_setBool(13, value);
  @$pb.TagNumber(14)
  $core.bool hasForceContextCompression() => $_has(13);
  @$pb.TagNumber(14)
  void clearForceContextCompression() => $_clearField(14);

  @$pb.TagNumber(15)
  $core.String get language => $_getSZ(14);
  @$pb.TagNumber(15)
  set language($core.String value) => $_setString(14, value);
  @$pb.TagNumber(15)
  $core.bool hasLanguage() => $_has(14);
  @$pb.TagNumber(15)
  void clearLanguage() => $_clearField(15);
}

/// Non-secret immutable snapshot of a remote SSH target for approval binding.
class TargetBindingSnapshot extends $pb.GeneratedMessage {
  factory TargetBindingSnapshot({
    $core.String? connectionId,
    $core.String? displayName,
    $core.String? hostFingerprint,
    $core.String? hostLabel,
  }) {
    final result = TargetBindingSnapshot._();
    if (connectionId != null) result.connectionId = connectionId;
    if (displayName != null) result.displayName = displayName;
    if (hostFingerprint != null) result.hostFingerprint = hostFingerprint;
    if (hostLabel != null) result.hostLabel = hostLabel;
    return result;
  }

  TargetBindingSnapshot._();

  factory TargetBindingSnapshot.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      TargetBindingSnapshot()..mergeFromBuffer(data, registry);
  factory TargetBindingSnapshot.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      TargetBindingSnapshot()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'TargetBindingSnapshot',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'cloud_agent.v1'),
      createEmptyInstance: TargetBindingSnapshot.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'connectionId')
    ..aOS(2, _omitFieldNames ? '' : 'displayName')
    ..aOS(3, _omitFieldNames ? '' : 'hostFingerprint')
    ..aOS(4, _omitFieldNames ? '' : 'hostLabel')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  TargetBindingSnapshot clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  TargetBindingSnapshot copyWith(
          void Function(TargetBindingSnapshot) updates) =>
      super.copyWith((message) => updates(message as TargetBindingSnapshot))
          as TargetBindingSnapshot;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated(
      'Use TargetBindingSnapshot() / TargetBindingSnapshot.new instead')
  static TargetBindingSnapshot create() => TargetBindingSnapshot._();
  static $pb.GeneratedMessage $_createMessage() => TargetBindingSnapshot._();
  @$core.override
  TargetBindingSnapshot createEmptyInstance() => TargetBindingSnapshot._();
  @$core.pragma('dart2js:noInline')
  static TargetBindingSnapshot getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<TargetBindingSnapshot>(
          TargetBindingSnapshot.$_createMessage);
  static TargetBindingSnapshot? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get connectionId => $_getSZ(0);
  @$pb.TagNumber(1)
  set connectionId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasConnectionId() => $_has(0);
  @$pb.TagNumber(1)
  void clearConnectionId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get displayName => $_getSZ(1);
  @$pb.TagNumber(2)
  set displayName($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasDisplayName() => $_has(1);
  @$pb.TagNumber(2)
  void clearDisplayName() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get hostFingerprint => $_getSZ(2);
  @$pb.TagNumber(3)
  set hostFingerprint($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasHostFingerprint() => $_has(2);
  @$pb.TagNumber(3)
  void clearHostFingerprint() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get hostLabel => $_getSZ(3);
  @$pb.TagNumber(4)
  set hostLabel($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasHostLabel() => $_has(3);
  @$pb.TagNumber(4)
  void clearHostLabel() => $_clearField(4);
}

class ApprovalRequest extends $pb.GeneratedMessage {
  factory ApprovalRequest({
    $core.String? approvalId,
    $core.String? toolName,
    $core.String? argumentsJson,
    $core.String? reason,
    $core.String? riskLevel,
    TargetBindingSnapshot? targetSnapshot,
    $fixnum.Int64? expiresAtMs,
  }) {
    final result = ApprovalRequest._();
    if (approvalId != null) result.approvalId = approvalId;
    if (toolName != null) result.toolName = toolName;
    if (argumentsJson != null) result.argumentsJson = argumentsJson;
    if (reason != null) result.reason = reason;
    if (riskLevel != null) result.riskLevel = riskLevel;
    if (targetSnapshot != null) result.targetSnapshot = targetSnapshot;
    if (expiresAtMs != null) result.expiresAtMs = expiresAtMs;
    return result;
  }

  ApprovalRequest._();

  factory ApprovalRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ApprovalRequest()..mergeFromBuffer(data, registry);
  factory ApprovalRequest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ApprovalRequest()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ApprovalRequest',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'cloud_agent.v1'),
      createEmptyInstance: ApprovalRequest.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'approvalId')
    ..aOS(2, _omitFieldNames ? '' : 'toolName')
    ..aOS(3, _omitFieldNames ? '' : 'argumentsJson')
    ..aOS(4, _omitFieldNames ? '' : 'reason')
    ..aOS(5, _omitFieldNames ? '' : 'riskLevel')
    ..aOM<TargetBindingSnapshot>(6, _omitFieldNames ? '' : 'targetSnapshot',
        subBuilder: TargetBindingSnapshot.$_createMessage)
    ..aInt64(7, _omitFieldNames ? '' : 'expiresAtMs')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ApprovalRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ApprovalRequest copyWith(void Function(ApprovalRequest) updates) =>
      super.copyWith((message) => updates(message as ApprovalRequest))
          as ApprovalRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use ApprovalRequest() / ApprovalRequest.new instead')
  static ApprovalRequest create() => ApprovalRequest._();
  static $pb.GeneratedMessage $_createMessage() => ApprovalRequest._();
  @$core.override
  ApprovalRequest createEmptyInstance() => ApprovalRequest._();
  @$core.pragma('dart2js:noInline')
  static ApprovalRequest getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<ApprovalRequest>(
          ApprovalRequest.$_createMessage);
  static ApprovalRequest? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get approvalId => $_getSZ(0);
  @$pb.TagNumber(1)
  set approvalId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasApprovalId() => $_has(0);
  @$pb.TagNumber(1)
  void clearApprovalId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get toolName => $_getSZ(1);
  @$pb.TagNumber(2)
  set toolName($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasToolName() => $_has(1);
  @$pb.TagNumber(2)
  void clearToolName() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get argumentsJson => $_getSZ(2);
  @$pb.TagNumber(3)
  set argumentsJson($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasArgumentsJson() => $_has(2);
  @$pb.TagNumber(3)
  void clearArgumentsJson() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get reason => $_getSZ(3);
  @$pb.TagNumber(4)
  set reason($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasReason() => $_has(3);
  @$pb.TagNumber(4)
  void clearReason() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.String get riskLevel => $_getSZ(4);
  @$pb.TagNumber(5)
  set riskLevel($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasRiskLevel() => $_has(4);
  @$pb.TagNumber(5)
  void clearRiskLevel() => $_clearField(5);

  @$pb.TagNumber(6)
  TargetBindingSnapshot get targetSnapshot => $_getN(5);
  @$pb.TagNumber(6)
  set targetSnapshot(TargetBindingSnapshot value) => $_setField(6, value);
  @$pb.TagNumber(6)
  $core.bool hasTargetSnapshot() => $_has(5);
  @$pb.TagNumber(6)
  void clearTargetSnapshot() => $_clearField(6);
  @$pb.TagNumber(6)
  TargetBindingSnapshot ensureTargetSnapshot() => $_ensure(5);

  @$pb.TagNumber(7)
  $fixnum.Int64 get expiresAtMs => $_getI64(6);
  @$pb.TagNumber(7)
  set expiresAtMs($fixnum.Int64 value) => $_setInt64(6, value);
  @$pb.TagNumber(7)
  $core.bool hasExpiresAtMs() => $_has(6);
  @$pb.TagNumber(7)
  void clearExpiresAtMs() => $_clearField(7);
}

class ApprovalDecision extends $pb.GeneratedMessage {
  factory ApprovalDecision({
    $core.String? approvalId,
    ApprovalDecisionKind? decision,
    $core.String? denialReason,
  }) {
    final result = ApprovalDecision._();
    if (approvalId != null) result.approvalId = approvalId;
    if (decision != null) result.decision = decision;
    if (denialReason != null) result.denialReason = denialReason;
    return result;
  }

  ApprovalDecision._();

  factory ApprovalDecision.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ApprovalDecision()..mergeFromBuffer(data, registry);
  factory ApprovalDecision.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ApprovalDecision()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ApprovalDecision',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'cloud_agent.v1'),
      createEmptyInstance: ApprovalDecision.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'approvalId')
    ..aE<ApprovalDecisionKind>(2, _omitFieldNames ? '' : 'decision',
        enumValues: ApprovalDecisionKind.values)
    ..aOS(3, _omitFieldNames ? '' : 'denialReason')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ApprovalDecision clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ApprovalDecision copyWith(void Function(ApprovalDecision) updates) =>
      super.copyWith((message) => updates(message as ApprovalDecision))
          as ApprovalDecision;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use ApprovalDecision() / ApprovalDecision.new instead')
  static ApprovalDecision create() => ApprovalDecision._();
  static $pb.GeneratedMessage $_createMessage() => ApprovalDecision._();
  @$core.override
  ApprovalDecision createEmptyInstance() => ApprovalDecision._();
  @$core.pragma('dart2js:noInline')
  static ApprovalDecision getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<ApprovalDecision>(
          ApprovalDecision.$_createMessage);
  static ApprovalDecision? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get approvalId => $_getSZ(0);
  @$pb.TagNumber(1)
  set approvalId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasApprovalId() => $_has(0);
  @$pb.TagNumber(1)
  void clearApprovalId() => $_clearField(1);

  @$pb.TagNumber(2)
  ApprovalDecisionKind get decision => $_getN(1);
  @$pb.TagNumber(2)
  set decision(ApprovalDecisionKind value) => $_setField(2, value);
  @$pb.TagNumber(2)
  $core.bool hasDecision() => $_has(1);
  @$pb.TagNumber(2)
  void clearDecision() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get denialReason => $_getSZ(2);
  @$pb.TagNumber(3)
  set denialReason($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasDenialReason() => $_has(2);
  @$pb.TagNumber(3)
  void clearDenialReason() => $_clearField(3);
}

class ClientToolCall extends $pb.GeneratedMessage {
  factory ClientToolCall({
    $core.String? callId,
    $core.String? toolName,
    $core.String? argumentsJson,
    TargetBindingSnapshot? targetSnapshot,
    $core.int? timeoutMs,
  }) {
    final result = ClientToolCall._();
    if (callId != null) result.callId = callId;
    if (toolName != null) result.toolName = toolName;
    if (argumentsJson != null) result.argumentsJson = argumentsJson;
    if (targetSnapshot != null) result.targetSnapshot = targetSnapshot;
    if (timeoutMs != null) result.timeoutMs = timeoutMs;
    return result;
  }

  ClientToolCall._();

  factory ClientToolCall.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ClientToolCall()..mergeFromBuffer(data, registry);
  factory ClientToolCall.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ClientToolCall()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ClientToolCall',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'cloud_agent.v1'),
      createEmptyInstance: ClientToolCall.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'callId')
    ..aOS(2, _omitFieldNames ? '' : 'toolName')
    ..aOS(3, _omitFieldNames ? '' : 'argumentsJson')
    ..aOM<TargetBindingSnapshot>(4, _omitFieldNames ? '' : 'targetSnapshot',
        subBuilder: TargetBindingSnapshot.$_createMessage)
    ..aI(5, _omitFieldNames ? '' : 'timeoutMs', fieldType: $pb.PbFieldType.OU3)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ClientToolCall clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ClientToolCall copyWith(void Function(ClientToolCall) updates) =>
      super.copyWith((message) => updates(message as ClientToolCall))
          as ClientToolCall;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use ClientToolCall() / ClientToolCall.new instead')
  static ClientToolCall create() => ClientToolCall._();
  static $pb.GeneratedMessage $_createMessage() => ClientToolCall._();
  @$core.override
  ClientToolCall createEmptyInstance() => ClientToolCall._();
  @$core.pragma('dart2js:noInline')
  static ClientToolCall getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<ClientToolCall>(
          ClientToolCall.$_createMessage);
  static ClientToolCall? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get callId => $_getSZ(0);
  @$pb.TagNumber(1)
  set callId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasCallId() => $_has(0);
  @$pb.TagNumber(1)
  void clearCallId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get toolName => $_getSZ(1);
  @$pb.TagNumber(2)
  set toolName($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasToolName() => $_has(1);
  @$pb.TagNumber(2)
  void clearToolName() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get argumentsJson => $_getSZ(2);
  @$pb.TagNumber(3)
  set argumentsJson($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasArgumentsJson() => $_has(2);
  @$pb.TagNumber(3)
  void clearArgumentsJson() => $_clearField(3);

  @$pb.TagNumber(4)
  TargetBindingSnapshot get targetSnapshot => $_getN(3);
  @$pb.TagNumber(4)
  set targetSnapshot(TargetBindingSnapshot value) => $_setField(4, value);
  @$pb.TagNumber(4)
  $core.bool hasTargetSnapshot() => $_has(3);
  @$pb.TagNumber(4)
  void clearTargetSnapshot() => $_clearField(4);
  @$pb.TagNumber(4)
  TargetBindingSnapshot ensureTargetSnapshot() => $_ensure(3);

  @$pb.TagNumber(5)
  $core.int get timeoutMs => $_getIZ(4);
  @$pb.TagNumber(5)
  set timeoutMs($core.int value) => $_setUnsignedInt32(4, value);
  @$pb.TagNumber(5)
  $core.bool hasTimeoutMs() => $_has(4);
  @$pb.TagNumber(5)
  void clearTimeoutMs() => $_clearField(5);
}

class ClientToolResult extends $pb.GeneratedMessage {
  factory ClientToolResult({
    $core.String? callId,
    $core.bool? ok,
    $core.String? output,
    $core.String? errorCode,
    $core.String? errorMessage,
  }) {
    final result = ClientToolResult._();
    if (callId != null) result.callId = callId;
    if (ok != null) result.ok = ok;
    if (output != null) result.output = output;
    if (errorCode != null) result.errorCode = errorCode;
    if (errorMessage != null) result.errorMessage = errorMessage;
    return result;
  }

  ClientToolResult._();

  factory ClientToolResult.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ClientToolResult()..mergeFromBuffer(data, registry);
  factory ClientToolResult.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ClientToolResult()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ClientToolResult',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'cloud_agent.v1'),
      createEmptyInstance: ClientToolResult.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'callId')
    ..aOB(2, _omitFieldNames ? '' : 'ok')
    ..aOS(3, _omitFieldNames ? '' : 'output')
    ..aOS(4, _omitFieldNames ? '' : 'errorCode')
    ..aOS(5, _omitFieldNames ? '' : 'errorMessage')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ClientToolResult clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ClientToolResult copyWith(void Function(ClientToolResult) updates) =>
      super.copyWith((message) => updates(message as ClientToolResult))
          as ClientToolResult;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use ClientToolResult() / ClientToolResult.new instead')
  static ClientToolResult create() => ClientToolResult._();
  static $pb.GeneratedMessage $_createMessage() => ClientToolResult._();
  @$core.override
  ClientToolResult createEmptyInstance() => ClientToolResult._();
  @$core.pragma('dart2js:noInline')
  static ClientToolResult getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<ClientToolResult>(
          ClientToolResult.$_createMessage);
  static ClientToolResult? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get callId => $_getSZ(0);
  @$pb.TagNumber(1)
  set callId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasCallId() => $_has(0);
  @$pb.TagNumber(1)
  void clearCallId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.bool get ok => $_getBF(1);
  @$pb.TagNumber(2)
  set ok($core.bool value) => $_setBool(1, value);
  @$pb.TagNumber(2)
  $core.bool hasOk() => $_has(1);
  @$pb.TagNumber(2)
  void clearOk() => $_clearField(2);

  /// Must be redacted by client-side ToolSecretPolicy before transmission.
  @$pb.TagNumber(3)
  $core.String get output => $_getSZ(2);
  @$pb.TagNumber(3)
  set output($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasOutput() => $_has(2);
  @$pb.TagNumber(3)
  void clearOutput() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get errorCode => $_getSZ(3);
  @$pb.TagNumber(4)
  set errorCode($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasErrorCode() => $_has(3);
  @$pb.TagNumber(4)
  void clearErrorCode() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.String get errorMessage => $_getSZ(4);
  @$pb.TagNumber(5)
  set errorMessage($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasErrorMessage() => $_has(4);
  @$pb.TagNumber(5)
  void clearErrorMessage() => $_clearField(5);
}

class CancelRun extends $pb.GeneratedMessage {
  factory CancelRun({
    $core.String? reason,
  }) {
    final result = CancelRun._();
    if (reason != null) result.reason = reason;
    return result;
  }

  CancelRun._();

  factory CancelRun.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      CancelRun()..mergeFromBuffer(data, registry);
  factory CancelRun.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      CancelRun()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'CancelRun',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'cloud_agent.v1'),
      createEmptyInstance: CancelRun.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'reason')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  CancelRun clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  CancelRun copyWith(void Function(CancelRun) updates) =>
      super.copyWith((message) => updates(message as CancelRun)) as CancelRun;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use CancelRun() / CancelRun.new instead')
  static CancelRun create() => CancelRun._();
  static $pb.GeneratedMessage $_createMessage() => CancelRun._();
  @$core.override
  CancelRun createEmptyInstance() => CancelRun._();
  @$core.pragma('dart2js:noInline')
  static CancelRun getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<CancelRun>(CancelRun.$_createMessage);
  static CancelRun? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get reason => $_getSZ(0);
  @$pb.TagNumber(1)
  set reason($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasReason() => $_has(0);
  @$pb.TagNumber(1)
  void clearReason() => $_clearField(1);
}

class ResumeRun extends $pb.GeneratedMessage {
  factory ResumeRun({
    $core.String? chatId,
    $fixnum.Int64? lastSeq,
  }) {
    final result = ResumeRun._();
    if (chatId != null) result.chatId = chatId;
    if (lastSeq != null) result.lastSeq = lastSeq;
    return result;
  }

  ResumeRun._();

  factory ResumeRun.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ResumeRun()..mergeFromBuffer(data, registry);
  factory ResumeRun.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ResumeRun()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ResumeRun',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'cloud_agent.v1'),
      createEmptyInstance: ResumeRun.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'chatId')
    ..a<$fixnum.Int64>(2, _omitFieldNames ? '' : 'lastSeq', $pb.PbFieldType.OU6,
        defaultOrMaker: $fixnum.Int64.ZERO)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ResumeRun clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ResumeRun copyWith(void Function(ResumeRun) updates) =>
      super.copyWith((message) => updates(message as ResumeRun)) as ResumeRun;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use ResumeRun() / ResumeRun.new instead')
  static ResumeRun create() => ResumeRun._();
  static $pb.GeneratedMessage $_createMessage() => ResumeRun._();
  @$core.override
  ResumeRun createEmptyInstance() => ResumeRun._();
  @$core.pragma('dart2js:noInline')
  static ResumeRun getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ResumeRun>(ResumeRun.$_createMessage);
  static ResumeRun? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get chatId => $_getSZ(0);
  @$pb.TagNumber(1)
  set chatId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasChatId() => $_has(0);
  @$pb.TagNumber(1)
  void clearChatId() => $_clearField(1);

  @$pb.TagNumber(2)
  $fixnum.Int64 get lastSeq => $_getI64(1);
  @$pb.TagNumber(2)
  set lastSeq($fixnum.Int64 value) => $_setInt64(1, value);
  @$pb.TagNumber(2)
  $core.bool hasLastSeq() => $_has(1);
  @$pb.TagNumber(2)
  void clearLastSeq() => $_clearField(2);
}

class ProvideKey extends $pb.GeneratedMessage {
  factory ProvideKey({
    $core.String? apiKey,
    $core.String? providerBaseUrl,
    $core.String? apiFormat,
  }) {
    final result = ProvideKey._();
    if (apiKey != null) result.apiKey = apiKey;
    if (providerBaseUrl != null) result.providerBaseUrl = providerBaseUrl;
    if (apiFormat != null) result.apiFormat = apiFormat;
    return result;
  }

  ProvideKey._();

  factory ProvideKey.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ProvideKey()..mergeFromBuffer(data, registry);
  factory ProvideKey.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ProvideKey()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ProvideKey',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'cloud_agent.v1'),
      createEmptyInstance: ProvideKey.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'apiKey')
    ..aOS(2, _omitFieldNames ? '' : 'providerBaseUrl')
    ..aOS(3, _omitFieldNames ? '' : 'apiFormat')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ProvideKey clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ProvideKey copyWith(void Function(ProvideKey) updates) =>
      super.copyWith((message) => updates(message as ProvideKey)) as ProvideKey;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use ProvideKey() / ProvideKey.new instead')
  static ProvideKey create() => ProvideKey._();
  static $pb.GeneratedMessage $_createMessage() => ProvideKey._();
  @$core.override
  ProvideKey createEmptyInstance() => ProvideKey._();
  @$core.pragma('dart2js:noInline')
  static ProvideKey getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ProvideKey>(ProvideKey.$_createMessage);
  static ProvideKey? _defaultInstance;

  /// Ephemeral BYOK secret re-supplied after Sandbox restart/recovery.
  @$pb.TagNumber(1)
  $core.String get apiKey => $_getSZ(0);
  @$pb.TagNumber(1)
  set apiKey($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasApiKey() => $_has(0);
  @$pb.TagNumber(1)
  void clearApiKey() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get providerBaseUrl => $_getSZ(1);
  @$pb.TagNumber(2)
  set providerBaseUrl($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasProviderBaseUrl() => $_has(1);
  @$pb.TagNumber(2)
  void clearProviderBaseUrl() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get apiFormat => $_getSZ(2);
  @$pb.TagNumber(3)
  set apiFormat($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasApiFormat() => $_has(2);
  @$pb.TagNumber(3)
  void clearApiFormat() => $_clearField(3);
}

class TextDelta extends $pb.GeneratedMessage {
  factory TextDelta({
    $core.String? chunk,
  }) {
    final result = TextDelta._();
    if (chunk != null) result.chunk = chunk;
    return result;
  }

  TextDelta._();

  factory TextDelta.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      TextDelta()..mergeFromBuffer(data, registry);
  factory TextDelta.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      TextDelta()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'TextDelta',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'cloud_agent.v1'),
      createEmptyInstance: TextDelta.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'chunk')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  TextDelta clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  TextDelta copyWith(void Function(TextDelta) updates) =>
      super.copyWith((message) => updates(message as TextDelta)) as TextDelta;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use TextDelta() / TextDelta.new instead')
  static TextDelta create() => TextDelta._();
  static $pb.GeneratedMessage $_createMessage() => TextDelta._();
  @$core.override
  TextDelta createEmptyInstance() => TextDelta._();
  @$core.pragma('dart2js:noInline')
  static TextDelta getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<TextDelta>(TextDelta.$_createMessage);
  static TextDelta? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get chunk => $_getSZ(0);
  @$pb.TagNumber(1)
  set chunk($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasChunk() => $_has(0);
  @$pb.TagNumber(1)
  void clearChunk() => $_clearField(1);
}

class TraceEvent extends $pb.GeneratedMessage {
  factory TraceEvent({
    $core.String? eventType,
    $core.String? payloadJson,
  }) {
    final result = TraceEvent._();
    if (eventType != null) result.eventType = eventType;
    if (payloadJson != null) result.payloadJson = payloadJson;
    return result;
  }

  TraceEvent._();

  factory TraceEvent.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      TraceEvent()..mergeFromBuffer(data, registry);
  factory TraceEvent.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      TraceEvent()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'TraceEvent',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'cloud_agent.v1'),
      createEmptyInstance: TraceEvent.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'eventType')
    ..aOS(2, _omitFieldNames ? '' : 'payloadJson')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  TraceEvent clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  TraceEvent copyWith(void Function(TraceEvent) updates) =>
      super.copyWith((message) => updates(message as TraceEvent)) as TraceEvent;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use TraceEvent() / TraceEvent.new instead')
  static TraceEvent create() => TraceEvent._();
  static $pb.GeneratedMessage $_createMessage() => TraceEvent._();
  @$core.override
  TraceEvent createEmptyInstance() => TraceEvent._();
  @$core.pragma('dart2js:noInline')
  static TraceEvent getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<TraceEvent>(TraceEvent.$_createMessage);
  static TraceEvent? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get eventType => $_getSZ(0);
  @$pb.TagNumber(1)
  set eventType($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasEventType() => $_has(0);
  @$pb.TagNumber(1)
  void clearEventType() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get payloadJson => $_getSZ(1);
  @$pb.TagNumber(2)
  set payloadJson($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasPayloadJson() => $_has(1);
  @$pb.TagNumber(2)
  void clearPayloadJson() => $_clearField(2);
}

class RunStateChanged extends $pb.GeneratedMessage {
  factory RunStateChanged({
    RunState? state,
    $core.String? detail,
    $fixnum.Int64? deadlineMs,
  }) {
    final result = RunStateChanged._();
    if (state != null) result.state = state;
    if (detail != null) result.detail = detail;
    if (deadlineMs != null) result.deadlineMs = deadlineMs;
    return result;
  }

  RunStateChanged._();

  factory RunStateChanged.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      RunStateChanged()..mergeFromBuffer(data, registry);
  factory RunStateChanged.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      RunStateChanged()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'RunStateChanged',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'cloud_agent.v1'),
      createEmptyInstance: RunStateChanged.$_createMessage)
    ..aE<RunState>(1, _omitFieldNames ? '' : 'state',
        enumValues: RunState.values)
    ..aOS(2, _omitFieldNames ? '' : 'detail')
    ..aInt64(3, _omitFieldNames ? '' : 'deadlineMs')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  RunStateChanged clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  RunStateChanged copyWith(void Function(RunStateChanged) updates) =>
      super.copyWith((message) => updates(message as RunStateChanged))
          as RunStateChanged;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use RunStateChanged() / RunStateChanged.new instead')
  static RunStateChanged create() => RunStateChanged._();
  static $pb.GeneratedMessage $_createMessage() => RunStateChanged._();
  @$core.override
  RunStateChanged createEmptyInstance() => RunStateChanged._();
  @$core.pragma('dart2js:noInline')
  static RunStateChanged getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<RunStateChanged>(
          RunStateChanged.$_createMessage);
  static RunStateChanged? _defaultInstance;

  @$pb.TagNumber(1)
  RunState get state => $_getN(0);
  @$pb.TagNumber(1)
  set state(RunState value) => $_setField(1, value);
  @$pb.TagNumber(1)
  $core.bool hasState() => $_has(0);
  @$pb.TagNumber(1)
  void clearState() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get detail => $_getSZ(1);
  @$pb.TagNumber(2)
  set detail($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasDetail() => $_has(1);
  @$pb.TagNumber(2)
  void clearDetail() => $_clearField(2);

  @$pb.TagNumber(3)
  $fixnum.Int64 get deadlineMs => $_getI64(2);
  @$pb.TagNumber(3)
  set deadlineMs($fixnum.Int64 value) => $_setInt64(2, value);
  @$pb.TagNumber(3)
  $core.bool hasDeadlineMs() => $_has(2);
  @$pb.TagNumber(3)
  void clearDeadlineMs() => $_clearField(3);
}

class RunCompleted extends $pb.GeneratedMessage {
  factory RunCompleted({
    $core.String? finalOutcome,
    $core.String? statsJson,
    $core.String? errorCode,
    $core.String? errorMessage,
  }) {
    final result = RunCompleted._();
    if (finalOutcome != null) result.finalOutcome = finalOutcome;
    if (statsJson != null) result.statsJson = statsJson;
    if (errorCode != null) result.errorCode = errorCode;
    if (errorMessage != null) result.errorMessage = errorMessage;
    return result;
  }

  RunCompleted._();

  factory RunCompleted.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      RunCompleted()..mergeFromBuffer(data, registry);
  factory RunCompleted.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      RunCompleted()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'RunCompleted',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'cloud_agent.v1'),
      createEmptyInstance: RunCompleted.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'finalOutcome')
    ..aOS(2, _omitFieldNames ? '' : 'statsJson')
    ..aOS(3, _omitFieldNames ? '' : 'errorCode')
    ..aOS(4, _omitFieldNames ? '' : 'errorMessage')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  RunCompleted clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  RunCompleted copyWith(void Function(RunCompleted) updates) =>
      super.copyWith((message) => updates(message as RunCompleted))
          as RunCompleted;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use RunCompleted() / RunCompleted.new instead')
  static RunCompleted create() => RunCompleted._();
  static $pb.GeneratedMessage $_createMessage() => RunCompleted._();
  @$core.override
  RunCompleted createEmptyInstance() => RunCompleted._();
  @$core.pragma('dart2js:noInline')
  static RunCompleted getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<RunCompleted>(
          RunCompleted.$_createMessage);
  static RunCompleted? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get finalOutcome => $_getSZ(0);
  @$pb.TagNumber(1)
  set finalOutcome($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasFinalOutcome() => $_has(0);
  @$pb.TagNumber(1)
  void clearFinalOutcome() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get statsJson => $_getSZ(1);
  @$pb.TagNumber(2)
  set statsJson($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasStatsJson() => $_has(1);
  @$pb.TagNumber(2)
  void clearStatsJson() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get errorCode => $_getSZ(2);
  @$pb.TagNumber(3)
  set errorCode($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasErrorCode() => $_has(2);
  @$pb.TagNumber(3)
  void clearErrorCode() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get errorMessage => $_getSZ(3);
  @$pb.TagNumber(4)
  set errorMessage($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasErrorMessage() => $_has(3);
  @$pb.TagNumber(4)
  void clearErrorMessage() => $_clearField(4);
}

class ProtocolError extends $pb.GeneratedMessage {
  factory ProtocolError({
    ProtocolErrorCode? code,
    $core.String? message,
    $core.bool? fatal,
  }) {
    final result = ProtocolError._();
    if (code != null) result.code = code;
    if (message != null) result.message = message;
    if (fatal != null) result.fatal = fatal;
    return result;
  }

  ProtocolError._();

  factory ProtocolError.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ProtocolError()..mergeFromBuffer(data, registry);
  factory ProtocolError.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ProtocolError()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ProtocolError',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'cloud_agent.v1'),
      createEmptyInstance: ProtocolError.$_createMessage)
    ..aE<ProtocolErrorCode>(1, _omitFieldNames ? '' : 'code',
        enumValues: ProtocolErrorCode.values)
    ..aOS(2, _omitFieldNames ? '' : 'message')
    ..aOB(3, _omitFieldNames ? '' : 'fatal')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ProtocolError clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ProtocolError copyWith(void Function(ProtocolError) updates) =>
      super.copyWith((message) => updates(message as ProtocolError))
          as ProtocolError;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use ProtocolError() / ProtocolError.new instead')
  static ProtocolError create() => ProtocolError._();
  static $pb.GeneratedMessage $_createMessage() => ProtocolError._();
  @$core.override
  ProtocolError createEmptyInstance() => ProtocolError._();
  @$core.pragma('dart2js:noInline')
  static ProtocolError getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<ProtocolError>(
          ProtocolError.$_createMessage);
  static ProtocolError? _defaultInstance;

  @$pb.TagNumber(1)
  ProtocolErrorCode get code => $_getN(0);
  @$pb.TagNumber(1)
  set code(ProtocolErrorCode value) => $_setField(1, value);
  @$pb.TagNumber(1)
  $core.bool hasCode() => $_has(0);
  @$pb.TagNumber(1)
  void clearCode() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get message => $_getSZ(1);
  @$pb.TagNumber(2)
  set message($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasMessage() => $_has(1);
  @$pb.TagNumber(2)
  void clearMessage() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.bool get fatal => $_getBF(2);
  @$pb.TagNumber(3)
  set fatal($core.bool value) => $_setBool(2, value);
  @$pb.TagNumber(3)
  $core.bool hasFatal() => $_has(2);
  @$pb.TagNumber(3)
  void clearFatal() => $_clearField(3);
}

class Ping extends $pb.GeneratedMessage {
  factory Ping({
    $fixnum.Int64? clientTimeMs,
  }) {
    final result = Ping._();
    if (clientTimeMs != null) result.clientTimeMs = clientTimeMs;
    return result;
  }

  Ping._();

  factory Ping.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      Ping()..mergeFromBuffer(data, registry);
  factory Ping.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      Ping()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'Ping',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'cloud_agent.v1'),
      createEmptyInstance: Ping.$_createMessage)
    ..aInt64(1, _omitFieldNames ? '' : 'clientTimeMs')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Ping clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Ping copyWith(void Function(Ping) updates) =>
      super.copyWith((message) => updates(message as Ping)) as Ping;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use Ping() / Ping.new instead')
  static Ping create() => Ping._();
  static $pb.GeneratedMessage $_createMessage() => Ping._();
  @$core.override
  Ping createEmptyInstance() => Ping._();
  @$core.pragma('dart2js:noInline')
  static Ping getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<Ping>(Ping.$_createMessage);
  static Ping? _defaultInstance;

  @$pb.TagNumber(1)
  $fixnum.Int64 get clientTimeMs => $_getI64(0);
  @$pb.TagNumber(1)
  set clientTimeMs($fixnum.Int64 value) => $_setInt64(0, value);
  @$pb.TagNumber(1)
  $core.bool hasClientTimeMs() => $_has(0);
  @$pb.TagNumber(1)
  void clearClientTimeMs() => $_clearField(1);
}

class Pong extends $pb.GeneratedMessage {
  factory Pong({
    $fixnum.Int64? clientTimeMs,
    $fixnum.Int64? serverTimeMs,
  }) {
    final result = Pong._();
    if (clientTimeMs != null) result.clientTimeMs = clientTimeMs;
    if (serverTimeMs != null) result.serverTimeMs = serverTimeMs;
    return result;
  }

  Pong._();

  factory Pong.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      Pong()..mergeFromBuffer(data, registry);
  factory Pong.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      Pong()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'Pong',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'cloud_agent.v1'),
      createEmptyInstance: Pong.$_createMessage)
    ..aInt64(1, _omitFieldNames ? '' : 'clientTimeMs')
    ..aInt64(2, _omitFieldNames ? '' : 'serverTimeMs')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Pong clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Pong copyWith(void Function(Pong) updates) =>
      super.copyWith((message) => updates(message as Pong)) as Pong;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use Pong() / Pong.new instead')
  static Pong create() => Pong._();
  static $pb.GeneratedMessage $_createMessage() => Pong._();
  @$core.override
  Pong createEmptyInstance() => Pong._();
  @$core.pragma('dart2js:noInline')
  static Pong getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<Pong>(Pong.$_createMessage);
  static Pong? _defaultInstance;

  @$pb.TagNumber(1)
  $fixnum.Int64 get clientTimeMs => $_getI64(0);
  @$pb.TagNumber(1)
  set clientTimeMs($fixnum.Int64 value) => $_setInt64(0, value);
  @$pb.TagNumber(1)
  $core.bool hasClientTimeMs() => $_has(0);
  @$pb.TagNumber(1)
  void clearClientTimeMs() => $_clearField(1);

  @$pb.TagNumber(2)
  $fixnum.Int64 get serverTimeMs => $_getI64(1);
  @$pb.TagNumber(2)
  set serverTimeMs($fixnum.Int64 value) => $_setInt64(1, value);
  @$pb.TagNumber(2)
  $core.bool hasServerTimeMs() => $_has(1);
  @$pb.TagNumber(2)
  void clearServerTimeMs() => $_clearField(2);
}

const $core.bool _omitFieldNames =
    $core.bool.fromEnvironment('protobuf.omit_field_names');
const $core.bool _omitMessageNames =
    $core.bool.fromEnvironment('protobuf.omit_message_names');
