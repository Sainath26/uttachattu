import { Cookie, Pencil, PieChart } from 'lucide-react';
import { useEffect, useRef, useState, type KeyboardEvent, type PointerEvent } from 'react';
import type { Rec } from './api';
import { feel } from './feel';
import { portionLines, shownAmount, totalOf } from './label';
import { Chip, Panel, type View } from './ui';

/**
 * What part of a pack holds, worked out here from the whole-pack totals. It
 * states amounts only, and never whether they are a lot.
 */
export function Portion({ s, pack, totals }: View & { pack: Rec; totals: Rec[] }) {
  const size = Number(pack.quantity);
  const unit = pack.unit as string;
  const [share, setShare] = useState(0.5);
  const [pieces, setPieces] = useState<number | null>(null);
  const [counting, setCounting] = useState(false);
  const { tr } = s;
  // Every whole gram can be chosen. A sack of rice goes in tens.
  const every = pieces === null && size > 2000 ? 10 : 1;
  const whole = pieces ?? size / every;
  const steps = Math.ceil(whole);
  // The last mark is the whole pack, also for one of 52.5 g.
  const choose = (step: number) => setShare(Math.min(1, Math.max(0, step / whole)));
  const describe = (step: number) =>
    pieces === null ? `${shownAmount(size * Math.min(1, step / whole))} ${unit}` : `${step} ${tr('pieces')}`;
  const count = (text: string) => {
    const number = Number.parseInt(text, 10);
    const next = number >= 1 && number <= 200 ? number : null;
    const marks = next ?? size / (size > 2000 ? 10 : 1);
    setPieces(next);
    setShare(Math.min(1, Math.max(1, Math.round(share * marks)) / marks));
  };
  return (
    <Panel icon={PieChart} title={tr('howMuch')}>
      <BigNumber
        label={tr('howMuch')}
        text={pieces === null ? shownAmount(size * share) : String(Math.round(share * whole))}
        unit={pieces === null ? unit : tr('pieces')}
        rest={pieces === null ? `/ ${shownAmount(size)} ${unit}` : `/ ${pieces} · ${shownAmount(size * share)} ${unit}`}
        onTyped={(number) => choose(number / every)}
      />
      <Ruler key={steps} label={tr('howMuch')} value={share * whole} steps={steps} every={every} describe={describe} onChange={choose} />
      {pieces === null && (
        <div className="chips middle">
          {([['quarter_pack', 0.25], ['half_pack', 0.5], ['whole', 1]] as const).map(([key, part]) => (
            <Chip key={key} selected={Math.abs(share - part) < 0.001} onClick={() => { feel.choice(); setShare(part); }}>
              {tr(key)}
            </Chip>
          ))}
        </div>
      )}
      <dl className="amounts" aria-live="polite">
        {portionLines(totals).map((line) => (
          <div key={line.nutrientId}>
            <dt>{tr(line.nutrientId)}</dt>
            <dd>{shownAmount(totalOf(line) * share, line.comparison)} {line.unit}</dd>
          </div>
        ))}
      </dl>
      <p className="small">{tr('calculated')}</p>
      {counting ? (
        <label className="field">
          <span>{tr('piecesInPack')}</span>
          <input inputMode="numeric" maxLength={3} autoFocus onChange={(event) => count(event.target.value)} />
          <small>{tr('piecesHelp')}</small>
        </label>
      ) : (
        <button className="link" onClick={() => setCounting(true)}><Cookie size={19} aria-hidden />{tr('countPieces')}</button>
      )}
    </Panel>
  );
}

/** The chosen number, large. It can also be typed. */
function BigNumber(props: { label: string; text: string; unit: string; rest: string; onTyped: (value: number) => void }) {
  const [typed, setTyped] = useState<string | null>(null);
  const field = useRef<HTMLInputElement>(null);
  const text = typed ?? props.text;
  return (
    <div className="number">
      <div>
        <input
          ref={field}
          value={text}
          aria-label={`${props.label} (${props.unit})`}
          inputMode="numeric"
          maxLength={6}
          style={{ width: `${Math.max(1, text.replace('.', '').length) * 0.5 + (text.includes('.') ? 0.3 : 0.08)}em` }}
          onFocus={(event) => event.target.select()}
          onChange={(event) => {
            const digits = event.target.value.replace(/\D/g, '');
            setTyped(digits);
            if (digits) props.onTyped(Number(digits));
          }}
          onBlur={() => setTyped(null)}
          onKeyDown={(event) => event.key === 'Enter' && field.current?.blur()}
        />
        <span>{props.unit}</span>
        {typed === null && <Pencil size={18} aria-hidden onClick={() => field.current?.focus()} />}
      </div>
      <p>{props.rest}</p>
    </div>
  );
}

