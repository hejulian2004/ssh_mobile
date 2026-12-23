// Behavior tests for the layered CloudAgentPage including ConfirmDialog flows.

import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { fireEvent, render, screen, waitFor } from '@testing-library/react';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { cloudAgentApi } from '../../api/cloud-agent';
import { ToastProvider } from '../../components/toast';
import { CloudAgentPage } from './cloud-agent-page';

vi.mock('../../api/cloud-agent', async () => {
  const actual = await vi.importActual<typeof import('../../api/cloud-agent')>(
    '../../api/cloud-agent',
  );
  return {
    ...actual,
    cloudAgentApi: {
      listAccounts: vi.fn(),
      listSandboxes: vi.fn(),
      getRetention: vi.fn(),
      updateRetention: vi.fn(),
      stopSandbox: vi.fn(),
      destroySandbox: vi.fn(),
      updatePolicy: vi.fn(),
    },
  };
});

/** Renders CloudAgentPage inside isolated React Query and Toast providers. */
function renderPage() {
  const queryClient = new QueryClient({
    defaultOptions: { queries: { retry: false } },
  });
  return render(
    <QueryClientProvider client={queryClient}>
      <ToastProvider>
        <CloudAgentPage />
      </ToastProvider>
    </QueryClientProvider>,
  );
}

