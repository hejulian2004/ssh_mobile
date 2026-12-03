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

  const invalidate = () => {
    void queryClient.invalidateQueries({ queryKey: queryKeys.cloudAgent.accounts });
    void queryClient.invalidateQueries({ queryKey: queryKeys.cloudAgent.sandboxes });
  };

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

  const accounts = accountsQuery.data?.accounts ?? [];
  const sandboxes = sandboxesQuery.data?.sandboxes ?? [];
  const sandboxByAccount = new Map(sandboxes.map((s) => [s.account_id, s]));

  return (
    <section className="page-stack" aria-label="云端 Agent 沙箱运维">
      <header className="page-header">
        <div>
          <h1>云端 Agent 沙箱</h1>
          <p>管理每账号独立 gVisor Sandbox 状态、出网策略与紧急强停/销毁。</p>
        </div>
      </header>

      {accountsQuery.isPending ? (
        <p>正在加载云端 Agent 账号与沙箱状态…</p>
      ) : accountsQuery.isError ? (
        <p role="alert">加载云端 Agent 数据失败，请确认 agent-gateway 已启用。</p>
      ) : accounts.length === 0 ? (
        <p>当前暂无已注册的云端 Agent 账号。</p>
      ) : (
        <div className="table-wrap">
          <table>
            <thead>
              <tr>
                <th>账号</th>
                <th>并发配额</th>
                <th>出网模式</th>
                <th>Sandbox 状态</th>
                <th>活跃 Run</th>
                <th>运维操作</th>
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
                      >
                        切换为 {nextMode}
                      </button>
                      <button
                        type="button"
                        onClick={() => stopMutation.mutate(account.account_id)}
                      >
                        强制停止
                      </button>
                      <button
                        type="button"
                        onClick={() => destroyMutation.mutate(account.account_id)}
                      >
                        销毁卷
                      </button>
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
