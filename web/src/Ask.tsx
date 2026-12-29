import { ArrowUp, Mic, UserRound } from 'lucide-react';
import { useEffect, useRef, type PointerEvent } from 'react';
import { Chip, Progress, type View } from './ui';

/** The fixed bar under the result: who it is for, suggestions, text and voice. */
export function AskBar({ s }: View) {
  const { tr, phase } = s;
  const busy = phase !== 'idle';
  const packs = s.rows('packs');
  const suggestions = ((s.result?.suggestions as string[]) ?? []).slice(0, 4);
  const name = (key: string) =>
    `${tr(`s_${key}`)}${key === 'sugar_pack' && packs.length === 1 ? ` (${packs[0].quantity} ${packs[0].unit})` : ''}`;
  const status = {
    listening: tr('releaseToSend'),
    hearing: tr('hearing'),
    answering: tr('answering'),
    idle: s.askProblem && tr(s.askProblem),
  }[phase];
  const send = () => {
    if (!s.draft.trim() || busy) return;
    const text = s.draft;
    s.stopAudio();
    s.show({ draft: '' });
    (document.activeElement as HTMLElement | null)?.blur();
    void s.ask(text);
  };
  return (
    <footer className="ask">
      <div className="ask-inner">
        {status && (
          <div className="ask-status" role="status">
            {(phase === 'hearing' || phase === 'answering') && <Progress />}
            <span>{status}</span>
            {busy ? (
              <button className="link" onClick={() => s.stopWaiting()}>{tr('cancel')}</button>
            ) : (
              s.canRetry && <button className="link" onClick={() => s.retry()}>{tr('tryAgain')}</button>
            )}
          </div>
        )}
        {!busy && (
          <div className="chips scroll">
            <Chip onClick={() => { s.stopAudio(); s.openSheet({ kind: 'people', choosing: true }); }}>
              <UserRound size={17} aria-hidden />
              {s.person ? `${tr('forPerson')}: ${s.person.name}` : tr('who')}
            </Chip>
            {suggestions.map((key) => <Chip key={key} onClick={() => void s.suggest(key, name(key))}>{name(key)}</Chip>)}
          </div>
        )}
        <div className="ask-row">
          {phase === 'listening' ? (
            <div className="meter">
              <span>{tr('listening')} {s.left} {tr('secondsLeft')}</span>
              <Wave level={s.level} />
            </div>
          ) : (
            s.offers('questionLocales') && (
              <form className="question" onSubmit={(event) => { event.preventDefault(); send(); }}>
                <input
                  id="question"
                  value={s.draft}
                  onChange={(event) => s.show({ draft: event.target.value })}
                  placeholder={tr('askHint')}
                  aria-label={tr('askHint')}
                  maxLength={300}
                  autoComplete="off"
                  enterKeyHint="send"
                />
                <button aria-label={tr('askSend')} title={tr('askSend')} disabled={busy || !s.draft.trim()}><ArrowUp size={21} /></button>
              </form>
            )
          )}
          {s.offers('voiceLocales') && <MicButton s={s} />}
        </div>
      </div>
    </footer>
  );
}

const shape = [0.35, 0.6, 0.9, 0.55, 1, 0.7, 0.45, 0.8, 0.5];

const Wave = ({ level }: { level: number }) => (
  <div className="wave" aria-hidden>
    {Array.from({ length: 27 }, (_, i) => <i key={i} style={{ height: 4 + 18 * level * shape[i % shape.length] }} />)}
  </div>
);

/** Held while speaking. With a keyboard or a screen reader, one press starts and another sends. */
function MicButton({ s }: View) {
  const from = useRef<{ x: number; y: number } | null>(null);
  const listening = s.phase === 'listening';
  const waiting = s.phase === 'hearing' || s.phase === 'answering';
  useEffect(() => () => {
    if (from.current) s.stopWaiting();
  }, [s]);
  const press = (event: PointerEvent<HTMLButtonElement>) => {
    if (s.phase !== 'idle' || event.button) return;
    event.currentTarget.setPointerCapture(event.pointerId);
    from.current = { x: event.clientX, y: event.clientY };
    void s.listenToQuestion();
  };
  const move = (event: PointerEvent) => {
    const at = from.current;
    if (!at || Math.hypot(event.clientX - at.x, event.clientY - at.y) < 90) return;
    from.current = null;
    s.stopWaiting();
  };
  const release = () => {
    if (!from.current) return;
    from.current = null;
    void s.finishQuestion();
  };
  return (
    <button
      className={listening ? 'mic on' : 'mic'}
      disabled={waiting}
      aria-label={s.tr('mic')}
      title={s.tr('mic')}
      onPointerDown={press}
      onPointerMove={move}
      onPointerUp={release}
      onPointerCancel={() => {
        from.current = null;
        s.stopWaiting();
      }}
      onContextMenu={(event) => event.preventDefault()}
      onClick={(event) => {
        if (event.detail) return; // a pointer was handled above
        void (listening ? s.finishQuestion() : s.listenToQuestion());
      }}
    >
      <Mic size={25} aria-hidden />
    </button>
  );
}
