// This is a generated file - do not edit.
//
// Generated from cloud_agent.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_relative_imports
// ignore_for_file: unused_import

import 'dart:convert' as $convert;
import 'dart:core' as $core;
import 'dart:typed_data' as $typed_data;

@$core.Deprecated('Use approvalDecisionKindDescriptor instead')
const ApprovalDecisionKind$json = {
  '1': 'ApprovalDecisionKind',
  '2': [
    {'1': 'APPROVAL_DECISION_KIND_UNSPECIFIED', '2': 0},
    {'1': 'APPROVAL_DECISION_KIND_APPROVE_ONCE', '2': 1},
    {'1': 'APPROVAL_DECISION_KIND_APPROVE_SESSION', '2': 2},
    {'1': 'APPROVAL_DECISION_KIND_DENY', '2': 3},
  ],
};

/// Descriptor for `ApprovalDecisionKind`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List approvalDecisionKindDescriptor = $convert.base64Decode(
    'ChRBcHByb3ZhbERlY2lzaW9uS2luZBImCiJBUFBST1ZBTF9ERUNJU0lPTl9LSU5EX1VOU1BFQ0'
    'lGSUVEEAASJwojQVBQUk9WQUxfREVDSVNJT05fS0lORF9BUFBST1ZFX09OQ0UQARIqCiZBUFBS'
    'T1ZBTF9ERUNJU0lPTl9LSU5EX0FQUFJPVkVfU0VTU0lPThACEh8KG0FQUFJPVkFMX0RFQ0lTSU'
    '9OX0tJTkRfREVOWRAD');

@$core.Deprecated('Use runStateDescriptor instead')
const RunState$json = {
  '1': 'RunState',
  '2': [
    {'1': 'RUN_STATE_UNSPECIFIED', '2': 0},
    {'1': 'RUN_STATE_STARTING', '2': 1},
    {'1': 'RUN_STATE_RUNNING', '2': 2},
    {'1': 'RUN_STATE_AWAITING_CLIENT', '2': 3},
    {'1': 'RUN_STATE_AWAITING_KEY', '2': 4},
    {'1': 'RUN_STATE_COMPLETED', '2': 5},
    {'1': 'RUN_STATE_CANCELLED', '2': 6},
    {'1': 'RUN_STATE_FAILED', '2': 7},
  ],
};

/// Descriptor for `RunState`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List runStateDescriptor = $convert.base64Decode(
    'CghSdW5TdGF0ZRIZChVSVU5fU1RBVEVfVU5TUEVDSUZJRUQQABIWChJSVU5fU1RBVEVfU1RBUl'
    'RJTkcQARIVChFSVU5fU1RBVEVfUlVOTklORxACEh0KGVJVTl9TVEFURV9BV0FJVElOR19DTElF'
    'TlQQAxIaChZSVU5fU1RBVEVfQVdBSVRJTkdfS0VZEAQSFwoTUlVOX1NUQVRFX0NPTVBMRVRFRB'
    'AFEhcKE1JVTl9TVEFURV9DQU5DRUxMRUQQBhIUChBSVU5fU1RBVEVfRkFJTEVEEAc=');

@$core.Deprecated('Use protocolErrorCodeDescriptor instead')
const ProtocolErrorCode$json = {
  '1': 'ProtocolErrorCode',
  '2': [
    {'1': 'PROTOCOL_ERROR_CODE_UNSPECIFIED', '2': 0},
    {'1': 'PROTOCOL_ERROR_CODE_MALFORMED_FRAME', '2': 1},
    {'1': 'PROTOCOL_ERROR_CODE_UNSUPPORTED_VERSION', '2': 2},
    {'1': 'PROTOCOL_ERROR_CODE_UNAUTHORIZED', '2': 3},
    {'1': 'PROTOCOL_ERROR_CODE_QUOTA_EXCEEDED', '2': 4},
    {'1': 'PROTOCOL_ERROR_CODE_SANDBOX_UNAVAILABLE', '2': 5},
    {'1': 'PROTOCOL_ERROR_CODE_RUN_NOT_FOUND', '2': 6},
    {'1': 'PROTOCOL_ERROR_CODE_RATE_LIMITED', '2': 7},
  ],
};

