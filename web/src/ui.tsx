import { CircleAlert, CircleHelp, Hourglass, Info, LoaderCircle, Square, Volume2, type LucideIcon } from 'lucide-react';
import type { ReactNode } from 'react';
import type { Rec } from './api';
import type { Session } from './session';

export interface View {
  s: Session;
}

export function Panel(props: {
  icon?: LucideIcon;
  title?: string;
  end?: ReactNode;
  highlight?: boolean;
  children: ReactNode;
}) {
  return (
    <section className={props.highlight ? 'panel highlight' : 'panel'}>
      {props.title && <PanelTitle icon={props.icon} title={props.title} end={props.end} />}
      {props.children}
    </section>
  );
}

export function PanelTitle({ icon: Icon, title, end }: { icon?: LucideIcon; title: string; end?: ReactNode }) {
  return (
    <div className="panel-title">
      {Icon && <Icon size={20} aria-hidden />}
      <h2>{title}</h2>
      {end}
    </div>
  );
}

const symbols = { info: Info, unclear: CircleHelp, problem: CircleAlert };

/** A short message with an icon, so that it does not rely on colour alone. */
export function Notice(props: {
  kind?: keyof typeof symbols;
  icon?: LucideIcon;
  text: string;
  action?: string | false | null;
  onAction?: () => void;
  disabled?: boolean;
}) {
  const kind = props.kind ?? 'info';
  const Icon = props.icon ?? symbols[kind];
  return (
    <div className={`notice ${kind}`} role={kind === 'problem' ? 'alert' : undefined}>
      <Icon size={22} aria-hidden />
      <p>{props.text}</p>
      {props.action && (
        <button className="button" onClick={props.onAction} disabled={props.disabled}>
          {props.action}
        </button>
      )}
    </div>
  );
}

export const Spinner = ({ size = 20 }: { size?: number }) => (
  <LoaderCircle className="spin" size={size} aria-hidden />
);

/** While the server wakes. The bar takes a minute to fill, which is about how long that takes. */
export const Waking = ({ text }: { text: string }) => (
  <div className="waking" role="status">
    <Notice icon={Hourglass} text={text} />
    <div className="progress minute" aria-hidden />
  </div>
);

export const Progress = () => <div className="progress" aria-hidden />;

export function Chip(props: { selected?: boolean; onClick: () => void; disabled?: boolean; children: ReactNode }) {
  return (
    <button
      className="chip"
      aria-pressed={props.selected}
      onClick={props.onClick}
      disabled={props.disabled}
    >
      {props.children}
    </button>
  );
}

/** Starts or stops reading aloud, with a spinner while the audio loads. */
export function ListenButton({ s, id, part, wide }: View & { id: string; part: Rec; wide?: boolean }) {
  const playing = s.playing === id;
  const loading = s.loading === id;
  const label = s.tr(playing ? 'stop' : 'listen');
  return (
    <button
      className={wide ? 'button outline' : `round ${playing ? 'on' : ''}`}
      onClick={() => void s.listen(id, part)}
      disabled={loading}
      aria-label={wide ? undefined : label}
      title={label}
    >
      {loading ? <Spinner /> : playing ? <Square size={18} fill="currentColor" /> : <Volume2 size={21} />}
      {wide && label}
    </button>
  );
}
