import { uiCopy } from '../../components/ui-copy';
import { useEffect, useState, type FormEvent } from 'react';
import { useMutation } from '@tanstack/react-query';
import { ArrowRight, LockKeyhole, Radio, ShieldCheck } from 'lucide-react';
import { authApi } from '../../api/auth';
import { ApiRequestError } from '../../api/errors';
import { loginCopy } from './login-copy';
import { useToast } from '../../components/toast';
import { BrandMark, Button, InlineNotice, SignalRail } from '../../components/ui';

export function LoginPage({
  initialError,
  onAuthenticated,
  onRetry,
}: {
  initialError?: string;
  onAuthenticated: () => void;
  onRetry: () => void;
}) {
  const [username, setUsername] = useState('');
  const [password, setPassword] = useState('');
  const [error, setError] = useState(initialError ?? '');
  const toast = useToast();
  useEffect(() => {
    setError(initialError ?? '');
  }, [initialError]);
  const loginMutation = useMutation({
    mutationFn: () => authApi.login(username.trim(), password),
    onSuccess: () => {
      setPassword('');
      toast.push(loginCopy.loginSuccess, 'success');
      onAuthenticated();
    },
    onError: (mutationError) => {
      if (mutationError instanceof ApiRequestError && mutationError.status === 401) {
        setError(loginCopy.invalidCredentials);
      } else if (mutationError instanceof ApiRequestError) {
        setError(mutationError.message);
      } else {
        setError(loginCopy.loginFailed);
      }
    },
  });

  const handleSubmit = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    setError('');
    loginMutation.mutate();
  };

  return (
    <main className="login-page">
      <section className="login-visual">
        <div className="login-visual__brand"><BrandMark /><span>{uiCopy.consoleBrand}</span></div>
        <div className="login-visual__copy">
          <p className="eyebrow">{loginCopy.eyebrow}</p>
          <h1>{loginCopy.heroLead}<br /><em>{loginCopy.heroEmphasis}</em>{loginCopy.heroTail}</h1>
          <p>{loginCopy.description}</p>
        </div>
        <SignalRail
          nodes={[
            { label: loginCopy.registered, value: 0 },
            { label: loginCopy.onlinePeers, value: 0 },
            { label: loginCopy.sessions, value: 0 },
          ]}
        />
        <div className="login-visual__footer">
          <span><ShieldCheck size={15} /> {loginCopy.httpOnlySession}</span>
          <span><Radio size={15} /> {loginCopy.adminApi}</span>
        </div>
      </section>

      <section className="login-panel">
        <div className="login-card">
          <div className="login-card__heading">
            <span className="login-card__icon"><LockKeyhole size={19} /></span>
            <div>
              <p className="eyebrow">{loginCopy.adminAccess}</p>
              <h2>{loginCopy.heading}</h2>
            </div>
          </div>
          {error ? (
            <div className="login-card__notice">
              <InlineNotice tone="danger">{error}</InlineNotice>
              {initialError ? <button type="button" className="text-button" onClick={onRetry}>{loginCopy.retry}</button> : null}
            </div>
          ) : null}
          <form className="login-form" onSubmit={handleSubmit}>
            <label>
              <span>{loginCopy.username}</span>
              <input
                value={username}
                onChange={(event) => setUsername(event.target.value)}
                autoComplete="username"
                required
                placeholder={loginCopy.usernamePlaceholder}
              />
            </label>
            <label>
              <span>{loginCopy.password}</span>
              <input
                value={password}
                onChange={(event) => setPassword(event.target.value)}
                autoComplete="current-password"
                required
                type="password"
                placeholder={loginCopy.passwordPlaceholder}
              />
            </label>
            <Button type="submit" loading={loginMutation.isPending} disabled={!username.trim() || !password}>
              {loginCopy.submit}
              <ArrowRight size={16} aria-hidden="true" />
            </Button>
          </form>
          <p className="login-card__hint">{loginCopy.sessionHint}</p>
        </div>
      </section>
    </main>
  );
}
