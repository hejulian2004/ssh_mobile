import { filterCopy } from './telemetry-filter-copy';
import type { FormEvent, ReactNode } from 'react';
import { Search } from 'lucide-react';
import { Button } from '../../../components/ui';
import type { Platform, Severity, TelemetryFilter } from '../../../schemas/telemetry';

const SEVERITY_OPTIONS: Array<{ label: string; value: Severity }> = [
  { label: 'INFO', value: 'info' },
  { label: 'WARN', value: 'warn' },
  { label: 'ERROR', value: 'error' },
  { label: 'CRITICAL', value: 'critical' },
];

const PLATFORM_OPTIONS: Array<{ label: string; value: Platform }> = [
  { label: 'Android', value: 'android' },
  { label: 'iOS', value: 'ios' },
  { label: 'Linux', value: 'linux' },
  { label: 'macOS', value: 'macos' },
  { label: 'Windows', value: 'windows' },
];

export function TelemetryFilterPanel({
  filter,
  onChange,
  onSearch,
  onReset,
  variant = 'events',
  showPlatform,
  showEventName,
  showTimeRange,
  featurePlaceholder,
}: {
  filter: Partial<TelemetryFilter>;
  onChange: (updater: (prev: Partial<TelemetryFilter>) => Partial<TelemetryFilter>) => void;
  onSearch: (e?: FormEvent) => void;
  onReset: () => void;
  variant?: 'events' | 'diagnostics';
  showPlatform?: boolean;
  showEventName?: boolean;
  showTimeRange?: boolean;
  featurePlaceholder?: string;
}): ReactNode {
  const isEvents = variant === 'events';
  const effectiveShowPlatform = showPlatform ?? isEvents;
  const effectiveShowEventName = showEventName ?? isEvents;
  const effectiveShowTimeRange = showTimeRange ?? isEvents;
  const effectivePlaceholder = featurePlaceholder ?? (isEvents
    ? filterCopy.eventFeaturePlaceholder
    : filterCopy.diagnosticFeaturePlaceholder);

  return (
    <form className="filter-panel" onSubmit={onSearch}>
      <div className="filter-panel__tier">
        {effectiveShowTimeRange ? (
          <div className="filter-group" role="group" aria-label={filterCopy.timeRange}>
            {(['1h', '24h', '7d', '30d', 'all'] as const).map((tr) => (
              <button
                key={tr}
                type="button"
                className={`filter-button${filter.timeRange === tr ? ' filter-button--active' : ''}`}
                onClick={() => onChange((prev) => ({ ...prev, timeRange: tr }))}
                aria-pressed={filter.timeRange === tr}
              >
                {tr === 'all' ? filterCopy.allRanges : tr}
              </button>
            ))}
          </div>
        ) : null}

        <select
          className="form-select"
          value={filter.severity ?? ''}
          onChange={(e) => onChange((prev) => ({
            ...prev,
            severity: (e.target.value || undefined) as Severity | undefined,
          }))}
          aria-label={filterCopy.severity}
        >
          <option value="">{effectiveShowPlatform ? filterCopy.allSeverities : filterCopy.allLogLevels}</option>
          {SEVERITY_OPTIONS.map((s) => (
            <option key={s.value} value={s.value}>{s.label}</option>
          ))}
        </select>

        {effectiveShowPlatform ? (
          <select
            className="form-select"
            value={filter.platform ?? ''}
            onChange={(e) => onChange((prev) => ({
              ...prev,
              platform: (e.target.value || undefined) as Platform | undefined,
            }))}
            aria-label={filterCopy.platform}
          >
            <option value="">{filterCopy.allPlatforms}</option>
            {PLATFORM_OPTIONS.map((p) => (
              <option key={p.value} value={p.value}>{p.label}</option>
            ))}
          </select>
        ) : null}
      </div>

      <div className="filter-panel__grid">
        {effectiveShowEventName ? (
          <input
            type="text"
            placeholder={filterCopy.eventPlaceholder}
            className="form-control"
            value={filter.eventName ?? ''}
            onChange={(e) => onChange((prev) => ({ ...prev, eventName: e.target.value }))}
            aria-label={filterCopy.eventName}
          />
        ) : null}

        <input
          type="text"
          placeholder={effectivePlaceholder}
          className="form-control"
          value={filter.feature ?? ''}
          onChange={(e) => onChange((prev) => ({ ...prev, feature: e.target.value }))}
          aria-label={filterCopy.feature}
        />

        <input
          type="text"
          placeholder={filterCopy.devicePlaceholder}
          className="form-control"
          value={filter.deviceId ?? ''}
          onChange={(e) => onChange((prev) => ({ ...prev, deviceId: e.target.value }))}
          aria-label={filterCopy.deviceId}
        />

        <input
          type="text"
          placeholder={filterCopy.tracePlaceholder}
          className="form-control"
          value={filter.traceId ?? ''}
          onChange={(e) => onChange((prev) => ({ ...prev, traceId: e.target.value }))}
          aria-label={filterCopy.traceId}
        />

        <input
          type="text"
          placeholder={filterCopy.errorPlaceholder}
          className="form-control"
          value={filter.errorCode ?? ''}
          onChange={(e) => onChange((prev) => ({ ...prev, errorCode: e.target.value }))}
          aria-label={filterCopy.errorCode}
        />

        <input
          type="text"
          placeholder={filterCopy.releasePlaceholder}
          className="form-control"
          value={filter.releaseChannel ?? ''}
          onChange={(e) => onChange((prev) => ({ ...prev, releaseChannel: e.target.value }))}
          aria-label={filterCopy.releaseChannel}
        />
      </div>

      <div className="filter-panel__actions">
        <Button type="button" variant="quiet" onClick={onReset}>
          {filterCopy.reset}
        </Button>
        <Button type="submit" variant="primary">
          <Search size={15} aria-hidden="true" />
          {filterCopy.submit}
        </Button>
      </div>
    </form>
  );
}
