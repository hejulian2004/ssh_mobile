// Independent unit tests for useAccessToken lifecycle, TTL expiry, and
// unmount/abort safety guarantees.

import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { act, renderHook, waitFor } from '@testing-library/react';
import type { ReactNode } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { queryKeys } from '../api/query-keys';
import { useAccessToken } from './use-access';

function jsonResponse(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}

function createWrapper(queryClient: QueryClient) {
  return function Wrapper({ children }: { children: ReactNode }) {
    return (
      <QueryClientProvider client={queryClient}>
        {children}
      </QueryClientProvider>
    );
  };
}

describe('useAccessToken', () => {
  afterEach(() => {
    vi.useRealTimers();
    vi.unstubAllGlobals();
  });

  it('defers token fetching until requested and clears cache after 30s TTL', async () => {
    vi.useFakeTimers();
    const fetchMock = vi.fn().mockResolvedValue(jsonResponse({ enrollment_token: 'hook-secret' }));
    vi.stubGlobal('fetch', fetchMock);
    const queryClient = new QueryClient({ defaultOptions: { queries: { retry: false } } });
    const { result, unmount } = renderHook(() => useAccessToken(), {
      wrapper: createWrapper(queryClient),
    });

    expect(fetchMock).not.toHaveBeenCalled();

    let fetched = '';
    await act(async () => {
      fetched = await result.current.ensureToken('read failed');
    });
    expect(fetched).toBe('hook-secret');
    expect(queryClient.getQueryData(queryKeys.token)).toEqual({ enrollment_token: 'hook-secret' });

    await act(async () => {
      await vi.advanceTimersByTimeAsync(30_000);
    });
    expect(queryClient.getQueryData(queryKeys.token)).toBeUndefined();
    expect(result.current.revealed).toBe(false);
    unmount();
  });

  it('keeps rotated plaintext out of MutationCache and blocks late reads after unmount', async () => {
    let readSignal: AbortSignal | null | undefined;
    let resolveRead: ((response: Response) => void) | undefined;
    const fetchMock = vi.fn().mockImplementation((path: string, init: RequestInit) => {
      if (path.endsWith('/enrollment-token')) {
        readSignal = init.signal;
        return new Promise<Response>((resolve) => {
          resolveRead = resolve;
        });
      }
      return Promise.resolve(jsonResponse({ enrollment_token: 'rotated-hook-token' }));
    });
    vi.stubGlobal('fetch', fetchMock);
    const queryClient = new QueryClient({ defaultOptions: { queries: { retry: false } } });
    const onSuccess = vi.fn();
    const { result, unmount } = renderHook(() => useAccessToken(), {
      wrapper: createWrapper(queryClient),
    });

    act(() => {
      void result.current.ensureToken('read failed').catch(() => undefined);
    });
    await waitFor(() => expect(fetchMock).toHaveBeenCalledOnce());

    act(() => {
      result.current.rotateToken({ onSuccess });
    });
    await waitFor(() => expect(onSuccess).toHaveBeenCalledOnce());
    expect(readSignal?.aborted).toBe(true);
    expect(queryClient.getQueryData(queryKeys.token)).toEqual({ enrollment_token: 'rotated-hook-token' });
    expect(JSON.stringify(queryClient.getMutationCache().getAll())).not.toContain('rotated-hook-token');

    unmount();
    await act(async () => {
      resolveRead?.(jsonResponse({ enrollment_token: 'late-old-token' }));
    });
    expect(queryClient.getQueryData(queryKeys.token)).toBeUndefined();
  });
});