/// Descriptor for `ProtocolErrorCode`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List protocolErrorCodeDescriptor = $convert.base64Decode(
    'ChFQcm90b2NvbEVycm9yQ29kZRIjCh9QUk9UT0NPTF9FUlJPUl9DT0RFX1VOU1BFQ0lGSUVEEA'
    'ASJwojUFJPVE9DT0xfRVJST1JfQ09ERV9NQUxGT1JNRURfRlJBTUUQARIrCidQUk9UT0NPTF9F'
    'UlJPUl9DT0RFX1VOU1VQUE9SVEVEX1ZFUlNJT04QAhIkCiBQUk9UT0NPTF9FUlJPUl9DT0RFX1'
    'VOQVVUSE9SSVpFRBADEiYKIlBST1RPQ09MX0VSUk9SX0NPREVfUVVPVEFfRVhDRUVERUQQBBIr'
    'CidQUk9UT0NPTF9FUlJPUl9DT0RFX1NBTkRCT1hfVU5BVkFJTEFCTEUQBRIlCiFQUk9UT0NPTF'
    '9FUlJPUl9DT0RFX1JVTl9OT1RfRk9VTkQQBhIkCiBQUk9UT0NPTF9FUlJPUl9DT0RFX1JBVEVf'
    'TElNSVRFRBAH');

@$core.Deprecated('Use clientFrameDescriptor instead')
const ClientFrame$json = {
  '1': 'ClientFrame',
  '2': [
    {'1': 'version', '3': 1, '4': 1, '5': 13, '10': 'version'},
    {'1': 'run_id', '3': 2, '4': 1, '5': 9, '10': 'runId'},
    {
      '1': 'run_start',
      '3': 10,
      '4': 1,
      '5': 11,
      '6': '.cloud_agent.v1.RunStart',
      '9': 0,
      '10': 'runStart'
    },
    {
      '1': 'approval_decision',
      '3': 11,
      '4': 1,
      '5': 11,
      '6': '.cloud_agent.v1.ApprovalDecision',
      '9': 0,
      '10': 'approvalDecision'
    },
    {
      '1': 'client_tool_result',
      '3': 12,
      '4': 1,
      '5': 11,
      '6': '.cloud_agent.v1.ClientToolResult',
      '9': 0,
      '10': 'clientToolResult'
    },
    {
      '1': 'cancel_run',
      '3': 13,
      '4': 1,
      '5': 11,
      '6': '.cloud_agent.v1.CancelRun',
      '9': 0,
      '10': 'cancelRun'
    },
    {
      '1': 'resume_run',
      '3': 14,
      '4': 1,
      '5': 11,
      '6': '.cloud_agent.v1.ResumeRun',
      '9': 0,
      '10': 'resumeRun'
    },
    {
      '1': 'provide_key',
      '3': 15,
      '4': 1,
      '5': 11,
      '6': '.cloud_agent.v1.ProvideKey',
      '9': 0,
      '10': 'provideKey'
    },
    {
      '1': 'ping',
      '3': 16,
      '4': 1,
      '5': 11,
      '6': '.cloud_agent.v1.Ping',
      '9': 0,
      '10': 'ping'
    },
  ],
  '8': [
    {'1': 'kind'},
  ],
};

/// Descriptor for `ClientFrame`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List clientFrameDescriptor = $convert.base64Decode(
    'CgtDbGllbnRGcmFtZRIYCgd2ZXJzaW9uGAEgASgNUgd2ZXJzaW9uEhUKBnJ1bl9pZBgCIAEoCV'
    'IFcnVuSWQSNwoJcnVuX3N0YXJ0GAogASgLMhguY2xvdWRfYWdlbnQudjEuUnVuU3RhcnRIAFII'
    'cnVuU3RhcnQSTwoRYXBwcm92YWxfZGVjaXNpb24YCyABKAsyIC5jbG91ZF9hZ2VudC52MS5BcH'
    'Byb3ZhbERlY2lzaW9uSABSEGFwcHJvdmFsRGVjaXNpb24SUAoSY2xpZW50X3Rvb2xfcmVzdWx0'
    'GAwgASgLMiAuY2xvdWRfYWdlbnQudjEuQ2xpZW50VG9vbFJlc3VsdEgAUhBjbGllbnRUb29sUm'
    'VzdWx0EjoKCmNhbmNlbF9ydW4YDSABKAsyGS5jbG91ZF9hZ2VudC52MS5DYW5jZWxSdW5IAFIJ'
    'Y2FuY2VsUnVuEjoKCnJlc3VtZV9ydW4YDiABKAsyGS5jbG91ZF9hZ2VudC52MS5SZXN1bWVSdW'
    '5IAFIJcmVzdW1lUnVuEj0KC3Byb3ZpZGVfa2V5GA8gASgLMhouY2xvdWRfYWdlbnQudjEuUHJv'
    'dmlkZUtleUgAUgpwcm92aWRlS2V5EioKBHBpbmcYECABKAsyFC5jbG91ZF9hZ2VudC52MS5QaW'
    '5nSABSBHBpbmdCBgoEa2luZA==');

