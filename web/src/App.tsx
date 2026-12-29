import { BookOpen, ChevronDown, Eye, EyeOff, Lock, ScanLine, WifiOff } from 'lucide-react';
import { useEffect, useState, useSyncExternalStore } from 'react';
import { AskBar } from './Ask';
import { feel } from './feel';
import { Results } from './Results';
import type { Session } from './session';
import { Sheets } from './Sheets';
import { Stage } from './Stage';
import { Help, Tour } from './Tour';
import { Notice, Panel, Waking, type View } from './ui';
import { languages, letters } from './words';

export function App({ s }: View) {
  useSyncExternalStore(s.subscribe, s.current);
  useBackButton(s);
  useEffect(() => {
    document.documentElement.lang = s.locale;
  }, [s.locale]);
  return (
    <>
      {s.touring ? <Tour s={s} /> : s.helping ? <Help s={s} /> : <Main s={s} />}
      <Sheets s={s} />
    </>
  );
}

/** The browser's back button goes one step back, and leaves only from the start. */
function useBackButton(s: Session) {
  const deep = s.deep;
  useEffect(() => {
    if (deep && !history.state?.step) history.pushState({ step: true }, '');
  }, [deep]);
  useEffect(() => {
    const step = () => {
      s.back();
      if (s.deep) history.pushState({ step: true }, '');
    };
    addEventListener('popstate', step);
    return () => removeEventListener('popstate', step);
  }, [s]);
}

function Main({ s }: View) {
  const outside = s.offline || !s.ready;
  const staged = !outside && (s.atCamera || !!s.crop || s.beingRead);
  return (
    <div className={staged ? 'app staged' : 'app'}>
      <Header s={s} />
      {outside ? <Connection s={s} /> : staged ? <Stage s={s} /> : <Results s={s} />}
      {!staged && s.canAsk && <AskBar s={s} />}
    </div>
  );
}

export function Header({ s }: View) {
  const fresh = s.ready && s.config && !s.busy && !s.atCamera;
  return (
    <header className="top">
      <div className="top-row">
        <button
          className="logo"
          disabled={!s.ready || s.offline || s.busy || s.taking}
          onPointerDown={() => feel.press()}
          onClick={() => s.scanNow()}
          aria-label={s.tr(s.atCamera ? 'captureAction' : 'new')}
          title={s.tr(s.atCamera ? 'captureAction' : 'new')}
        >
          <ScanLine size={22} aria-hidden />
        </button>
        <button
          className="brand"
          disabled={s.busy}
          onClick={() => (fresh ? void s.reset() : location.assign('/'))}
          title={fresh ? s.tr('new') : undefined}
        >
          <span>
            <strong>Uttachathu</strong>
            {s.config?.fixture && <small>{s.tr('fixtureBadge')}</small>}
          </span>
        </button>
        <button className="help-button" onClick={() => s.openHelp()} aria-label={s.tr('help')} disabled={s.busy}>
          <BookOpen size={20} aria-hidden />
          <span>{s.tr('help')}</span>
        </button>
        <LanguageButton s={s} />
      </div>
      <div className="crimp" aria-hidden />
    </header>
  );
}

export function LanguageButton({ s }: View) {
  return (
    <button
      className="language"
      disabled={s.busy}
      onClick={() => s.openSheet({ kind: 'language' })}
      aria-label={`${s.tr('language')}, ${languages[s.locale]}`}
    >
      <span className="letter on" aria-hidden>{letters[s.locale]}</span>
      <span>{languages[s.locale]}</span>
      <ChevronDown size={16} aria-hidden />
    </button>
  );
}

/** Shown until the server accepts this browser. */
function Connection({ s }: View) {
  const [code, setCode] = useState('');
  const [shown, setShown] = useState(false);
  if (!s.problem) {
    return (
      <main className="page narrow waiting" aria-busy={!s.config}>
        <div className={s.config ? 'mark' : 'mark turning'}><ScanLine size={34} aria-hidden /></div>
        {s.starting && <Waking text={s.tr('starting')} />}
      </main>
    );
  }
  const needsCode = s.problem === 'access_required';
  return (
    <main className="page narrow">
      <Panel icon={needsCode ? Lock : WifiOff} title={s.tr(needsCode ? 'access' : 'connect')}>
        {s.starting ? (
          <Waking text={s.tr('starting')} />
        ) : !needsCode || s.triedCode ? (
          <Notice kind="problem" text={s.tr(needsCode ? 'accessWrong' : 'offline')} />
        ) : (
          <p>{s.tr('accessHelp')}</p>
        )}
        <form
          onSubmit={(event) => {
            event.preventDefault();
            s.submitCode(code);
          }}
        >
          {needsCode && (
            <div className="field secret">
              <input
                type={shown ? 'text' : 'password'}
                value={code}
                onChange={(event) => setCode(event.target.value)}
                aria-label={s.tr('access')}
                autoComplete="off"
                autoCapitalize="none"
                spellCheck={false}
                autoFocus
              />
              <button type="button" onClick={() => setShown(!shown)} aria-label={s.tr(shown ? 'hideCode' : 'showCode')}>
                {shown ? <EyeOff size={20} /> : <Eye size={20} />}
              </button>
            </div>
          )}
          <button className="button wide" disabled={s.starting}>{s.tr(needsCode ? 'connect' : 'tryAgain')}</button>
        </form>
      </Panel>
    </main>
  );
}

export function Failure({ s }: View) {
  if (!s.problem) return null;
  const expired = s.problem === 'expired';
  return (
    <Notice
      kind="problem"
      text={s.tr(expired || s.problem === 'partSkipped' ? s.problem : 'error')}
      action={expired && s.tr('new')}
      onAction={() => void s.reset()}
    />
  );
}
