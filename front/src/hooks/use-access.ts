// Domain query and mutation hook encapsulating the short-lived, memory-only
// Admin enrollment token lifecycle and abort/unmount safety guarantees.

import { useCallback, useEffect, useRef, useState } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { accessApi } from '../api/access';
import { isAbortError, shouldRetryApiRequest } from '../api/errors';
import { queryKeys } from '../api/query-keys';

const TOKEN_CACHE_TTL_MS = 30_000;

/** Callbacks invoked after an explicit enrollment token rotation completes. */
export interface RotateTokenCallbacks {
  onSuccess?: () => void;
  onError?: (error: unknown) => void;
}

/** Manages on-demand reads, 30s memory-only caching, and safe rotation. */
export function useAccessToken() {
  const [revealed, setRevealed] = useState(false);
  const [tokenRequested, setTokenRequested] = useState(false);
  const queryClient = useQueryClient();
  const tokenQuery = useQuery({
    queryKey: queryKeys.token,
    queryFn: ({ signal }) => accessApi.token(signal),
    enabled: false,
    staleTime: TOKEN_CACHE_TTL_MS,
    gcTime: TOKEN_CACHE_TTL_MS,
    retry: shouldRetryApiRequest,
  });
  const tokenRequestRef = useRef<Promise<string> | null>(null);
  const rotateAbortRef = useRef<AbortController | null>(null);
  const mountedRef = useRef(true);

  /** Clears the enrollment token entry from TanStack Query's cache. */
  const resetTokenQuery = useCallback(() => {
    void queryClient.resetQueries({ queryKey: queryKeys.token, exact: true });
  }, [queryClient]);

  /** Clears cached token material and resets local reveal state. */
  const clearTokenCache = useCallback(() => {
    resetTokenQuery();
    setTokenRequested(false);
    setRevealed(false);
  }, [resetTokenQuery]);

  // Drop the cleartext enrollment token after its short memory-only TTL.
  useEffect(() => {
    if (!tokenQuery.data) return undefined;
    const timeoutId = window.setTimeout(clearTokenCache, TOKEN_CACHE_TTL_MS);
    return () => window.clearTimeout(timeoutId);
  }, [clearTokenCache, tokenQuery.data]);

  // Abort pending work and clear cached secrets when leaving the route.
  useEffect(() => {
    mountedRef.current = true;
    return () => {
      mountedRef.current = false;
      rotateAbortRef.current?.abort();
      tokenRequestRef.current = null;
      resetTokenQuery();
    };
  }, [resetTokenQuery]);

  /** Fetches the enrollment token once on demand and coalesces concurrent calls. */
  const ensureToken = useCallback(async (fallbackErrorMessage: string) => {
    const cachedToken = tokenQuery.data?.enrollment_token;
    if (cachedToken) return cachedToken;

    setTokenRequested(true);
    const pendingRequest = tokenRequestRef.current;
    if (pendingRequest) return pendingRequest;

    const requestPromise = tokenQuery.refetch()
      .then((result) => {
        if (!mountedRef.current) throw new DOMException('Access page inactive', 'AbortError');
        if (result.data?.enrollment_token) return result.data.enrollment_token;
        throw result.error instanceof Error ? result.error : new Error(fallbackErrorMessage);
      })
      .finally(() => {
        if (tokenRequestRef.current === requestPromise) {
          tokenRequestRef.current = null;
        }
      });
    tokenRequestRef.current = requestPromise;
    return requestPromise;
  }, [tokenQuery]);

  const rotateMutation = useMutation({
    gcTime: 0,
    mutationFn: async () => {
      rotateAbortRef.current?.abort();
      tokenRequestRef.current = null;
      clearTokenCache();
      const controller = new AbortController();
      rotateAbortRef.current = controller;
      const result = await accessApi.rotateToken(controller.signal);
      if (!mountedRef.current) return false;
      queryClient.setQueryData(queryKeys.token, result);
      return true;
    },
  });

  /** Explicitly rotates the enrollment token without storing plaintext in MutationCache. */
  const rotateToken = useCallback((callbacks?: RotateTokenCallbacks) => {
    rotateMutation.mutate(undefined, {
      onSuccess: (tokenApplied) => {
        if (!mountedRef.current || !tokenApplied) return;
        setRevealed(true);
        callbacks?.onSuccess?.();
      },
      onError: (error) => {
        if (!mountedRef.current || isAbortError(error)) return;
        callbacks?.onError?.(error);
      },
    });
  }, [rotateMutation]);

  return {
    token: tokenQuery.data?.enrollment_token,
    tokenRequested,
    revealed,
    setRevealed,
    isError: tokenQuery.isError,
    error: tokenQuery.error,
    isFetching: tokenQuery.isFetching,
    isRotating: rotateMutation.isPending,
    ensureToken,
    rotateToken,
    isMounted: () => mountedRef.current,
  };
}