@$core.Deprecated('Use serverFrameDescriptor instead')
const ServerFrame$json = {
  '1': 'ServerFrame',
  '2': [
    {'1': 'version', '3': 1, '4': 1, '5': 13, '10': 'version'},
    {'1': 'seq', '3': 2, '4': 1, '5': 4, '10': 'seq'},
    {'1': 'run_id', '3': 3, '4': 1, '5': 9, '10': 'runId'},
    {'1': 'timestamp_ms', '3': 4, '4': 1, '5': 3, '10': 'timestampMs'},
    {
      '1': 'ready',
      '3': 10,
      '4': 1,
      '5': 11,
      '6': '.cloud_agent.v1.Ready',
      '9': 0,
      '10': 'ready'
    },
    {
      '1': 'text_delta',
      '3': 11,
      '4': 1,
      '5': 11,
      '6': '.cloud_agent.v1.TextDelta',
      '9': 0,
      '10': 'textDelta'
    },
    {
      '1': 'trace_event',
      '3': 12,
      '4': 1,
      '5': 11,
      '6': '.cloud_agent.v1.TraceEvent',
      '9': 0,
      '10': 'traceEvent'
    },
    {
      '1': 'approval_request',
      '3': 13,
      '4': 1,
      '5': 11,
      '6': '.cloud_agent.v1.ApprovalRequest',
      '9': 0,
      '10': 'approvalRequest'
    },
    {
      '1': 'client_tool_call',
      '3': 14,
      '4': 1,
      '5': 11,
      '6': '.cloud_agent.v1.ClientToolCall',
      '9': 0,
      '10': 'clientToolCall'
    },
    {
      '1': 'run_state_changed',
      '3': 15,
      '4': 1,
      '5': 11,
      '6': '.cloud_agent.v1.RunStateChanged',
      '9': 0,
      '10': 'runStateChanged'
    },
    {
      '1': 'run_completed',
      '3': 16,
      '4': 1,
      '5': 11,
      '6': '.cloud_agent.v1.RunCompleted',
      '9': 0,
      '10': 'runCompleted'
    },
    {
      '1': 'protocol_error',
      '3': 17,
      '4': 1,
      '5': 11,
      '6': '.cloud_agent.v1.ProtocolError',
      '9': 0,
      '10': 'protocolError'
    },
    {
      '1': 'pong',
      '3': 18,
      '4': 1,
      '5': 11,
      '6': '.cloud_agent.v1.Pong',
      '9': 0,
      '10': 'pong'
    },
  ],
  '8': [
    {'1': 'kind'},
  ],
};

/// Descriptor for `ServerFrame`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List serverFrameDescriptor = $convert.base64Decode(
    'CgtTZXJ2ZXJGcmFtZRIYCgd2ZXJzaW9uGAEgASgNUgd2ZXJzaW9uEhAKA3NlcRgCIAEoBFIDc2'
    'VxEhUKBnJ1bl9pZBgDIAEoCVIFcnVuSWQSIQoMdGltZXN0YW1wX21zGAQgASgDUgt0aW1lc3Rh'
    'bXBNcxItCgVyZWFkeRgKIAEoCzIVLmNsb3VkX2FnZW50LnYxLlJlYWR5SABSBXJlYWR5EjoKCn'
    'RleHRfZGVsdGEYCyABKAsyGS5jbG91ZF9hZ2VudC52MS5UZXh0RGVsdGFIAFIJdGV4dERlbHRh'
    'Ej0KC3RyYWNlX2V2ZW50GAwgASgLMhouY2xvdWRfYWdlbnQudjEuVHJhY2VFdmVudEgAUgp0cm'
    'FjZUV2ZW50EkwKEGFwcHJvdmFsX3JlcXVlc3QYDSABKAsyHy5jbG91ZF9hZ2VudC52MS5BcHBy'
    'b3ZhbFJlcXVlc3RIAFIPYXBwcm92YWxSZXF1ZXN0EkoKEGNsaWVudF90b29sX2NhbGwYDiABKA'
    'syHi5jbG91ZF9hZ2VudC52MS5DbGllbnRUb29sQ2FsbEgAUg5jbGllbnRUb29sQ2FsbBJNChFy'
    'dW5fc3RhdGVfY2hhbmdlZBgPIAEoCzIfLmNsb3VkX2FnZW50LnYxLlJ1blN0YXRlQ2hhbmdlZE'
    'gAUg9ydW5TdGF0ZUNoYW5nZWQSQwoNcnVuX2NvbXBsZXRlZBgQIAEoCzIcLmNsb3VkX2FnZW50'
    'LnYxLlJ1bkNvbXBsZXRlZEgAUgxydW5Db21wbGV0ZWQSRgoOcHJvdG9jb2xfZXJyb3IYESABKA'
    'syHS5jbG91ZF9hZ2VudC52MS5Qcm90b2NvbEVycm9ySABSDXByb3RvY29sRXJyb3ISKgoEcG9u'
    'ZxgSIAEoCzIULmNsb3VkX2FnZW50LnYxLlBvbmdIAFIEcG9uZ0IGCgRraW5k');

