import { accessCopy } from './access-copy';
import { useState } from 'react';
import { Check, Copy, Eye, EyeOff, KeyRound, RotateCcw, ShieldCheck } from 'lucide-react';
import { ApiRequestError, isAbortError } from '../../api/errors';
import { ConfirmDialog } from '../../components/confirm-dialog';
import { useToast } from '../../components/toast';
import { Badge, Button, ErrorState, InlineNotice, PageHeader } from '../../components/ui';
import { useAccessToken } from '../../hooks/use-access';
import { copyToClipboard } from '../../utils/format';

/** Displays on-demand access enrollment token controls and rotation confirmation. */
export function AccessPage() {
  const [showRotateDialog, setShowRotateDialog] = useState(false);
  const toast = useToast();
  const {
    token,
    tokenRequested,
    revealed,
    setRevealed,
    isError,
    error,
    isFetching,
    isRotating,
    ensureToken,
    rotateToken,
    isMounted,
  } = useAccessToken();

  const handleReveal = async () => {
    if (revealed) {
      setRevealed(false);
      return;
    }
    try {
      await ensureToken(accessCopy.readFailed);
      if (isMounted()) setRevealed(true);
    } catch {
      // The query error is rendered below without exposing the token or error details.
    }
  };

  const handleCopy = async () => {
    try {
      const value = await ensureToken(accessCopy.readFailed);
      if (!isMounted()) return;
      await copyToClipboard(value);
      if (!isMounted()) return;
      toast.push(accessCopy.copySucceeded, 'success');
    } catch (err) {
      if (!isMounted() || isAbortError(err)) return;
      toast.push(err instanceof Error ? err.message : accessCopy.copyFailed, 'error');
    }
  };

  const handleRotateConfirm = () => {
    rotateToken({
      onSuccess: () => {
        setShowRotateDialog(false);
        toast.push(accessCopy.rotationSucceeded, 'success');
      },
      onError: (err) => {
        toast.push(err instanceof ApiRequestError ? err.message : accessCopy.rotationFailed, 'error');
      },
    });
  };

  if (tokenRequested && isError && !token) {
    return (
      <div className="page page--narrow">
        <PageHeader eyebrow={accessCopy.eyebrow} title={accessCopy.heading} description={accessCopy.errorDescription} />
        <ErrorState
          description={error instanceof ApiRequestError ? error.message : accessCopy.readFailed}
          onRetry={() => void ensureToken(accessCopy.readFailed)}
        />
      </div>
    );
  }

  const tokenLoading = isFetching && !token;

  return (
    <div className="page">
      <PageHeader
        eyebrow={accessCopy.eyebrow}
        title={accessCopy.heading}
        description={accessCopy.description}
        action={<Badge tone="online" dot>{accessCopy.authenticated}</Badge>}
      />

      <div className="access-layout">
        <section className="token-card">
          <div className="token-card__head">
            <div className="token-card__identity">
              <span className="token-card__icon"><KeyRound size={19} /></span>
              <div>
                <p className="eyebrow">{accessCopy.tokenLabel}</p>
                <h2>{accessCopy.tokenHeading}</h2>
              </div>
            </div>
            <Badge tone="warning">{accessCopy.sensitiveCredential}</Badge>
          </div>
          <p className="token-card__description">{accessCopy.fieldDescription}</p>
          <div className="token-field">
            <code aria-live="polite">{token && revealed ? token : token ? maskToken(token) : '••••••••'}</code>
            <Button variant="quiet" loading={tokenLoading} onClick={() => void handleReveal()}>
              {revealed ? <EyeOff size={15} /> : <Eye size={15} />}
              {revealed ? accessCopy.hideToken : tokenLoading ? accessCopy.readingToken : accessCopy.revealToken}
            </Button>
          </div>
          <div className="token-actions">
            <Button variant="outline" loading={tokenLoading} onClick={() => void handleCopy()}>
              <Copy size={15} />
              {accessCopy.copyToken}
            </Button>
            <Button variant="danger" onClick={() => setShowRotateDialog(true)}>
              <RotateCcw size={15} />
              {accessCopy.rotateToken}
            </Button>
          </div>
          <InlineNotice tone="warning">{accessCopy.rotationNotice}</InlineNotice>
        </section>

        <section className="info-card">
          <div className="info-card__icon"><ShieldCheck size={20} /></div>
          <p className="eyebrow">{accessCopy.securityEyebrow}</p>
          <h2>{accessCopy.securityTitle}</h2>
          <p>{accessCopy.securityDescription}</p>
          <div className="info-card__rule" />
          <div className="info-card__list">
            <span><Check size={15} /> {accessCopy.adminSession}</span>
            <span><Check size={15} /> {accessCopy.sameOrigin}</span>
            <span><Check size={15} /> {accessCopy.memoryCache}</span>
          </div>
        </section>
      </div>

      {showRotateDialog ? (
        <ConfirmDialog
          title={accessCopy.confirmTitle}
          description={accessCopy.confirmDescription}
          confirmLabel={accessCopy.confirmAction}
          tone="primary"
          loading={isRotating}
          onCancel={() => setShowRotateDialog(false)}
          onConfirm={handleRotateConfirm}
        />
      ) : null}
    </div>
  );
}

function maskToken(token: string) {
  if (token.length <= 8) return '••••••••';
  return `${token.slice(0, 4)}${'•'.repeat(Math.min(token.length - 8, 24))}${token.slice(-4)}`;
}