describe('CloudAgentPage', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    vi.mocked(cloudAgentApi.listAccounts).mockResolvedValue({
      accounts: [
        {
          account_id: 'acct-1',
          email: 'alice@example.com',
          max_active_runs: 2,
          egress_mode: 'blacklist',
          created_at: '2026-12-03T00:00:00Z',
        },
      ],
    });
    vi.mocked(cloudAgentApi.listSandboxes).mockResolvedValue({
      sandboxes: [
        {
          sandbox_id: 'sb-acct-1',
          account_id: 'acct-1',
          state: 'running',
          egress_mode: 'blacklist',
          active_runs: 1,
          last_active_at: '2026-12-03T12:00:00Z',
        },
      ],
    });
    vi.mocked(cloudAgentApi.getRetention).mockResolvedValue({
      auto_delete_after_days: 0,
    });
    vi.mocked(cloudAgentApi.updateRetention).mockResolvedValue({
      auto_delete_after_days: 30,
    });
    vi.mocked(cloudAgentApi.stopSandbox).mockResolvedValue({ status: 'stopped' });
    vi.mocked(cloudAgentApi.destroySandbox).mockResolvedValue({ status: 'destroyed' });
    vi.mocked(cloudAgentApi.updatePolicy).mockResolvedValue({ updated: true });
  });

  it('cancels permanent volume deletion via ConfirmDialog before dispatch', async () => {
    renderPage();
    await screen.findByText('alice@example.com');
    fireEvent.click(screen.getByRole('button', { name: '销毁卷' }));
    const dialog = await screen.findByRole('dialog');
    expect(dialog).toHaveTextContent('acct-1');
    fireEvent.click(screen.getByRole('button', { name: '取消' }));
    expect(screen.queryByRole('dialog')).not.toBeInTheDocument();
    expect(cloudAgentApi.destroySandbox).not.toHaveBeenCalled();
  });

  it.each(['', '-1', '3651'])('rejects an invalid retention duration (%s)', async (days) => {
    renderPage();
    await screen.findByText('alice@example.com');
    fireEvent.change(screen.getByLabelText(/自动删除天数/), { target: { value: days } });
    fireEvent.click(screen.getByRole('button', { name: '保存删除策略' }));
    expect(await screen.findByText(/请输入 0/)).toBeInTheDocument();
    expect(cloudAgentApi.updateRetention).not.toHaveBeenCalled();
  });

  it('reports failed sandbox operations and retains the current account', async () => {
    vi.mocked(cloudAgentApi.updatePolicy).mockRejectedValueOnce(new Error('fixture'));
    vi.mocked(cloudAgentApi.stopSandbox).mockRejectedValueOnce(new Error('fixture'));
    vi.mocked(cloudAgentApi.destroySandbox).mockRejectedValueOnce(new Error('fixture'));
    vi.mocked(cloudAgentApi.updateRetention).mockRejectedValueOnce(new Error('fixture'));
    renderPage();
    await screen.findByText('alice@example.com');

    fireEvent.click(screen.getByRole('button', { name: '切换为 whitelist' }));
    expect(await screen.findByText('更新账号策略失败。')).toBeInTheDocument();

    fireEvent.click(screen.getByRole('button', { name: '强制停止' }));
    expect(await screen.findByText('停止 Sandbox 失败。')).toBeInTheDocument();

    fireEvent.click(screen.getByRole('button', { name: '销毁卷' }));
    fireEvent.click(await screen.findByRole('button', { name: '确认销毁卷' }));
    expect(await screen.findByText('销毁 Sandbox 失败。')).toBeInTheDocument();

    fireEvent.click(screen.getByRole('button', { name: '保存删除策略' }));
    expect(await screen.findByText('保存自动删除策略失败。')).toBeInTheDocument();
    expect(screen.getByText('alice@example.com')).toBeInTheDocument();
  });

  it('renders an account without a sandbox and supports switching from whitelist', async () => {
    vi.mocked(cloudAgentApi.listAccounts).mockResolvedValueOnce({
      accounts: [
        {
          account_id: 'fixture-account',
          email: 'fixture@example.test',
          max_active_runs: 1,
          egress_mode: 'whitelist',
          created_at: '2026-12-03T00:00:00Z',
        },
      ],
    });
    vi.mocked(cloudAgentApi.listSandboxes).mockResolvedValueOnce({ sandboxes: [] });
    vi.mocked(cloudAgentApi.getRetention).mockResolvedValueOnce({ auto_delete_after_days: 7 });
    vi.mocked(cloudAgentApi.updateRetention).mockResolvedValueOnce({ auto_delete_after_days: 0 });
    renderPage();

    expect(await screen.findByText('fixture@example.test')).toBeInTheDocument();
    expect(screen.getByText('stopped')).toBeInTheDocument();
    expect(await screen.findByText(/闲置 7 天后自动删除/)).toBeInTheDocument();
    fireEvent.click(screen.getByRole('button', { name: /切换为\s*blacklist/ }));
    await waitFor(() =>
      expect(cloudAgentApi.updatePolicy).toHaveBeenCalledWith('fixture-account', {
        max_active_runs: 1,
        egress_mode: 'blacklist',
      }),
    );
    fireEvent.change(screen.getByLabelText(/自动删除天数/), { target: { value: '0' } });
    fireEvent.click(screen.getByRole('button', { name: '保存删除策略' }));
    expect(await screen.findByText('已设为默认不自动删除 Sandbox。')).toBeInTheDocument();
  });

  it('distinguishes an empty account list from a failed read and supports retry', async () => {
    vi.mocked(cloudAgentApi.listAccounts).mockResolvedValueOnce({ accounts: [] });
    const { unmount } = renderPage();
    expect(await screen.findByText(/当前暂无已注册/)).toBeInTheDocument();
    unmount();

    // Exhaust the hook's single automatic retry (shouldRetryApiRequest) so the
    // error state renders before exercising the explicit Retry button.
    vi.mocked(cloudAgentApi.listAccounts)
      .mockRejectedValueOnce(new Error('fixture'))
      .mockRejectedValueOnce(new Error('fixture'));
    renderPage();
    expect(await screen.findByRole('alert', {}, { timeout: 3000 })).toHaveTextContent(/加载云端 Agent 数据失败/);
    fireEvent.click(screen.getByRole('button', { name: '重试' }));
    expect(await screen.findByText('alice@example.com')).toBeInTheDocument();
  });

  it('renders accounts and sandboxes and triggers stop, confirmed destroy, and egress toggle', async () => {
    renderPage();

    expect(await screen.findByText('alice@example.com')).toBeInTheDocument();
    expect(screen.getByText('running')).toBeInTheDocument();
    expect(screen.getByText(/默认不自动删除/)).toBeInTheDocument();

    fireEvent.change(screen.getByLabelText(/自动删除天数/), {
      target: { value: '30' },
    });
    fireEvent.click(screen.getByRole('button', { name: '保存删除策略' }));
    await waitFor(() => {
      expect(cloudAgentApi.updateRetention).toHaveBeenCalledWith(30);
    });

    fireEvent.click(screen.getByRole('button', { name: '切换为 whitelist' }));
    await waitFor(() => {
      expect(cloudAgentApi.updatePolicy).toHaveBeenCalledWith('acct-1', {
        max_active_runs: 2,
        egress_mode: 'whitelist',
      });
    });

    fireEvent.click(screen.getByRole('button', { name: '强制停止' }));
    await waitFor(() => {
      expect(cloudAgentApi.stopSandbox).toHaveBeenCalledWith('acct-1');
    });

    fireEvent.click(screen.getByRole('button', { name: '销毁卷' }));
    fireEvent.click(await screen.findByRole('button', { name: '确认销毁卷' }));
    await waitFor(() => {
      expect(cloudAgentApi.destroySandbox).toHaveBeenCalledWith('acct-1', true);
    });
  });
});