@$core.Deprecated('Use readyDescriptor instead')
const Ready$json = {
  '1': 'Ready',
  '2': [
    {'1': 'account_id', '3': 1, '4': 1, '5': 9, '10': 'accountId'},
    {'1': 'sandbox_id', '3': 2, '4': 1, '5': 9, '10': 'sandboxId'},
    {
      '1': 'heartbeat_interval_s',
      '3': 3,
      '4': 1,
      '5': 13,
      '10': 'heartbeatIntervalS'
    },
    {
      '1': 'awaiting_client_timeout_s',
      '3': 4,
      '4': 1,
      '5': 13,
      '10': 'awaitingClientTimeoutS'
    },
  ],
};

/// Descriptor for `Ready`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List readyDescriptor = $convert.base64Decode(
    'CgVSZWFkeRIdCgphY2NvdW50X2lkGAEgASgJUglhY2NvdW50SWQSHQoKc2FuZGJveF9pZBgCIA'
    'EoCVIJc2FuZGJveElkEjAKFGhlYXJ0YmVhdF9pbnRlcnZhbF9zGAMgASgNUhJoZWFydGJlYXRJ'
    'bnRlcnZhbFMSOQoZYXdhaXRpbmdfY2xpZW50X3RpbWVvdXRfcxgEIAEoDVIWYXdhaXRpbmdDbG'
    'llbnRUaW1lb3V0Uw==');

@$core.Deprecated('Use runStartDescriptor instead')
const RunStart$json = {
  '1': 'RunStart',
  '2': [
    {'1': 'chat_id', '3': 1, '4': 1, '5': 9, '10': 'chatId'},
    {'1': 'model', '3': 2, '4': 1, '5': 9, '10': 'model'},
    {'1': 'provider_base_url', '3': 3, '4': 1, '5': 9, '10': 'providerBaseUrl'},
    {'1': 'api_format', '3': 4, '4': 1, '5': 9, '10': 'apiFormat'},
    {'1': 'api_key', '3': 5, '4': 1, '5': 9, '10': 'apiKey'},
    {'1': 'user_request', '3': 6, '4': 1, '5': 9, '10': 'userRequest'},
    {'1': 'messages_json', '3': 7, '4': 1, '5': 9, '10': 'messagesJson'},
    {'1': 'allowed_tools', '3': 8, '4': 3, '5': 9, '10': 'allowedTools'},
    {
      '1': 'target_bindings',
      '3': 9,
      '4': 3,
      '5': 11,
      '6': '.cloud_agent.v1.TargetBindingSnapshot',
      '10': 'targetBindings'
    },
    {'1': 'memory_sources', '3': 10, '4': 3, '5': 9, '10': 'memorySources'},
    {'1': 'plan_mode', '3': 11, '4': 1, '5': 8, '10': 'planMode'},
    {
      '1': 'has_approved_plan',
      '3': 12,
      '4': 1,
      '5': 8,
      '10': 'hasApprovedPlan'
    },
    {
      '1': 'approved_plan_json',
      '3': 13,
      '4': 1,
      '5': 9,
      '10': 'approvedPlanJson'
    },
    {
      '1': 'force_context_compression',
      '3': 14,
      '4': 1,
      '5': 8,
      '10': 'forceContextCompression'
    },
    {'1': 'language', '3': 15, '4': 1, '5': 9, '10': 'language'},
  ],
};

