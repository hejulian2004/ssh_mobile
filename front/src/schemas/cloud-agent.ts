// Zod validation schemas and DTO types for the Cloud Agent admin endpoints.

import { z } from 'zod';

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

export const cloudAgentAccountsListSchema = z.object({
  accounts: z.array(cloudAgentAccountSchema),
});

export const cloudAgentSandboxesListSchema = z.object({
  sandboxes: z.array(cloudAgentSandboxSchema),
});

export const cloudAgentActionResultSchema = z.object({
  status: z.string().optional(),
  updated: z.boolean().optional(),
});

export const retentionPolicySchema = z.object({
  auto_delete_after_days: z.number().int().min(0),
});
export type RetentionPolicy = z.infer<typeof retentionPolicySchema>;

export type UpdateCloudAgentPolicyPayload = {
  max_active_runs: number;
  egress_mode: EgressMode;
};
