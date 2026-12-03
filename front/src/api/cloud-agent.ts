import { z } from 'zod';
import { request } from './client';

export const egressModeSchema = z.enum(['blacklist', 'whitelist']);
export type EgressMode = z.infer<typeof egressModeSchema>;

export const cloudAgentAccountSchema = z.object({
  account_id: z.string(),
  email: z.string(),
  max_active_runs: z.number().int(),
  egress_mode: egressModeSchema,
  created_at: z.string(),
});
export type CloudAgentAccount = z.infer<typeof cloudAgentAccountSchema>;

export const cloudAgentSandboxSchema = z.object({
  sandbox_id: z.string(),
  account_id: z.string(),
  state: z.enum(['running', 'stopped', 'destroyed']),
  egress_mode: egressModeSchema,
  active_runs: z.number().int(),
  last_active_at: z.string(),
});
export type CloudAgentSandbox = z.infer<typeof cloudAgentSandboxSchema>;

const accountsListSchema = z.object({
  accounts: z.array(cloudAgentAccountSchema),
});

const sandboxesListSchema = z.object({
  sandboxes: z.array(cloudAgentSandboxSchema),
});

const actionResultSchema = z.object({
  status: z.string().optional(),
  updated: z.boolean().optional(),
});

export const retentionPolicySchema = z.object({
  auto_delete_after_days: z.number().int().min(0),
});
export type RetentionPolicy = z.infer<typeof retentionPolicySchema>;

export const cloudAgentApi = {
  listAccounts: (signal?: AbortSignal) =>
    request('/api/admin/v1/agent/accounts', accountsListSchema, { signal }),

  listSandboxes: (signal?: AbortSignal) =>
    request('/api/admin/v1/agent/sandboxes', sandboxesListSchema, { signal }),

  getRetention: (signal?: AbortSignal) =>
    request('/api/admin/v1/agent/retention', retentionPolicySchema, { signal }),

  updateRetention: (autoDeleteAfterDays: number) =>
    request('/api/admin/v1/agent/retention', retentionPolicySchema, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ auto_delete_after_days: autoDeleteAfterDays }),
    }),

  stopSandbox: (accountId: string) =>
    request(
      `/api/admin/v1/agent/accounts/${encodeURIComponent(accountId)}/stop`,
      actionResultSchema,
      { method: 'POST' },
    ),

  destroySandbox: (accountId: string, deleteVolume = false) =>
    request(
      `/api/admin/v1/agent/accounts/${encodeURIComponent(accountId)}/destroy?delete_volume=${deleteVolume ? 'true' : 'false'}`,
      actionResultSchema,
      { method: 'POST' },
    ),

  updatePolicy: (
    accountId: string,
    payload: { max_active_runs: number; egress_mode: EgressMode },
  ) =>
    request(
      `/api/admin/v1/agent/accounts/${encodeURIComponent(accountId)}/policy`,
      actionResultSchema,
      {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(payload),
      },
    ),
};