/// Descriptor for `RunStart`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List runStartDescriptor = $convert.base64Decode(
    'CghSdW5TdGFydBIXCgdjaGF0X2lkGAEgASgJUgZjaGF0SWQSFAoFbW9kZWwYAiABKAlSBW1vZG'
    'VsEioKEXByb3ZpZGVyX2Jhc2VfdXJsGAMgASgJUg9wcm92aWRlckJhc2VVcmwSHQoKYXBpX2Zv'
    'cm1hdBgEIAEoCVIJYXBpRm9ybWF0EhcKB2FwaV9rZXkYBSABKAlSBmFwaUtleRIhCgx1c2VyX3'
    'JlcXVlc3QYBiABKAlSC3VzZXJSZXF1ZXN0EiMKDW1lc3NhZ2VzX2pzb24YByABKAlSDG1lc3Nh'
    'Z2VzSnNvbhIjCg1hbGxvd2VkX3Rvb2xzGAggAygJUgxhbGxvd2VkVG9vbHMSTgoPdGFyZ2V0X2'
    'JpbmRpbmdzGAkgAygLMiUuY2xvdWRfYWdlbnQudjEuVGFyZ2V0QmluZGluZ1NuYXBzaG90Ug50'
    'YXJnZXRCaW5kaW5ncxIlCg5tZW1vcnlfc291cmNlcxgKIAMoCVINbWVtb3J5U291cmNlcxIbCg'
    'lwbGFuX21vZGUYCyABKAhSCHBsYW5Nb2RlEioKEWhhc19hcHByb3ZlZF9wbGFuGAwgASgIUg9o'
    'YXNBcHByb3ZlZFBsYW4SLAoSYXBwcm92ZWRfcGxhbl9qc29uGA0gASgJUhBhcHByb3ZlZFBsYW'
    '5Kc29uEjoKGWZvcmNlX2NvbnRleHRfY29tcHJlc3Npb24YDiABKAhSF2ZvcmNlQ29udGV4dENv'
    'bXByZXNzaW9uEhoKCGxhbmd1YWdlGA8gASgJUghsYW5ndWFnZQ==');

@$core.Deprecated('Use targetBindingSnapshotDescriptor instead')
const TargetBindingSnapshot$json = {
  '1': 'TargetBindingSnapshot',
  '2': [
    {'1': 'connection_id', '3': 1, '4': 1, '5': 9, '10': 'connectionId'},
    {'1': 'display_name', '3': 2, '4': 1, '5': 9, '10': 'displayName'},
    {'1': 'host_fingerprint', '3': 3, '4': 1, '5': 9, '10': 'hostFingerprint'},
    {'1': 'host_label', '3': 4, '4': 1, '5': 9, '10': 'hostLabel'},
  ],
};

/// Descriptor for `TargetBindingSnapshot`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List targetBindingSnapshotDescriptor = $convert.base64Decode(
    'ChVUYXJnZXRCaW5kaW5nU25hcHNob3QSIwoNY29ubmVjdGlvbl9pZBgBIAEoCVIMY29ubmVjdG'
    'lvbklkEiEKDGRpc3BsYXlfbmFtZRgCIAEoCVILZGlzcGxheU5hbWUSKQoQaG9zdF9maW5nZXJw'
    'cmludBgDIAEoCVIPaG9zdEZpbmdlcnByaW50Eh0KCmhvc3RfbGFiZWwYBCABKAlSCWhvc3RMYW'
    'JlbA==');

@$core.Deprecated('Use approvalRequestDescriptor instead')
const ApprovalRequest$json = {
  '1': 'ApprovalRequest',
  '2': [
    {'1': 'approval_id', '3': 1, '4': 1, '5': 9, '10': 'approvalId'},
    {'1': 'tool_name', '3': 2, '4': 1, '5': 9, '10': 'toolName'},
    {'1': 'arguments_json', '3': 3, '4': 1, '5': 9, '10': 'argumentsJson'},
    {'1': 'reason', '3': 4, '4': 1, '5': 9, '10': 'reason'},
    {'1': 'risk_level', '3': 5, '4': 1, '5': 9, '10': 'riskLevel'},
    {
      '1': 'target_snapshot',
      '3': 6,
      '4': 1,
      '5': 11,
      '6': '.cloud_agent.v1.TargetBindingSnapshot',
      '10': 'targetSnapshot'
    },
    {'1': 'expires_at_ms', '3': 7, '4': 1, '5': 3, '10': 'expiresAtMs'},
  ],
};

