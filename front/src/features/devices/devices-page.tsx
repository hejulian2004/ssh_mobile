import { uiCopy } from '../../components/ui-copy';
import { deviceCopy } from './device-copy';
import { useEffect, useMemo, useRef, useState } from 'react';
import { useMutation, useQueryClient } from '@tanstack/react-query';
import { Check, Filter, Globe2, Search, Server, ShieldOff, SlidersHorizontal, Wifi, X } from 'lucide-react';
import { devicesApi } from '../../api/devices';
import { ApiRequestError, isAbortError } from '../../api/errors';
import { queryKeys } from '../../api/query-keys';
import type { DevicesResponse, EnrolledDevice } from '../../schemas/devices';
import { ConfirmDialog } from '../../components/confirm-dialog';
import { useToast } from '../../components/toast';
import {
  Badge,
  Button,
  ConnectionBadge,
  EmptyState,
  ErrorState,
  InlineNotice,
  PageHeader,
  Skeleton,
} from '../../components/ui';
import { useAdminDevices } from '../../hooks/use-admin-devices';
import { formatDate } from '../../utils/format';

type DeviceFilter = 'all' | 'online' | 'offline';

export function DevicesPage() {
  const devicesQuery = useAdminDevices();
  const [search, setSearch] = useState('');
  const [filter, setFilter] = useState<DeviceFilter>('all');
  const [selectedDevice, setSelectedDevice] = useState<EnrolledDevice | null>(null);
  const queryClient = useQueryClient();
  const toast = useToast();
  const revokeAbortRef = useRef<AbortController | null>(null);
  const mountedRef = useRef(true);

  useEffect(() => {
    mountedRef.current = true;
    return () => {
      mountedRef.current = false;
      revokeAbortRef.current?.abort();
    };
  }, []);

  const revokeMutation = useMutation({
    mutationFn: (deviceId: string) => {
      revokeAbortRef.current?.abort();
      const controller = new AbortController();
      revokeAbortRef.current = controller;
      return devicesApi.revoke(deviceId, controller.signal);
    },
    onSuccess: (_result, deviceId) => {
      queryClient.setQueryData<DevicesResponse>(queryKeys.devices, (current) => {
        if (!current) return current;
        const items = current.items.filter((device) => device.device_id !== deviceId);
        return {
          ...current,
          items,
          total: items.length === current.items.length ? current.total : Math.max(0, current.total - 1),
        };
      });
      void queryClient.invalidateQueries({ queryKey: queryKeys.devices });
      if (!mountedRef.current) return;
      setSelectedDevice(null);
      toast.push(deviceCopy.revoked(deviceId), 'success');
    },
    onError: (error) => {
      if (!mountedRef.current || isAbortError(error)) return;
      toast.push(error instanceof ApiRequestError ? error.message : deviceCopy.revokeFailed, 'error');
    },
  });

  const devicesResponse = devicesQuery.data;
  // presence_available === false：presence 查询失败，每台设备的 online 是"未知"而非
  // "离线"，在线/离线筛选无意义，收敛为"全部"。schema 保证字段存在，数据就绪后不再
  // 用默认值兜底（避免把缺失字段默认成"presence 可用"的误导方向）。
  const devices = useMemo(() => {
    if (!devicesResponse) return [];
    const presenceAvailable = devicesResponse.presence_available;
    const effectiveFilter = presenceAvailable ? filter : 'all';
    const normalizedSearch = search.trim().toLowerCase();
    return devicesResponse.items.filter((device) => {
      const matchesSearch = !normalizedSearch
        || device.device_id.toLowerCase().includes(normalizedSearch)
        || device.platform.toLowerCase().includes(normalizedSearch);
      const matchesFilter = effectiveFilter === 'all' || (effectiveFilter === 'online' ? device.online : !device.online);
      return matchesSearch && matchesFilter;
    });
  }, [devicesResponse, filter, search]);

  // presence 不可用时把已选的在线/离线筛选重置为"全部"，presence 恢复后不会静默回套
  // 旧筛选（disabled 的按钮在故障期间也无法清除）。
  useEffect(() => {
    if (devicesResponse && !devicesResponse.presence_available && filter !== 'all') {
      setFilter('all');
    }
  }, [devicesResponse, filter]);

  if (devicesQuery.isPending && !devicesResponse) return <DevicesSkeleton />;
  if (devicesQuery.isError && !devicesResponse) {
    return (
      <div className="page page--narrow">
        <PageHeader eyebrow={deviceCopy.eyebrow} title={deviceCopy.heading} description={deviceCopy.errorDescription} />
        <ErrorState
          description={devicesQuery.error instanceof ApiRequestError ? devicesQuery.error.message : undefined}
          onRetry={() => void devicesQuery.refetch()}
        />
      </div>
    );
  }
  if (!devicesResponse) return null;

  // schema 保证 presence_available 存在；数据就绪后直接取原始值（与 Overview 页一致）。
  const presenceAvailable = devicesResponse.presence_available;
  const effectiveFilter = presenceAvailable ? filter : 'all';
  const refreshFailed = devicesQuery.isError;
  const refreshError = devicesQuery.error instanceof ApiRequestError
    ? devicesQuery.error.message
    : deviceCopy.refreshFailed;

  return (
    <div className="page">
      <PageHeader
        eyebrow={deviceCopy.eyebrow}
        title={deviceCopy.heading}
        description={deviceCopy.description}
        action={(
          <Button variant="outline" onClick={() => void devicesQuery.refetch()} loading={devicesQuery.isFetching}>
            <Wifi size={15} aria-hidden="true" />
            {deviceCopy.refresh}
          </Button>
        )}
      />

      {!presenceAvailable ? (
        <InlineNotice tone="warning">{deviceCopy.presenceWarning}</InlineNotice>
      ) : null}

      {refreshFailed ? (
        <InlineNotice tone="warning">{deviceCopy.staleSnapshot(refreshError)}</InlineNotice>
      ) : null}

      <div className="list-toolbar">
        <label className="search-box">
          <Search size={17} aria-hidden="true" />
          <span className="sr-only">{deviceCopy.search}</span>
          <input
            value={search}
            onChange={(event) => setSearch(event.target.value)}
            placeholder={deviceCopy.searchPlaceholder}
          />
          {search ? (
            <button type="button" className="search-box__clear" aria-label={deviceCopy.clearSearch} onClick={() => setSearch('')}>
              <X size={15} />
            </button>
          ) : null}
        </label>
        <div className="filter-group" aria-label={deviceCopy.filterLabel}>
          <Filter size={15} aria-hidden="true" />
          {(['all', 'online', 'offline'] as DeviceFilter[]).map((value) => (
            <button
              type="button"
              key={value}
              className={`filter-button${effectiveFilter === value ? ' filter-button--active' : ''}`}
              onClick={() => setFilter(value)}
              aria-pressed={effectiveFilter === value}
              disabled={!presenceAvailable && value !== 'all'}
              title={!presenceAvailable && value !== 'all' ? deviceCopy.presenceUnavailable : undefined}
            >
              {value === 'all' ? deviceCopy.all : value === 'online' ? uiCopy.online : uiCopy.offline}
            </button>
          ))}
        </div>
        <span className="list-toolbar__count">{deviceCopy.deviceCount(devices.length, devicesResponse.total)}</span>
      </div>

      <section className="table-panel">
        <div className="table-panel__head">
          <div>
            <p className="eyebrow">{deviceCopy.deviceListEyebrow}</p>
            <h2>{deviceCopy.deviceListHeading}</h2>
          </div>
          <Badge tone="neutral"><SlidersHorizontal size={13} /> {deviceCopy.protocolLabel}</Badge>
        </div>
        {devicesResponse.items.length === 0 ? (
          <EmptyState title={deviceCopy.noDevices} description={deviceCopy.enrollFirstDevice} icon={<ServerIcon />} />
        ) : devices.length === 0 ? (
          <EmptyState title={deviceCopy.noResults} description={deviceCopy.changeFilters} icon={<Search size={21} />} />
        ) : (
          <div className="table-scroll">
            <table className="device-table">
              <thead>
                <tr>
                  <th scope="col">{deviceCopy.device}</th>
                  <th scope="col">{deviceCopy.platform}</th>
                  <th scope="col">{deviceCopy.protocol}</th>
                  <th scope="col">{deviceCopy.enrolledAt}</th>
                  <th scope="col">{deviceCopy.status}</th>
                  <th scope="col">{deviceCopy.publicEndpoint}</th>
                  <th scope="col"><span className="sr-only">{deviceCopy.action}</span></th>
                </tr>
              </thead>
              <tbody>
                {devices.map((device) => {
                  // presence 故障时后端把 online 置 false，但状态是"未知"：图标/地址
                  // 不得按"确定离线"渲染（badge 已显示"未知"），否则同一行自相矛盾。
                  const knownOnline = presenceAvailable && device.online;
                  return (
                    <tr key={device.device_id}>
                      <td data-label={deviceCopy.device}>
                        <div className="device-cell">
                          <span className={`device-cell__icon${knownOnline ? ' device-cell__icon--online' : ''}`}><ServerIcon /></span>
                          <div>
                            <strong className="type-mono">{device.device_id}</strong>
                            {device.public_key_fingerprint ? <span className="type-mono device-cell__fingerprint">{device.public_key_fingerprint}</span> : null}
                          </div>
                        </div>
                      </td>
                      <td data-label={deviceCopy.platform}><Badge tone="neutral">{device.platform || deviceCopy.unknownPlatform}</Badge></td>
                      <td data-label={deviceCopy.protocol}><span className="protocol-label"><Check size={14} /> {deviceCopy.protocolVersion(device.protocol_version)}</span></td>
                      <td data-label={deviceCopy.enrolledAt}><span className="muted-value">{formatDate(device.enrolled_at)}</span></td>
                      <td data-label={deviceCopy.status}><ConnectionBadge online={knownOnline} available={presenceAvailable} /></td>
                      <td data-label={deviceCopy.publicEndpoint}>
                        <DeviceEndpoint
                          address={device.remote_addr}
                          online={knownOnline}
                          available={presenceAvailable}
                        />
                      </td>
                      <td data-label={deviceCopy.action} className="device-table__action">
                        <Button
                          variant="danger"
                          aria-label={deviceCopy.revokeDevice(device.device_id)}
                          onClick={() => setSelectedDevice(device)}
                        >
                          <ShieldOff size={14} />
                          {deviceCopy.revoke}
                        </Button>
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
        )}
      </section>

      {selectedDevice ? (
        <ConfirmDialog
          title={deviceCopy.revokeTitle}
          description={deviceCopy.revokeDescription(selectedDevice.device_id)}
          confirmLabel={deviceCopy.confirmRevoke}
          loading={revokeMutation.isPending}
          onCancel={() => setSelectedDevice(null)}
          onConfirm={() => revokeMutation.mutate(selectedDevice.device_id)}
        />
      ) : null}
    </div>
  );
}

function DeviceEndpoint({
  address,
  online,
  available,
}: {
  address: string;
  online: boolean;
  available: boolean;
}) {
  if (!available) {
    return <span className="device-endpoint device-endpoint--muted">{deviceCopy.endpointUnavailable}</span>;
  }
  if (!online) {
    return <span className="device-endpoint device-endpoint--muted">{deviceCopy.notConnected}</span>;
  }
  if (!address) {
    return <span className="device-endpoint device-endpoint--muted">{deviceCopy.endpointMissing}</span>;
  }
  return (
    <span className="device-endpoint" title={deviceCopy.currentEndpoint(address)}>
      <Globe2 size={14} aria-hidden="true" />
      <span className="device-endpoint__value">{address}</span>
    </span>
  );
}

function DevicesSkeleton() {
  return (
    <div className="page">
      <PageHeader eyebrow={deviceCopy.eyebrow} title={deviceCopy.heading} description={deviceCopy.loading} />
      <section className="table-panel skeleton-table">
        <Skeleton className="skeleton-heading" />
        {Array.from({ length: 4 }, (_, index) => <Skeleton className="skeleton-row" key={index} />)}
      </section>
    </div>
  );
}

function ServerIcon() {
  return <Server size={19} strokeWidth={1.7} aria-hidden="true" />;
}
