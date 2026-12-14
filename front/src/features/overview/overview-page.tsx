import { uiCopy } from '../../components/ui-copy';
import { overviewCopy } from './overview-copy';
import { type ReactNode } from 'react';
import { Cpu, Gauge, MemoryStick, RefreshCw, Server, TimerReset } from 'lucide-react';
import { ApiRequestError } from '../../api/errors';
import { useAdminOverview } from '../../hooks/use-admin-overview';
import {
  Badge,
  Button,
  ErrorState,
  InlineNotice,
  MetricTile,
  PageHeader,
  SignalRail,
  Skeleton,
} from '../../components/ui';
import { formatDuration, formatLastUpdated } from '../../utils/format';

export function OverviewPage() {
  const statsQuery = useAdminOverview();
  const stats = statsQuery.data;

  if (statsQuery.isPending && !stats) return <OverviewSkeleton />;
  if (statsQuery.isError && !stats) {
    const description = statsQuery.error instanceof ApiRequestError && statsQuery.error.status === 401
      ? overviewCopy.sessionExpired
      : statsQuery.error instanceof ApiRequestError
        ? statsQuery.error.message
        : overviewCopy.checkRelay;
    return (
      <div className="page page--narrow">
        <PageHeader eyebrow={overviewCopy.eyebrow} title={overviewCopy.heading} description={overviewCopy.errorDescription} />
        <ErrorState description={description} onRetry={() => void statsQuery.refetch()} />
      </div>
    );
  }
  if (!stats) return null;

  const presenceAvailable = stats.presence_available;
  const refreshFailed = statsQuery.isError;
  const refreshError = statsQuery.error instanceof ApiRequestError
    ? statsQuery.error.message
    : overviewCopy.refreshFailed;

  return (
    <div className="page">
      <PageHeader
        eyebrow={overviewCopy.eyebrow}
        title={overviewCopy.heading}
        description={overviewCopy.description}
        action={(
          <Button variant="outline" onClick={() => void statsQuery.refetch()} loading={statsQuery.isFetching}>
            <RefreshCw size={15} aria-hidden="true" />
            {overviewCopy.refresh}
          </Button>
        )}
      />

      <div className="snapshot-meta">
        <Badge tone={refreshFailed ? 'warning' : 'online'} dot>
          {refreshFailed ? 'STALE SNAPSHOT' : 'LIVE SNAPSHOT'}
        </Badge>
        <span>{overviewCopy.lastSync(formatLastUpdated(stats.server_time * 1000))}</span>
        <span className="snapshot-meta__separator" aria-hidden="true" />
        <span>{overviewCopy.autoRefresh}</span>
      </div>

      {refreshFailed ? (
        <InlineNotice tone="warning">{overviewCopy.staleSnapshot(refreshError)}</InlineNotice>
      ) : null}

      {!presenceAvailable ? (
        <InlineNotice tone="warning">{overviewCopy.presenceUnavailable}</InlineNotice>
      ) : null}

      <section className="signal-card">
        <div className="section-heading">
          <div>
            <p className="eyebrow">{overviewCopy.signalEyebrow}</p>
            <h2>{overviewCopy.signalHeading}</h2>
          </div>
          <span className="section-heading__note">{overviewCopy.liveSnapshot}</span>
        </div>
        <SignalRail
          nodes={[
            { label: overviewCopy.registered, value: stats.devices.enrolled },
            { label: overviewCopy.onlinePeers, value: presenceAvailable ? stats.devices.online : uiCopy.unknown },
            { label: overviewCopy.activeSessions, value: stats.relay.active_transfers, tone: stats.relay.active_transfers > 0 ? 'amber' : 'teal' },
          ]}
        />
      </section>

      <section className="metric-grid" aria-label={overviewCopy.metrics}>
        <MetricTile label={overviewCopy.registered} value={stats.devices.enrolled} detail={overviewCopy.registeredDetail} accent="teal" />
        <MetricTile label={overviewCopy.onlinePeers} value={presenceAvailable ? stats.devices.online : uiCopy.unknown} detail={presenceAvailable ? overviewCopy.onlineDetail : overviewCopy.presenceDetailUnavailable} accent="teal" />
        <MetricTile label={overviewCopy.activeSessions} value={stats.relay.active_transfers} detail={overviewCopy.activeSessionsDetail} accent={stats.relay.active_transfers > 0 ? 'amber' : 'ink'} />
        <MetricTile label={overviewCopy.memoryAllocation} value={`${stats.runtime.allocated_mem_mb.toFixed(2)} MB`} detail={overviewCopy.goroutineCount(stats.runtime.goroutines)} accent="coral" mono />
      </section>

      <div className="overview-grid">
        <section className="panel">
          <div className="section-heading">
            <div>
              <p className="eyebrow">{overviewCopy.registryEyebrow}</p>
              <h2>{overviewCopy.registryHeading}</h2>
            </div>
            {presenceAvailable ? <Badge tone="neutral">{overviewCopy.onlineBadge(stats.devices.online)}</Badge> : <Badge tone="neutral">{overviewCopy.unknownPresence}</Badge>}
          </div>
          <div className="overview-summary">
            {presenceAvailable ? (
              <strong>{stats.devices.online === 0 ? overviewCopy.noOnlineDevices : overviewCopy.devicesOnline(stats.devices.online)}</strong>
            ) : (
              <strong>{overviewCopy.unknownDeviceCount}</strong>
            )}
            <p>{overviewCopy.devicesPageHint}</p>
          </div>
        </section>

        <section className="panel runtime-panel">
          <div className="section-heading">
            <div>
              <p className="eyebrow">{overviewCopy.runtimeEyebrow}</p>
              <h2>{overviewCopy.runtimeHeading}</h2>
            </div>
            <Gauge size={19} aria-hidden="true" className="section-heading__icon" />
          </div>
          <div className="runtime-list">
            <RuntimeRow icon={<TimerReset size={16} />} label={overviewCopy.uptime} value={formatDuration(stats.uptime_seconds)} mono />
            <RuntimeRow icon={<MemoryStick size={16} />} label={overviewCopy.memory} value={`${stats.runtime.allocated_mem_mb.toFixed(2)} MB`} mono />
            <RuntimeRow icon={<Cpu size={16} />} label={overviewCopy.goroutines} value={String(stats.runtime.goroutines)} mono />
            <RuntimeRow icon={<Server size={16} />} label={overviewCopy.registeredData} value={overviewCopy.deploymentConfiguration} />
          </div>
          <InlineNotice tone="warning">{overviewCopy.restartNotice}</InlineNotice>
        </section>
      </div>

      <div className="sr-only" aria-live="polite">
        {presenceAvailable
          ? overviewCopy.liveSummary(stats.devices.online, stats.relay.active_transfers)
          : overviewCopy.summaryWithoutPresence(stats.relay.active_transfers)}
      </div>
    </div>
  );
}

function RuntimeRow({
  icon,
  label,
  value,
  mono = false,
}: {
  icon: ReactNode;
  label: string;
  value: string;
  mono?: boolean;
}) {
  return (
    <div className="runtime-row">
      <span className="runtime-row__icon">{icon}</span>
      <span>{label}</span>
      <strong className={mono ? 'type-mono' : ''}>{value}</strong>
    </div>
  );
}

function OverviewSkeleton() {
  return (
    <div className="page">
      <PageHeader eyebrow={overviewCopy.eyebrow} title={overviewCopy.heading} description={overviewCopy.loading} />
      <section className="signal-card skeleton-card"><Skeleton className="skeleton-heading" /><Skeleton className="skeleton-rail" /></section>
      <div className="metric-grid">
        {Array.from({ length: 4 }, (_, index) => <Skeleton className="skeleton-metric" key={index} />)}
      </div>
    </div>
  );
}
