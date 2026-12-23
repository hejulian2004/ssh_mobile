// Unit tests for cloudAgentApi covering every endpoint path, payload,
// optional deleteVolume flag, and optional AbortSignal branch.

import { afterEach, describe, expect, it, vi } from 'vitest';
import { cloudAgentApi } from './cloud-agent';

function jsonResponse(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}

describe('cloudAgentApi', () => {
  afterEach(() => {
    vi.unstubAllGlobals();
  });

  it('calls every endpoint both without and with an AbortSignal', async () => {
    const controller = new AbortController();
    const fetchMock = vi.fn().mockImplementation((url: string) => {
      if (url.includes('/agent/accounts') && !url.includes('/stop') && !url.includes('/destroy') && !url.includes('/policy')) {
        return Promise.resolve(jsonResponse({ accounts: [] }));
      }
      if (url.includes('/agent/sandboxes')) {
        return Promise.resolve(jsonResponse({ sandboxes: [] }));
      }
      if (url.includes('/agent/retention')) {
        return Promise.resolve(jsonResponse({ auto_delete_after_days: 0 }));
      }
      return Promise.resolve(jsonResponse({ status: 'ok', updated: true }));
    });
    vi.stubGlobal('fetch', fetchMock);

    await cloudAgentApi.listAccounts();
    await cloudAgentApi.listAccounts(controller.signal);
    await cloudAgentApi.listSandboxes();
    await cloudAgentApi.listSandboxes(controller.signal);
    await cloudAgentApi.getRetention();
    await cloudAgentApi.getRetention(controller.signal);
    await cloudAgentApi.updateRetention(7);
    await cloudAgentApi.updateRetention(7, controller.signal);
    await cloudAgentApi.stopSandbox('acct/1');
    await cloudAgentApi.stopSandbox('acct/1', controller.signal);
    await cloudAgentApi.destroySandbox('acct/1');
    await cloudAgentApi.destroySandbox('acct/1', true, controller.signal);
    await cloudAgentApi.updatePolicy('acct/1', { max_active_runs: 2, egress_mode: 'whitelist' });
    await cloudAgentApi.updatePolicy('acct/1', { max_active_runs: 2, egress_mode: 'whitelist' }, controller.signal);

    expect(fetchMock).toHaveBeenCalledTimes(14);
    expect(fetchMock).toHaveBeenCalledWith(
      '/api/admin/v1/agent/accounts/acct%2F1/destroy?delete_volume=false',
      expect.objectContaining({ method: 'POST' }),
    );
    expect(fetchMock).toHaveBeenCalledWith(
      '/api/admin/v1/agent/accounts/acct%2F1/destroy?delete_volume=true',
      expect.objectContaining({ method: 'POST', signal: expect.any(AbortSignal) }),
    );
  });
});