/**
 * A ruler dragged under a fixed pointer. Every mark is one step, and it comes
 * to rest on a mark. A place set by the buttons may lie between two marks.
 */
function Ruler(props: {
  label: string;
  value: number;
  steps: number;
  every: number;
  describe: (step: number) => string;
  onChange: (step: number) => void;
}) {
  const { value, steps, every, onChange } = props;
  const gap = steps <= 30 ? 26 : 12;
  const major = steps <= 30 ? 5 : 10;
  const box = useRef<HTMLDivElement>(null);
  const last = useRef(Math.round(value));
  const target = useRef<number | null>(null); // where the page itself is moving the ruler
  const held = useRef(false);
  const settle = useRef(0);
  const drag = useRef<{ x: number; from: number } | null>(null);
  const first = useRef(true);

  useEffect(() => {
    const at = box.current!;
    if (!first.current && Math.abs(value - last.current) < 1e-9) return; // the ruler itself moved
    last.current = Math.round(value);
    target.current = value * gap;
    const calm = first.current || matchMedia('(prefers-reduced-motion: reduce)').matches;
    at.scrollTo({ left: value * gap, behavior: calm ? 'auto' : 'smooth' });
    first.current = false;
  }, [value, gap]);

  useEffect(() => () => clearTimeout(settle.current), []);

  const rest = () => {
    clearTimeout(settle.current);
    settle.current = window.setTimeout(() => {
      const at = box.current;
      if (!at || held.current) return;
      if (target.current !== null) {
        target.current = null;
        return;
      }
      const mark = Math.round(at.scrollLeft / gap) * gap;
      if (Math.abs(mark - at.scrollLeft) > 0.6) at.scrollTo({ left: mark, behavior: 'smooth' });
    }, 130);
  };

  const moved = () => {
    rest();
    if (target.current !== null) return;
    const step = Math.min(steps, Math.max(0, Math.round(box.current!.scrollLeft / gap)));
    if (step === last.current) return;
    // Fast drags pass several marks at once. The firmest of them is felt.
    const low = step < last.current ? step : last.current + 1;
    const high = step < last.current ? last.current - 1 : step;
    if ([0, steps, steps / 2].some((mark) => Number.isInteger(mark) && mark >= low && mark <= high)) feel.notchEnd();
    else if (Math.floor(high / major) * major >= low) feel.notchMajor();
    else feel.notch();
    last.current = step;
    onChange(step);
  };

  const take = () => {
    held.current = true;
    target.current = null;
  };
  const leave = () => {
    held.current = false;
    drag.current = null;
    rest();
  };
  const grab = (event: PointerEvent<HTMLDivElement>) => {
    take();
    if (event.pointerType !== 'mouse') return; // a finger scrolls by itself
    drag.current = { x: event.clientX, from: box.current!.scrollLeft };
    event.currentTarget.setPointerCapture(event.pointerId);
  };
  const pull = (event: PointerEvent) => {
    if (drag.current) box.current!.scrollLeft = drag.current.from + drag.current.x - event.clientX;
  };
  const key = (event: KeyboardEvent) => {
    const here = Math.round(value);
    const to: Record<string, number> = {
      ArrowRight: here + 1, ArrowUp: here + 1, ArrowLeft: here - 1, ArrowDown: here - 1,
      PageUp: here + major, PageDown: here - major, Home: 0, End: steps,
    };
    if (!(event.key in to)) return;
    event.preventDefault();
    feel.notch();
    onChange(Math.min(steps, Math.max(0, to[event.key])));
  };

  const here = Math.round(value);
  return (
    <div className="ruler" style={{ ['--gap' as string]: `${gap}px`, ['--major' as string]: `${gap * major}px` }}>
      <div
        ref={box}
        className="ruler-box"
        role="slider"
        tabIndex={0}
        aria-label={props.label}
        aria-valuemin={0}
        aria-valuemax={steps}
        aria-valuenow={here}
        aria-valuetext={props.describe(here)}
        onScroll={moved}
        onWheel={() => (target.current = null)}
        onPointerDown={grab}
        onPointerMove={pull}
        onPointerUp={leave}
        onPointerCancel={leave}
        onTouchStart={take}
        onTouchEnd={leave}
        onKeyDown={key}
      >
        <div className="marks" style={{ width: steps * gap + 3 }}>
          {Array.from({ length: Math.floor(steps / major) + 1 }, (_, i) => (
            <span key={i} style={{ left: i * major * gap }}>{i * major * every}</span>
          ))}
        </div>
      </div>
      <i aria-hidden />
    </div>
  );
}
