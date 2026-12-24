// Tests for Cloud Agent polling hooks, AbortSignal forwarding, and canonical URLs.

import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { act, renderHook } from '@testing-library/react';
import type { ReactNode } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import {
  useCloudAgentAccounts,
  useCloudAgentRetention,
  useCloudAgentSandboxes,
} from './use-cloud-agent';

/** Creates a 200 JSON fetch Response for hook tests. */
function jsonResponse(body: unknown) {
  return new Response(JSON.stringify(body), {
    status: 200,
    headers: { 'Content-Type': 'application/json' },
  });
}

/** Creates a React Query wrapper without retries. */
function createWrapper() {
  const queryClient = new QueryClient({
    defaultOptions: { queries: { retry: false } },
  });
  return function Wrapper({ children }: { children: ReactNode }) {
    return <QueryClientProvider client={queryClient}>{children}</QueryClientProvider>;
  };
}

describe('cloud agent hooks', () => {
  afterEach(() => {
    vi.useRealTimers();
    vi.unstubAllGlobals();
  });

  it('polls accounts and sandboxes every 15 seconds using canonical routes', async () => {
    vi.useFakeTimers();
    const fetchMock = vi.fn((url: string) => {
      if (url.endsWith('/accounts')) return Promise.resolve(jsonResponse({ accounts: [] }));
      if (url.endsWith('/sandboxes')) return Promise.resolve(jsonResponse({ sandboxes: [] }));
      return Promise.resolve(jsonResponse({ auto_delete_after_days: 0 }));
    });
    vi.stubGlobal('fetch', fetchMock);

    const wrapper = createWrapper();
    const accounts = renderHook(() => useCloudAgentAccounts(), { wrapper });
    const sandboxes = renderHook(() => useCloudAgentSandboxes(), { wrapper });
    const retention = renderHook(() => useCloudAgentRetention(), { wrapper });

    await act(async () => {
      await vi.advanceTimersByTimeAsync(0);
    });
    expect(accounts.result.current.isSuccess).toBe(true);
    expect(sandboxes.result.current.isSuccess).toBe(true);
    expect(retention.result.current.isSuccess).toBe(true);
    expect(fetchMock).toHaveBeenCalledTimes(3);

    await act(async () => {
      await vi.advanceTimersByTimeAsync(15_000);
    });
    expect(fetchMock).toHaveBeenCalledTimes(5);
    expect(fetchMock.mock.calls[0][0]).toBe('/api/admin/v1/agent/accounts');
    expect(fetchMock.mock.calls[1][0]).toBe('/api/admin/v1/agent/sandboxes');
    expect(fetchMock.mock.calls[2][0]).toBe('/api/admin/v1/agent/retention');
    accounts.unmount();
    sandboxes.unmount();
    retention.unmount();
  });
});
