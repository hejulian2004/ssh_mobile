part of 'screen_share_controller.dart';

Future<void> _sendScreenShareCancellation(
  ScreenShareController controller, {
  required bool refresh,
}) async {
  final id = controller._snapshot.operationId;
  final issued = controller._now();
  final expires = refresh
      ? issued.add(controller._requestLifetime)
      : controller._snapshot.expiresAt;
  if (id == null || expires == null || !issued.isBefore(expires)) return;
  controller._nextLocalActionRevision++;
  await controller._send(
    _consentFor(
      controller,
      ScreenShareConsentWindow(
        issuedAt: issued,
        expiresAt: expires,
        decision: RealtimeConsentDecision.cancel,
        actionRevision: controller._nextLocalActionRevision,
      ),
      operationId: id,
    ),
  );
}

RealtimeConsent _consentFor(
  ScreenShareController controller,
  ScreenShareConsentWindow window, {
  required String operationId,
}) {
  return buildScreenShareConsent(
    ScreenShareConsentRequest(
      identity: ScreenShareConsentIdentity(
        operationId: operationId,
        realtimeId: controller.realtimeId,
        sharedSessionInstanceId: controller.sharedSessionInstanceId,
        senderPeerId: controller.localPeerId,
      ),
      window: window,
    ),
  );
}

void _handleScreenShareConsent(
  ScreenShareController controller,
  RealtimeConsent consent,
) {
  if (!_consentMatchesSession(controller, consent)) return;
  if (consent.decision == RealtimeConsentDecision.request) {
    _handleConsentRequest(controller, consent);
    return;
  }
  final currentId = controller._snapshot.operationId;
  if (currentId == null || currentId != consent.operationId) return;
  if (!_revisionIsContiguous(controller, consent)) return;
  controller._lastRemoteActionRevision = consent.actionRevision;
  _applyRemoteDecision(controller, consent);
}

bool _consentMatchesSession(
  ScreenShareController controller,
  RealtimeConsent consent,
) {
  return !controller._disposed &&
      consent.realtimeId == controller.realtimeId &&
      consent.sharedSessionInstanceId == controller.sharedSessionInstanceId &&
      consent.senderPeerId == controller.remotePeerId &&
      consent.isFresh(controller._now());
}

void _handleConsentRequest(
  ScreenShareController controller,
  RealtimeConsent consent,
) {
  if (consent.actionRevision != 1) return;
  if (controller.state == ScreenShareOperationState.idle) {
    controller._lastRemoteActionRevision = consent.actionRevision;
    controller._setSnapshot(
      ScreenShareOperationSnapshot(
        state: ScreenShareOperationState.incomingPending,
        role: ScreenShareRole.receiver,
        realtimeId: controller.realtimeId,
        generation: controller.generation,
        operationId: consent.operationId,
        mediaReady: controller._snapshot.mediaReady,
        expiresAt: consent.expiresAt,
      ),
    );
    controller._armExpiry(consent.expiresAt);
    return;
  }
  final currentId = controller._snapshot.operationId;
  if (controller.state != ScreenShareOperationState.outgoingPending ||
      currentId == null) {
    return;
  }
  if (compareScreenShareIntents(
        leftInitiatorPeerId: controller.localPeerId,
        leftOperationId: currentId,
        rightInitiatorPeerId: controller.remotePeerId,
        rightOperationId: consent.operationId,
      ) <
      0) {
    // The local tuple wins. The remote request is a losing collision
    // proposal; no extra response is needed because the winner is
    // deterministic and the losing operation has not acquired media.
    return;
  }
  _replaceOutgoingWithIncoming(controller, consent);
}

bool _revisionIsContiguous(
  ScreenShareController controller,
  RealtimeConsent consent,
) {
  if (consent.actionRevision <= controller._lastRemoteActionRevision) {
    return false;
  }
  final last = controller._lastRemoteActionRevision;
  final revision = consent.actionRevision;
  if ((last == 0 && revision != 1) || (last > 0 && revision != last + 1)) {
    controller._fail('Screen-share consent action revision is not contiguous.');
    return false;
  }
  return true;
}

void _applyRemoteDecision(
  ScreenShareController controller,
  RealtimeConsent consent,
) {
  switch (consent.decision) {
    case RealtimeConsentDecision.accept:
      if (controller.state == ScreenShareOperationState.outgoingPending) {
        controller._setState(ScreenShareOperationState.accepted);
        unawaited(controller._startCaptureIfReady());
      }
    case RealtimeConsentDecision.reject:
      if (controller.state == ScreenShareOperationState.outgoingPending ||
          controller.state == ScreenShareOperationState.accepted) {
        ++controller._operationEpoch;
        unawaited(controller._stopMediaIfActive());
        controller._setState(ScreenShareOperationState.rejected);
      }
    case RealtimeConsentDecision.cancel:
      if (!controller._snapshot.isTerminal) {
        ++controller._operationEpoch;
        unawaited(controller._stopMediaIfActive());
        controller._setState(ScreenShareOperationState.cancelled);
      }
    case RealtimeConsentDecision.request:
      break;
  }
}

void _replaceOutgoingWithIncoming(
  ScreenShareController controller,
  RealtimeConsent consent,
) {
  ++controller._operationEpoch;
  controller._expiryTimer?.cancel();
  controller._nextLocalActionRevision = 0;
  controller._lastRemoteActionRevision = consent.actionRevision;
  controller._setSnapshot(
    ScreenShareOperationSnapshot(
      state: ScreenShareOperationState.incomingPending,
      role: ScreenShareRole.receiver,
      realtimeId: controller.realtimeId,
      generation: controller.generation,
      operationId: consent.operationId,
      mediaReady: controller._snapshot.mediaReady,
      expiresAt: consent.expiresAt,
    ),
  );
  controller._armExpiry(consent.expiresAt);
}