/// Descriptor for `ApprovalRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List approvalRequestDescriptor = $convert.base64Decode(
    'Cg9BcHByb3ZhbFJlcXVlc3QSHwoLYXBwcm92YWxfaWQYASABKAlSCmFwcHJvdmFsSWQSGwoJdG'
    '9vbF9uYW1lGAIgASgJUgh0b29sTmFtZRIlCg5hcmd1bWVudHNfanNvbhgDIAEoCVINYXJndW1l'
    'bnRzSnNvbhIWCgZyZWFzb24YBCABKAlSBnJlYXNvbhIdCgpyaXNrX2xldmVsGAUgASgJUglyaX'
    'NrTGV2ZWwSTgoPdGFyZ2V0X3NuYXBzaG90GAYgASgLMiUuY2xvdWRfYWdlbnQudjEuVGFyZ2V0'
    'QmluZGluZ1NuYXBzaG90Ug50YXJnZXRTbmFwc2hvdBIiCg1leHBpcmVzX2F0X21zGAcgASgDUg'
    'tleHBpcmVzQXRNcw==');

@$core.Deprecated('Use approvalDecisionDescriptor instead')
const ApprovalDecision$json = {
  '1': 'ApprovalDecision',
  '2': [
    {'1': 'approval_id', '3': 1, '4': 1, '5': 9, '10': 'approvalId'},
    {
      '1': 'decision',
      '3': 2,
      '4': 1,
      '5': 14,
      '6': '.cloud_agent.v1.ApprovalDecisionKind',
      '10': 'decision'
    },
    {'1': 'denial_reason', '3': 3, '4': 1, '5': 9, '10': 'denialReason'},
  ],
};

/// Descriptor for `ApprovalDecision`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List approvalDecisionDescriptor = $convert.base64Decode(
    'ChBBcHByb3ZhbERlY2lzaW9uEh8KC2FwcHJvdmFsX2lkGAEgASgJUgphcHByb3ZhbElkEkAKCG'
    'RlY2lzaW9uGAIgASgOMiQuY2xvdWRfYWdlbnQudjEuQXBwcm92YWxEZWNpc2lvbktpbmRSCGRl'
    'Y2lzaW9uEiMKDWRlbmlhbF9yZWFzb24YAyABKAlSDGRlbmlhbFJlYXNvbg==');

@$core.Deprecated('Use clientToolCallDescriptor instead')
const ClientToolCall$json = {
  '1': 'ClientToolCall',
  '2': [
    {'1': 'call_id', '3': 1, '4': 1, '5': 9, '10': 'callId'},
    {'1': 'tool_name', '3': 2, '4': 1, '5': 9, '10': 'toolName'},
    {'1': 'arguments_json', '3': 3, '4': 1, '5': 9, '10': 'argumentsJson'},
    {
      '1': 'target_snapshot',
      '3': 4,
      '4': 1,
      '5': 11,
      '6': '.cloud_agent.v1.TargetBindingSnapshot',
      '10': 'targetSnapshot'
    },
    {'1': 'timeout_ms', '3': 5, '4': 1, '5': 13, '10': 'timeoutMs'},
  ],
};

/// Descriptor for `ClientToolCall`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List clientToolCallDescriptor = $convert.base64Decode(
    'Cg5DbGllbnRUb29sQ2FsbBIXCgdjYWxsX2lkGAEgASgJUgZjYWxsSWQSGwoJdG9vbF9uYW1lGA'
    'IgASgJUgh0b29sTmFtZRIlCg5hcmd1bWVudHNfanNvbhgDIAEoCVINYXJndW1lbnRzSnNvbhJO'
    'Cg90YXJnZXRfc25hcHNob3QYBCABKAsyJS5jbG91ZF9hZ2VudC52MS5UYXJnZXRCaW5kaW5nU2'
    '5hcHNob3RSDnRhcmdldFNuYXBzaG90Eh0KCnRpbWVvdXRfbXMYBSABKA1SCXRpbWVvdXRNcw==');

@$core.Deprecated('Use clientToolResultDescriptor instead')
const ClientToolResult$json = {
  '1': 'ClientToolResult',
  '2': [
    {'1': 'call_id', '3': 1, '4': 1, '5': 9, '10': 'callId'},
    {'1': 'ok', '3': 2, '4': 1, '5': 8, '10': 'ok'},
    {'1': 'output', '3': 3, '4': 1, '5': 9, '10': 'output'},
    {'1': 'error_code', '3': 4, '4': 1, '5': 9, '10': 'errorCode'},
    {'1': 'error_message', '3': 5, '4': 1, '5': 9, '10': 'errorMessage'},
  ],
};

