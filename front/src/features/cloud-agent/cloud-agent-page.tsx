import { pageCopy } from './cloud-agent-page-copy';
import { useState } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import {
  cloudAgentApi,
  type CloudAgentAccount,
  type EgressMode,
} from '../../api/cloud-agent';
import { queryKeys } from '../../api/query-keys';
import { useToast } from '../../components/toast';

export function CloudAgentPage() {
  const queryClient = useQueryClient();
  const toast = useToast();
  const [draftDays, setDraftDays] = useState<string | null>(null);

  const accountsQuery = useQuery({
    queryKey: queryKeys.cloudAgent.accounts,
    queryFn: ({ signal }) => cloudAgentApi.listAccounts(signal),
    refetchInterval: 15_000,
  });

  const sandboxesQuery = useQuery({
    queryKey: queryKeys.cloudAgent.sandboxes,
    queryFn: ({ signal }) => cloudAgentApi.listSandboxes(signal),
    refetchInterval: 15_000,
  });

  const retentionQuery = useQuery({
    queryKey: queryKeys.cloudAgent.retention,
    queryFn: ({ signal }) => cloudAgentApi.getRetention(signal),
  });

  const invalidate = () => {
    void queryClient.invalidateQueries({ queryKey: queryKeys.cloudAgent.accounts });
    void queryClient.invalidateQueries({ queryKey: queryKeys.cloudAgent.sandboxes });
    void queryClient.invalidateQueries({ queryKey: queryKeys.cloudAgent.retention });
  };

  const retentionMutation = useMutation({
    mutationFn: (days: number) => cloudAgentApi.updateRetention(days),
    onSuccess: (data) => {
      setDraftDays(null);
      toast.push(
        data.auto_delete_after_days === 0
          ? '已设为默认不自动删除 Sandbox。'
          : `已设为闲置 ${data.auto_delete_after_days} 天后自动删除 Sandbox。`,
        'success',
      );
      invalidate();
    },
    onError: () => toast.push('保存自动删除策略失败。', 'error'),
  });

  const stopMutation = useMutation({
    mutationFn: (accountId: string) => cloudAgentApi.stopSandbox(accountId),
    onSuccess: () => {
      toast.push('已强制停止 Sandbox（保留工作区卷）。', 'success');
      invalidate();
    },
    onError: () => toast.push('停止 Sandbox 失败。', 'error'),
  });

  const destroyMutation = useMutation({
    mutationFn: (accountId: string) => cloudAgentApi.destroySandbox(accountId, true),
    onSuccess: () => {
      toast.push('已销毁 Sandbox 与工作区卷。', 'success');
      invalidate();
    },
    onError: () => toast.push('销毁 Sandbox 失败。', 'error'),
  });

  const policyMutation = useMutation({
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
    onSuccess: () => {
      toast.push('账号出网策略已更新。', 'success');
      invalidate();
    },
    onError: () => toast.push('更新账号策略失败。', 'error'),
  });

  const currentDays = retentionQuery.data?.auto_delete_after_days ?? 0;
  const inputValue = draftDays ?? String(currentDays);

  const handleSaveRetention = () => {
    const parsed = Number.parseInt(inputValue, 10);
    if (Number.isNaN(parsed) || parsed < 0 || parsed > 3650) {
      toast.push('请输入 0（不自动删除）到 3650 之间的整数天数。', 'error');
      return;
    }
    retentionMutation.mutate(parsed);
  };

  const accounts = accountsQuery.data?.accounts ?? [];
  const sandboxes = sandboxesQuery.data?.sandboxes ?? [];
  const sandboxByAccount = new Map(sandboxes.map((s) => [s.account_id, s]));

  return (
    <section className="page-stack" aria-label={pageCopy.aria_label_云端_Agent_沙箱运维}>
      <header className="page-header">
        <div>
          <h1>{pageCopy.h1_云端_Agent_沙箱}</h1>
          <p>{pageCopy.p_管理每账号独立_gVisor_Sandbox_状态}</p>
        </div>
      </header>

      <div className="panel" aria-label={pageCopy.aria_label_Sandbox_自动删除策略}>
        <h2>{pageCopy.aria_label_Sandbox_自动删除策略}</h2>
        <p>{pageCopy.p_当前策略}{currentDays === 0 ? '默认不自动删除' : `闲置 ${currentDays} 天后自动删除`}
        </p>
        <label htmlFor="sandbox-auto-delete-days">{pageCopy.label_自动删除天数_0_不自动删除}</label>
        <input
          id="sandbox-auto-delete-days"
          type="number"
          min={0}
          max={3650}
          value={inputValue}
          onChange={(e) => setDraftDays(e.target.value)}
        />
        <button type="button" onClick={handleSaveRetention}>{pageCopy.button_保存删除策略}</button>
      </div>

      {accountsQuery.isPending ? (
        <p>{pageCopy.p_正在加载云端_Agent_账号与沙箱状态}</p>
      ) : accountsQuery.isError ? (
        <p role="alert">{pageCopy.p_加载云端_Agent_数据失败_请确认}</p>
      ) : accounts.length === 0 ? (
        <p>{pageCopy.p_当前暂无已注册的云端_Agent_账号}</p>
      ) : (
        <div className="table-wrap">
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
                const nextMode: EgressMode =
                  account.egress_mode === 'blacklist' ? 'whitelist' : 'blacklist';
                return (
                  <tr key={account.account_id}>
                    <td>
                      <div>{account.email}</div>
                      <small>{account.account_id}</small>
                    </td>
                    <td>{account.max_active_runs}</td>
                    <td>{account.egress_mode}</td>
                    <td>{sb?.state ?? 'stopped'}</td>
                    <td>{sb?.active_runs ?? 0}</td>
                    <td>
                      <button
                        type="button"
                        onClick={() =>
                          policyMutation.mutate({ account, egressMode: nextMode })
                        }
                      >{pageCopy.button_切换为}{nextMode}
                      </button>
                      <button
                        type="button"
                        onClick={() => stopMutation.mutate(account.account_id)}
                      >{pageCopy.button_强制停止}</button>
                      <button
                        type="button"
                        disabled={destroyMutation.isPending}
                        onClick={() => {
                          if (window.confirm(pageCopy.confirmDestroy(account.account_id))) {
                            destroyMutation.mutate(account.account_id);
                          }
                        }}
                      >{pageCopy.button_销毁卷}</button>
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      )}
    </section>
  );
}
