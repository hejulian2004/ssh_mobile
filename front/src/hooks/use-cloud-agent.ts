// TanStack Query hooks for Cloud Agent account, sandbox, and retention operations.

import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { cloudAgentApi } from '../api/cloud-agent';
import { shouldRetryApiRequest } from '../api/errors';
import { queryKeys } from '../api/query-keys';
import type { CloudAgentAccount, EgressMode } from '../schemas/cloud-agent';

const CLOUD_AGENT_POLL_INTERVAL_MS = 15_000;

/** Invalidates all Cloud Agent caches after a mutating control-plane action. */
function useInvalidateCloudAgent() {
  const queryClient = useQueryClient();
  return () => {
    void queryClient.invalidateQueries({ queryKey: queryKeys.cloudAgent.accounts });
    void queryClient.invalidateQueries({ queryKey: queryKeys.cloudAgent.sandboxes });
    void queryClient.invalidateQueries({ queryKey: queryKeys.cloudAgent.retention });
  };
}

/** Polls registered Cloud Agent accounts every 15 seconds while visible. */
export function useCloudAgentAccounts() {
  return useQuery({
    queryKey: queryKeys.cloudAgent.accounts,
    queryFn: ({ signal }) => cloudAgentApi.listAccounts(signal),
    refetchInterval: CLOUD_AGENT_POLL_INTERVAL_MS,
    refetchIntervalInBackground: false,
    retry: shouldRetryApiRequest,
  });
}

/** Polls active Cloud Agent sandboxes every 15 seconds while visible. */
export function useCloudAgentSandboxes() {
  return useQuery({
    queryKey: queryKeys.cloudAgent.sandboxes,
    queryFn: ({ signal }) => cloudAgentApi.listSandboxes(signal),
    refetchInterval: CLOUD_AGENT_POLL_INTERVAL_MS,
    refetchIntervalInBackground: false,
    retry: shouldRetryApiRequest,
  });
}

/** Loads the Cloud Agent auto-delete retention policy. */
export function useCloudAgentRetention() {
  return useQuery({
    queryKey: queryKeys.cloudAgent.retention,
    queryFn: ({ signal }) => cloudAgentApi.getRetention(signal),
    retry: shouldRetryApiRequest,
  });
}

/** Updates the global sandbox auto-delete retention policy. */
export function useUpdateCloudAgentRetention() {
  const invalidate = useInvalidateCloudAgent();
  return useMutation({
    mutationFn: (days: number) => cloudAgentApi.updateRetention(days),
    onSuccess: invalidate,
  });
}

/** Force-stops an account's sandbox while retaining its persistent volume. */
export function useStopCloudAgentSandbox() {
  const invalidate = useInvalidateCloudAgent();
  return useMutation({
    mutationFn: (accountId: string) => cloudAgentApi.stopSandbox(accountId),
    onSuccess: invalidate,
  });
}

/** Destroys an account's sandbox and permanently removes its workspace volume. */
export function useDestroyCloudAgentSandbox() {
  const invalidate = useInvalidateCloudAgent();
  return useMutation({
    mutationFn: (accountId: string) => cloudAgentApi.destroySandbox(accountId, true),
    onSuccess: invalidate,
  });
}

/** Switches an account's egress policy while preserving its concurrency quota. */
export function useUpdateCloudAgentPolicy() {
  const invalidate = useInvalidateCloudAgent();
  return useMutation({
    mutationFn: ({
      account,
      egressMode,
    }: {
      account: CloudAgentAccount;
      egressMode: EgressMode;
    }) =>
      cloudAgentApi.updatePolicy(account.account_id, {
        max_active_runs: account.max_active_runs,
        egress_mode: egressMode,
      }),
    onSuccess: invalidate,
  });
}
