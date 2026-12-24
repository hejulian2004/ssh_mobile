// Cloud Agent sandbox operations page assembled from shared UI primitives and
// domain query hooks.

import { useState } from 'react';
import { Cloud } from 'lucide-react';
import { ConfirmDialog } from '../../components/confirm-dialog';
import { useToast } from '../../components/toast';
import {
  Badge,
  Button,
  EmptyState,
  ErrorState,
  PageHeader,
} from '../../components/ui';
import {
  useCloudAgentAccounts,
  useCloudAgentRetention,
  useCloudAgentSandboxes,
  useDestroyCloudAgentSandbox,
  useStopCloudAgentSandbox,
  useUpdateCloudAgentPolicy,
  useUpdateCloudAgentRetention,
} from '../../hooks/use-cloud-agent';
import type { CloudAgentAccount, EgressMode } from '../../schemas/cloud-agent';
import { pageCopy } from './cloud-agent-page-copy';

/** Renders Cloud Agent account quotas, sandbox state, retention, and actions. */
export function CloudAgentPage() {
  const toast = useToast();
  const [draftDays, setDraftDays] = useState<string | null>(null);
  const [pendingDestroy, setPendingDestroy] = useState<CloudAgentAccount | null>(null);

  const accountsQuery = useCloudAgentAccounts();
  const sandboxesQuery = useCloudAgentSandboxes();
  const retentionQuery = useCloudAgentRetention();
  const retentionMutation = useUpdateCloudAgentRetention();
  const stopMutation = useStopCloudAgentSandbox();
  const destroyMutation = useDestroyCloudAgentSandbox();
  const policyMutation = useUpdateCloudAgentPolicy();

  const currentDays = retentionQuery.data?.auto_delete_after_days ?? 0;
  const inputValue = draftDays ?? String(currentDays);

  /** Validates and saves the sandbox auto-delete retention duration in days. */
  const handleSaveRetention = () => {
    const parsed = Number.parseInt(inputValue, 10);
    if (Number.isNaN(parsed) || parsed < 0 || parsed > 3650) {
      toast.push(pageCopy.invalidRetentionDays, 'error');
      return;
    }
    retentionMutation.mutate(parsed, {
      onSuccess: (data) => {
        setDraftDays(null);
        toast.push(
          data.auto_delete_after_days === 0
            ? pageCopy.retentionSavedDisabled
            : pageCopy.retentionSavedDays(data.auto_delete_after_days),
          'success',
        );
      },
      onError: () => toast.push(pageCopy.retentionSaveFailed, 'error'),
    });
  };

  /** Dispatches egress mode toggle for the given account. */
  const handleTogglePolicy = (account: CloudAgentAccount, egressMode: EgressMode) => {
    policyMutation.mutate(
      { account, egressMode },
      {
        onSuccess: () => toast.push(pageCopy.policyUpdated, 'success'),
        onError: () => toast.push(pageCopy.policyUpdateFailed, 'error'),
      },
    );
  };

  /** Force-stops an account's sandbox while keeping its workspace volume. */
  const handleStopSandbox = (accountId: string) => {
    stopMutation.mutate(accountId, {
      onSuccess: () => toast.push(pageCopy.sandboxStopped, 'success'),
      onError: () => toast.push(pageCopy.sandboxStopFailed, 'error'),
    });
  };

  /** Permanently destroys the selected sandbox and its workspace volume. */
  const handleConfirmDestroy = () => {
    if (!pendingDestroy) return;
    destroyMutation.mutate(pendingDestroy.account_id, {
      onSuccess: () => {
        setPendingDestroy(null);
        toast.push(pageCopy.sandboxDestroyed, 'success');
      },
      onError: () => {
        setPendingDestroy(null);
        toast.push(pageCopy.sandboxDestroyFailed, 'error');
      },
    });
  };

  const accounts = accountsQuery.data?.accounts ?? [];
  const sandboxes = sandboxesQuery.data?.sandboxes ?? [];
  const sandboxByAccount = new Map(sandboxes.map((s) => [s.account_id, s]));

  return (
    <section className="page page--narrow" aria-label={pageCopy.aria_label_云端_Agent_沙箱运维}>
      <PageHeader
        eyebrow={pageCopy.eyebrow}
        title={pageCopy.h1_云端_Agent_沙箱}
        description={pageCopy.p_管理每账号独立_gVisor_Sandbox_状态}
      />

      <section className="panel" aria-label={pageCopy.aria_label_Sandbox_自动删除策略}>
        <h2>{pageCopy.aria_label_Sandbox_自动删除策略}</h2>
        <p>
          {pageCopy.p_当前策略}
          {currentDays === 0 ? pageCopy.policyDisabled : pageCopy.policyDays(currentDays)}
        </p>
        <div className="form-grid form-grid--compact">
          <div className="form-field">
            <label className="form-label" htmlFor="sandbox-auto-delete-days">
              {pageCopy.label_自动删除天数_0_不自动删除}
            </label>
            <input
              id="sandbox-auto-delete-days"
              className="form-control"
              type="number"
              min={0}
              max={3650}
              value={inputValue}
              onChange={(e) => setDraftDays(e.target.value)}
            />
          </div>
          <Button
            type="button"
            loading={retentionMutation.isPending}
            onClick={handleSaveRetention}
          >
            {pageCopy.button_保存删除策略}
          </Button>
        </div>
      </section>

      {accountsQuery.isPending ? (
        <section className="panel">
          <p>{pageCopy.p_正在加载云端_Agent_账号与沙箱状态}</p>
        </section>
      ) : accountsQuery.isError ? (
        <ErrorState
          title={pageCopy.loadErrorTitle}
          description={pageCopy.p_加载云端_Agent_数据失败_请确认}
          onRetry={() => {
            void accountsQuery.refetch();
            void sandboxesQuery.refetch();
            void retentionQuery.refetch();
          }}
        />
      ) : accounts.length === 0 ? (
        <EmptyState
          title={pageCopy.emptyTitle}
          description={pageCopy.p_当前暂无已注册的云端_Agent_账号}
          icon={<Cloud size={21} aria-hidden="true" />}
        />
      ) : (
        <section className="table-panel">
          <div className="table-scroll">
            <table>
              <thead>
                <tr>
                  <th>{pageCopy.th_账号}</th>
                  <th>{pageCopy.th_并发配额}</th>
                  <th>{pageCopy.th_出网模式}</th>
                  <th>{pageCopy.th_Sandbox_状态}</th>
                  <th>{pageCopy.th_活跃_Run}</th>
                  <th>{pageCopy.th_运维操作}</th>
                </tr>
              </thead>
              <tbody>
                {accounts.map((account) => {
                  const sb = sandboxByAccount.get(account.account_id);
                  const state = sb?.state ?? 'stopped';
                  const nextMode: EgressMode =
                    account.egress_mode === 'blacklist' ? 'whitelist' : 'blacklist';
                  return (
                    <tr key={account.account_id}>
                      <td>
                        <div>{account.email}</div>
                        <small>{account.account_id}</small>
                      </td>
                      <td>{account.max_active_runs}</td>
                      <td>
                        <Badge tone={account.egress_mode === 'whitelist' ? 'warning' : 'neutral'}>
                          {account.egress_mode}
                        </Badge>
                      </td>
                      <td>
                        <Badge
                          tone={
                            state === 'running'
                              ? 'online'
                              : state === 'destroyed'
                                ? 'danger'
                                : 'offline'
                          }
                          dot={state === 'running'}
                        >
                          {state}
                        </Badge>
                      </td>
                      <td>{sb?.active_runs ?? 0}</td>
                      <td>
                        <Button
                          type="button"
                          variant="outline"
                          onClick={() => handleTogglePolicy(account, nextMode)}
                        >
                          {pageCopy.button_切换为}
                          {nextMode}
                        </Button>
                        <Button
                          type="button"
                          variant="quiet"
                          onClick={() => handleStopSandbox(account.account_id)}
                        >
                          {pageCopy.button_强制停止}
                        </Button>
                        <Button
                          type="button"
                          variant="danger"
                          disabled={destroyMutation.isPending}
                          onClick={() => setPendingDestroy(account)}
                        >
                          {pageCopy.button_销毁卷}
                        </Button>
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
        </section>
      )}

      {pendingDestroy ? (
        <ConfirmDialog
          title={pageCopy.confirmDestroyTitle}
          description={pageCopy.confirmDestroy(pendingDestroy.account_id)}
          confirmLabel={pageCopy.confirmDestroyLabel}
          tone="danger"
          loading={destroyMutation.isPending}
          onCancel={() => setPendingDestroy(null)}
          onConfirm={handleConfirmDestroy}
        />
      ) : null}
    </section>
  );
}