/// Descriptor for `ClientToolResult`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List clientToolResultDescriptor = $convert.base64Decode(
    'ChBDbGllbnRUb29sUmVzdWx0EhcKB2NhbGxfaWQYASABKAlSBmNhbGxJZBIOCgJvaxgCIAEoCF'
    'ICb2sSFgoGb3V0cHV0GAMgASgJUgZvdXRwdXQSHQoKZXJyb3JfY29kZRgEIAEoCVIJZXJyb3JD'
    'b2RlEiMKDWVycm9yX21lc3NhZ2UYBSABKAlSDGVycm9yTWVzc2FnZQ==');

@$core.Deprecated('Use cancelRunDescriptor instead')
const CancelRun$json = {
  '1': 'CancelRun',
  '2': [
    {'1': 'reason', '3': 1, '4': 1, '5': 9, '10': 'reason'},
  ],
};

/// Descriptor for `CancelRun`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List cancelRunDescriptor =
    $convert.base64Decode('CglDYW5jZWxSdW4SFgoGcmVhc29uGAEgASgJUgZyZWFzb24=');

@$core.Deprecated('Use resumeRunDescriptor instead')
const ResumeRun$json = {
  '1': 'ResumeRun',
  '2': [
    {'1': 'chat_id', '3': 1, '4': 1, '5': 9, '10': 'chatId'},
    {'1': 'last_seq', '3': 2, '4': 1, '5': 4, '10': 'lastSeq'},
  ],
};

/// Descriptor for `ResumeRun`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List resumeRunDescriptor = $convert.base64Decode(
    'CglSZXN1bWVSdW4SFwoHY2hhdF9pZBgBIAEoCVIGY2hhdElkEhkKCGxhc3Rfc2VxGAIgASgEUg'
    'dsYXN0U2Vx');

@$core.Deprecated('Use provideKeyDescriptor instead')
const ProvideKey$json = {
  '1': 'ProvideKey',
  '2': [
    {'1': 'api_key', '3': 1, '4': 1, '5': 9, '10': 'apiKey'},
    {'1': 'provider_base_url', '3': 2, '4': 1, '5': 9, '10': 'providerBaseUrl'},
    {'1': 'api_format', '3': 3, '4': 1, '5': 9, '10': 'apiFormat'},
  ],
};

/// Descriptor for `ProvideKey`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List provideKeyDescriptor = $convert.base64Decode(
    'CgpQcm92aWRlS2V5EhcKB2FwaV9rZXkYASABKAlSBmFwaUtleRIqChFwcm92aWRlcl9iYXNlX3'
    'VybBgCIAEoCVIPcHJvdmlkZXJCYXNlVXJsEh0KCmFwaV9mb3JtYXQYAyABKAlSCWFwaUZvcm1h'
    'dA==');

@$core.Deprecated('Use textDeltaDescriptor instead')
const TextDelta$json = {
  '1': 'TextDelta',
  '2': [
    {'1': 'chunk', '3': 1, '4': 1, '5': 9, '10': 'chunk'},
  ],
};

/// Descriptor for `TextDelta`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List textDeltaDescriptor =
    $convert.base64Decode('CglUZXh0RGVsdGESFAoFY2h1bmsYASABKAlSBWNodW5r');

@$core.Deprecated('Use traceEventDescriptor instead')
const TraceEvent$json = {
  '1': 'TraceEvent',
  '2': [
    {'1': 'event_type', '3': 1, '4': 1, '5': 9, '10': 'eventType'},
    {'1': 'payload_json', '3': 2, '4': 1, '5': 9, '10': 'payloadJson'},
  ],
};

/// Descriptor for `TraceEvent`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List traceEventDescriptor = $convert.base64Decode(
    'CgpUcmFjZUV2ZW50Eh0KCmV2ZW50X3R5cGUYASABKAlSCWV2ZW50VHlwZRIhCgxwYXlsb2FkX2'
    'pzb24YAiABKAlSC3BheWxvYWRKc29u');

