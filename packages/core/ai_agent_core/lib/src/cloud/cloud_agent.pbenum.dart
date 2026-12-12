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

import 'package:protobuf/protobuf.dart' as $pb;

class ApprovalDecisionKind extends $pb.ProtobufEnum {
  static const ApprovalDecisionKind APPROVAL_DECISION_KIND_UNSPECIFIED =
      ApprovalDecisionKind._(
          0, _omitEnumNames ? '' : 'APPROVAL_DECISION_KIND_UNSPECIFIED');
  static const ApprovalDecisionKind APPROVAL_DECISION_KIND_APPROVE_ONCE =
      ApprovalDecisionKind._(
          1, _omitEnumNames ? '' : 'APPROVAL_DECISION_KIND_APPROVE_ONCE');
  static const ApprovalDecisionKind APPROVAL_DECISION_KIND_APPROVE_SESSION =
      ApprovalDecisionKind._(
          2, _omitEnumNames ? '' : 'APPROVAL_DECISION_KIND_APPROVE_SESSION');
  static const ApprovalDecisionKind APPROVAL_DECISION_KIND_DENY =
      ApprovalDecisionKind._(
          3, _omitEnumNames ? '' : 'APPROVAL_DECISION_KIND_DENY');

  static const $core.List<ApprovalDecisionKind> values = <ApprovalDecisionKind>[
    APPROVAL_DECISION_KIND_UNSPECIFIED,
    APPROVAL_DECISION_KIND_APPROVE_ONCE,
    APPROVAL_DECISION_KIND_APPROVE_SESSION,
    APPROVAL_DECISION_KIND_DENY,
  ];

  static final $core.List<ApprovalDecisionKind?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 3);
  static ApprovalDecisionKind? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const ApprovalDecisionKind._(super.value, super.name);
}

class RunState extends $pb.ProtobufEnum {
  static const RunState RUN_STATE_UNSPECIFIED =
      RunState._(0, _omitEnumNames ? '' : 'RUN_STATE_UNSPECIFIED');
  static const RunState RUN_STATE_STARTING =
      RunState._(1, _omitEnumNames ? '' : 'RUN_STATE_STARTING');
  static const RunState RUN_STATE_RUNNING =
      RunState._(2, _omitEnumNames ? '' : 'RUN_STATE_RUNNING');
  static const RunState RUN_STATE_AWAITING_CLIENT =
      RunState._(3, _omitEnumNames ? '' : 'RUN_STATE_AWAITING_CLIENT');
  static const RunState RUN_STATE_AWAITING_KEY =
      RunState._(4, _omitEnumNames ? '' : 'RUN_STATE_AWAITING_KEY');
  static const RunState RUN_STATE_COMPLETED =
      RunState._(5, _omitEnumNames ? '' : 'RUN_STATE_COMPLETED');
  static const RunState RUN_STATE_CANCELLED =
      RunState._(6, _omitEnumNames ? '' : 'RUN_STATE_CANCELLED');
  static const RunState RUN_STATE_FAILED =
      RunState._(7, _omitEnumNames ? '' : 'RUN_STATE_FAILED');

  static const $core.List<RunState> values = <RunState>[
    RUN_STATE_UNSPECIFIED,
    RUN_STATE_STARTING,
    RUN_STATE_RUNNING,
    RUN_STATE_AWAITING_CLIENT,
    RUN_STATE_AWAITING_KEY,
    RUN_STATE_COMPLETED,
    RUN_STATE_CANCELLED,
    RUN_STATE_FAILED,
  ];

  static final $core.List<RunState?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 7);
  static RunState? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const RunState._(super.value, super.name);
}

class ProtocolErrorCode extends $pb.ProtobufEnum {
  static const ProtocolErrorCode PROTOCOL_ERROR_CODE_UNSPECIFIED =
      ProtocolErrorCode._(
          0, _omitEnumNames ? '' : 'PROTOCOL_ERROR_CODE_UNSPECIFIED');
  static const ProtocolErrorCode PROTOCOL_ERROR_CODE_MALFORMED_FRAME =
      ProtocolErrorCode._(
          1, _omitEnumNames ? '' : 'PROTOCOL_ERROR_CODE_MALFORMED_FRAME');
  static const ProtocolErrorCode PROTOCOL_ERROR_CODE_UNSUPPORTED_VERSION =
      ProtocolErrorCode._(
          2, _omitEnumNames ? '' : 'PROTOCOL_ERROR_CODE_UNSUPPORTED_VERSION');
  static const ProtocolErrorCode PROTOCOL_ERROR_CODE_UNAUTHORIZED =
      ProtocolErrorCode._(
          3, _omitEnumNames ? '' : 'PROTOCOL_ERROR_CODE_UNAUTHORIZED');
  static const ProtocolErrorCode PROTOCOL_ERROR_CODE_QUOTA_EXCEEDED =
      ProtocolErrorCode._(
          4, _omitEnumNames ? '' : 'PROTOCOL_ERROR_CODE_QUOTA_EXCEEDED');
  static const ProtocolErrorCode PROTOCOL_ERROR_CODE_SANDBOX_UNAVAILABLE =
      ProtocolErrorCode._(
          5, _omitEnumNames ? '' : 'PROTOCOL_ERROR_CODE_SANDBOX_UNAVAILABLE');
  static const ProtocolErrorCode PROTOCOL_ERROR_CODE_RUN_NOT_FOUND =
      ProtocolErrorCode._(
          6, _omitEnumNames ? '' : 'PROTOCOL_ERROR_CODE_RUN_NOT_FOUND');
  static const ProtocolErrorCode PROTOCOL_ERROR_CODE_RATE_LIMITED =
      ProtocolErrorCode._(
          7, _omitEnumNames ? '' : 'PROTOCOL_ERROR_CODE_RATE_LIMITED');

  static const $core.List<ProtocolErrorCode> values = <ProtocolErrorCode>[
    PROTOCOL_ERROR_CODE_UNSPECIFIED,
    PROTOCOL_ERROR_CODE_MALFORMED_FRAME,
    PROTOCOL_ERROR_CODE_UNSUPPORTED_VERSION,
    PROTOCOL_ERROR_CODE_UNAUTHORIZED,
    PROTOCOL_ERROR_CODE_QUOTA_EXCEEDED,
    PROTOCOL_ERROR_CODE_SANDBOX_UNAVAILABLE,
    PROTOCOL_ERROR_CODE_RUN_NOT_FOUND,
    PROTOCOL_ERROR_CODE_RATE_LIMITED,
  ];

  static final $core.List<ProtocolErrorCode?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 7);
  static ProtocolErrorCode? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const ProtocolErrorCode._(super.value, super.name);
}

const $core.bool _omitEnumNames =
    $core.bool.fromEnvironment('protobuf.omit_enum_names');
