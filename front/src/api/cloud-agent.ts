// Typed HTTP adapter for the Cloud Agent administration API endpoints.

import { request } from './client';
import { AdminApiRoutes } from './routes';
import {
  cloudAgentAccountsListSchema,
  cloudAgentActionResultSchema,
  cloudAgentSandboxesListSchema,
  retentionPolicySchema,
  type UpdateCloudAgentPolicyPayload,
} from '../schemas/cloud-agent';

export {
  cloudAgentAccountSchema,
  cloudAgentSandboxSchema,
  egressModeSchema,
  retentionPolicySchema,
  type CloudAgentAccount,
  type CloudAgentSandbox,
  type EgressMode,
  type RetentionPolicy,
  type UpdateCloudAgentPolicyPayload,
} from '../schemas/cloud-agent';

/** API client functions bound to canonical Cloud Agent admin routes. */
export const cloudAgentApi = {
  /** Lists registered Cloud Agent accounts. */
  listAccounts: (signal?: AbortSignal) =>
    request(AdminApiRoutes.cloudAgent.accounts, cloudAgentAccountsListSchema, {
      ...(signal ? { signal } : {}),
    }),

  /** Lists known Cloud Agent sandboxes and active run counts. */
  listSandboxes: (signal?: AbortSignal) =>
    request(AdminApiRoutes.cloudAgent.sandboxes, cloudAgentSandboxesListSchema, {
      ...(signal ? { signal } : {}),
    }),

  /** Reads the global sandbox auto-delete retention policy. */
  getRetention: (signal?: AbortSignal) =>
    request(AdminApiRoutes.cloudAgent.retention, retentionPolicySchema, {
      ...(signal ? { signal } : {}),
    }),

  /** Updates the global sandbox auto-delete retention policy. */
  updateRetention: (autoDeleteAfterDays: number, signal?: AbortSignal) =>
    request(AdminApiRoutes.cloudAgent.retention, retentionPolicySchema, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ auto_delete_after_days: autoDeleteAfterDays }),
      ...(signal ? { signal } : {}),
    }),

  /** Force-stops an account's sandbox while retaining its workspace volume. */
  stopSandbox: (accountId: string, signal?: AbortSignal) =>
    request(
      AdminApiRoutes.cloudAgent.stopSandbox(accountId),
      cloudAgentActionResultSchema,
      {
        method: 'POST',
        ...(signal ? { signal } : {}),
      },
    ),

  /** Destroys an account's sandbox and optionally deletes its workspace volume. */
  destroySandbox: (accountId: string, deleteVolume = false, signal?: AbortSignal) =>
    request(
      AdminApiRoutes.cloudAgent.destroySandbox(accountId, deleteVolume),
      cloudAgentActionResultSchema,
      {
        method: 'POST',
        ...(signal ? { signal } : {}),
      },
    ),

  /** Updates an account's concurrency quota and egress mode policy. */
  updatePolicy: (
    accountId: string,
    payload: UpdateCloudAgentPolicyPayload,
    signal?: AbortSignal,
  ) =>
    request(
      AdminApiRoutes.cloudAgent.updatePolicy(accountId),
      cloudAgentActionResultSchema,
      {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(payload),
        ...(signal ? { signal } : {}),
      },
    ),
};