@$core.Deprecated('Use runStateChangedDescriptor instead')
const RunStateChanged$json = {
  '1': 'RunStateChanged',
  '2': [
    {
      '1': 'state',
      '3': 1,
      '4': 1,
      '5': 14,
      '6': '.cloud_agent.v1.RunState',
      '10': 'state'
    },
    {'1': 'detail', '3': 2, '4': 1, '5': 9, '10': 'detail'},
    {'1': 'deadline_ms', '3': 3, '4': 1, '5': 3, '10': 'deadlineMs'},
  ],
};

/// Descriptor for `RunStateChanged`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List runStateChangedDescriptor = $convert.base64Decode(
    'Cg9SdW5TdGF0ZUNoYW5nZWQSLgoFc3RhdGUYASABKA4yGC5jbG91ZF9hZ2VudC52MS5SdW5TdG'
    'F0ZVIFc3RhdGUSFgoGZGV0YWlsGAIgASgJUgZkZXRhaWwSHwoLZGVhZGxpbmVfbXMYAyABKANS'
    'CmRlYWRsaW5lTXM=');

@$core.Deprecated('Use runCompletedDescriptor instead')
const RunCompleted$json = {
  '1': 'RunCompleted',
  '2': [
    {'1': 'final_outcome', '3': 1, '4': 1, '5': 9, '10': 'finalOutcome'},
    {'1': 'stats_json', '3': 2, '4': 1, '5': 9, '10': 'statsJson'},
    {'1': 'error_code', '3': 3, '4': 1, '5': 9, '10': 'errorCode'},
    {'1': 'error_message', '3': 4, '4': 1, '5': 9, '10': 'errorMessage'},
  ],
};

/// Descriptor for `RunCompleted`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List runCompletedDescriptor = $convert.base64Decode(
    'CgxSdW5Db21wbGV0ZWQSIwoNZmluYWxfb3V0Y29tZRgBIAEoCVIMZmluYWxPdXRjb21lEh0KCn'
    'N0YXRzX2pzb24YAiABKAlSCXN0YXRzSnNvbhIdCgplcnJvcl9jb2RlGAMgASgJUgllcnJvckNv'
    'ZGUSIwoNZXJyb3JfbWVzc2FnZRgEIAEoCVIMZXJyb3JNZXNzYWdl');

@$core.Deprecated('Use protocolErrorDescriptor instead')
const ProtocolError$json = {
  '1': 'ProtocolError',
  '2': [
    {
      '1': 'code',
      '3': 1,
      '4': 1,
      '5': 14,
      '6': '.cloud_agent.v1.ProtocolErrorCode',
      '10': 'code'
    },
    {'1': 'message', '3': 2, '4': 1, '5': 9, '10': 'message'},
    {'1': 'fatal', '3': 3, '4': 1, '5': 8, '10': 'fatal'},
  ],
};

/// Descriptor for `ProtocolError`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List protocolErrorDescriptor = $convert.base64Decode(
    'Cg1Qcm90b2NvbEVycm9yEjUKBGNvZGUYASABKA4yIS5jbG91ZF9hZ2VudC52MS5Qcm90b2NvbE'
    'Vycm9yQ29kZVIEY29kZRIYCgdtZXNzYWdlGAIgASgJUgdtZXNzYWdlEhQKBWZhdGFsGAMgASgI'
    'UgVmYXRhbA==');

@$core.Deprecated('Use pingDescriptor instead')
const Ping$json = {
  '1': 'Ping',
  '2': [
    {'1': 'client_time_ms', '3': 1, '4': 1, '5': 3, '10': 'clientTimeMs'},
  ],
};

/// Descriptor for `Ping`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List pingDescriptor = $convert.base64Decode(
    'CgRQaW5nEiQKDmNsaWVudF90aW1lX21zGAEgASgDUgxjbGllbnRUaW1lTXM=');

@$core.Deprecated('Use pongDescriptor instead')
const Pong$json = {
  '1': 'Pong',
  '2': [
    {'1': 'client_time_ms', '3': 1, '4': 1, '5': 3, '10': 'clientTimeMs'},
    {'1': 'server_time_ms', '3': 2, '4': 1, '5': 3, '10': 'serverTimeMs'},
  ],
};

/// Descriptor for `Pong`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List pongDescriptor = $convert.base64Decode(
    'CgRQb25nEiQKDmNsaWVudF90aW1lX21zGAEgASgDUgxjbGllbnRUaW1lTXMSJAoOc2VydmVyX3'
    'RpbWVfbXMYAiABKANSDHNlcnZlclRpbWVNcw==');
