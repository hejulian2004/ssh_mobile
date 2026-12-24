// Canonical Admin API route definitions and endpoint path builders.
// Supports runtime/build configuration via import.meta.env.VITE_ADMIN_API_BASE_URL.

export const ADMIN_API_PREFIX = (
  typeof import.meta !== 'undefined' && import.meta.env && import.meta.env.VITE_ADMIN_API_BASE_URL
) ? import.meta.env.VITE_ADMIN_API_BASE_URL : '/api/admin/v1';

export const AdminApiRoutes = {
  auth: {
    session: `${ADMIN_API_PREFIX}/auth/session`,
    login: `${ADMIN_API_PREFIX}/auth/login`,
    logout: `${ADMIN_API_PREFIX}/auth/logout`,
  },
  overview: `${ADMIN_API_PREFIX}/overview`,
  devices: {
    list: `${ADMIN_API_PREFIX}/devices`,
    revoke: (deviceId: string) =>
      `${ADMIN_API_PREFIX}/devices/${encodeURIComponent(deviceId)}/revoke`,
  },
  access: {
    token: `${ADMIN_API_PREFIX}/access/enrollment-token`,
    rotateToken: `${ADMIN_API_PREFIX}/access/enrollment-token/rotate`,
  },
  telemetry: {
    overview: `${ADMIN_API_PREFIX}/telemetry/overview`,
    events: `${ADMIN_API_PREFIX}/telemetry/events`,
    diagnostics: `${ADMIN_API_PREFIX}/telemetry/diagnostics`,
    settings: `${ADMIN_API_PREFIX}/telemetry/settings`,
  },
  cloudAgent: {
    accounts: `${ADMIN_API_PREFIX}/agent/accounts`,
    sandboxes: `${ADMIN_API_PREFIX}/agent/sandboxes`,
    retention: `${ADMIN_API_PREFIX}/agent/retention`,
    stopSandbox: (accountId: string) =>
      `${ADMIN_API_PREFIX}/agent/accounts/${encodeURIComponent(accountId)}/stop`,
    destroySandbox: (accountId: string, deleteVolume = false) =>
      `${ADMIN_API_PREFIX}/agent/accounts/${encodeURIComponent(accountId)}/destroy?delete_volume=${deleteVolume ? 'true' : 'false'}`,
    updatePolicy: (accountId: string) =>
      `${ADMIN_API_PREFIX}/agent/accounts/${encodeURIComponent(accountId)}/policy`,
  },
} as const;
