import {
  Bell, BookOpenText, CalendarDays, Calculator, ChevronRight, Factory, FileText, GitCompareArrows, Globe, ImagePlus,
  Images, Info, List, Megaphone, Package, Pencil, ScanLine, ScanSearch, Share2, ShoppingBag, Square, SquareDot,
  Table2, User, Volume2, type LucideIcon,
} from 'lucide-react';
import { Fragment, useEffect, useRef } from 'react';
import { Failure } from './App';
import type { Rec } from './api';
import { feel } from './feel';
import { allergensSeen, isPart, isSugar, mainRows, portionLines, printedAmount } from './label';
import { Portion } from './Portion';
import { localDay, openDays } from './remind';
import type { Exchange } from './session';
import { Chip, ListenButton, Notice, Panel, PanelTitle, Progress, Spinner, type View } from './ui';

const icons: Record<string, LucideIcon> = {
  declaration: Megaphone,
  details: Package,
  date: CalendarDays,
  diet: SquareDot,
  maker: Factory,
};

export function Results({ s }: View) {
  const all = s.rows('localizedSections');
  const kinds = (...names: string[]) => all.filter((row) => names.includes(row.kind));
  const allergens = kinds('declaration');
  const glance = all.filter((row) => ['date', 'diet'].includes(row.id));
  const rest = all.filter((row) => !['declaration', 'date', 'diet', 'who', 'maker'].includes(row.kind));
  const maker = kinds('maker');
  const missing = all.filter((row) => ['date_missing', 'diet_missing'].includes(row.id));
  const settled = s.settled;
  const packs = s.rows('packs');
  const conflicts = (s.result?.conflicts ?? []) as Rec[][];
  // Nothing but plain wording, as on many rice bags, or nothing at all.
  const nothing = s.result?.state === 'failed' || all.some((row) => row.kind === 'details');
  const hard = s.rows('issues').every((issue) => issue.code === 'hard_to_read');
  return (
    <main className="page results">
      <div className="column">
        <Failure s={s} />
        {s.busy && (
          <Panel>
            <p role="status">{s.tr(s.result?.state === 'translating' ? 'translating' : 'reading')}</p>
            <Progress />
          </Panel>
        )}
        {settled && !s.busy && all.length > 0 && <QuickActions s={s} />}
        <PackSummary s={s} />
        {settled && !packs.length && !conflicts.length && s.rows('nutrients').some(isSugar) && (
          <Notice icon={ShoppingBag} text={s.tr('packMissing')} action={s.canAdd && s.tr('add')} onAction={() => s.addSide()} disabled={s.busy} />
        )}
        {settled && !allergens.length && <Notice kind="unclear" text={s.tr('unknown')} />}
        {settled && nothing ? (
          <Notice
            kind="unclear"
            text={s.tr('nothingFound')}
            action={s.result?.state !== 'failed' && s.canAdd && s.tr('add')}
            onAction={() => s.addSide()}
            disabled={s.busy}
          />
        ) : (
          s.rows('issues').length > 0 && <Notice kind="unclear" text={s.tr(hard ? 'hardPhoto' : 'partial')} />
        )}
        {/* Allergens come first, because missing them matters most. */}
        {allergens.map((row) => <Section key={row.id} s={s} row={row} />)}
        <FamilyCheck s={s} />
        {glance.length > 0 && <ShortFacts s={s} rows={glance} />}
        {packs.length === 1 && portionLines(s.rows('packTotals')).length > 0 && (
          <Portion key={`${packs[0].quantity}${packs[0].unit}`} s={s} pack={packs[0]} totals={s.rows('packTotals')} />
        )}
      </div>
      <div className="column">
        {rest.map((row) => <Section key={row.id} s={s} row={row} />)}
        <Nutrition s={s} />
        {conflicts.map((group, i) => (
          <Panel key={i} icon={GitCompareArrows} title={s.tr('conflict')}>
            <div className="stack">
              {group.map((fact) => (
                <button key={fact.id} className="button outline" disabled={s.busy} onClick={() => void s.change({ evidenceId: fact.id })}>
                  {fact.original}
                </button>
              ))}
            </div>
          </Panel>
        ))}
        {kinds('who').map((row) => <Who key={row.id} s={s} row={row} />)}
        {maker.length > 0 && <ShortFacts s={s} rows={maker} />}
        {settled && missing.map((row) => (
          <Notice key={row.id} icon={row.id === 'date_missing' ? CalendarDays : SquareDot} text={row.text} />
        ))}
        <details className="panel original">
          <summary><ScanSearch size={20} aria-hidden />{s.tr('original')}</summary>
          <div className="photos">
            {Object.values(s.photos).map((url) => <img key={url} src={url} alt="" />)}
          </div>
          {s.rows('facts').map((fact) => <p key={fact.id} lang="en">{fact.original}</p>)}
        </details>
        <div className="stack">
          {s.canAdd ? (
            <button className="button" disabled={s.busy} onClick={() => s.addSide()}>
              <ImagePlus size={20} aria-hidden />{s.tr('add')}
            </button>
          ) : (
            <Notice icon={Images} text={s.tr('photoLimit')} />
          )}
          <button className="button outline" onClick={() => void s.reset()}>
            <ScanLine size={20} aria-hidden />{s.tr('new')}
          </button>
        </div>
      </div>
      <Conversation s={s} />
    </main>
  );
}

function QuickActions({ s }: View) {
  const loading = s.loading === 'all';
  const playing = s.playing === 'all';
  return (
    <div className="quick">
      {s.offers('speechLocales') && (
        <button className="button" onClick={() => void s.readAll()}>
          {loading ? <Spinner /> : playing ? <Square size={18} fill="currentColor" aria-hidden /> : <Volume2 size={21} aria-hidden />}
          {s.tr(loading || playing ? 'stop' : 'readAll')}
        </button>
      )}
      <button className="button outline" onClick={() => { s.stopAudio(); s.openSheet({ kind: 'share' }); }}>
        <Share2 size={19} aria-hidden />{s.tr('share')}
      </button>
    </div>
  );
}

/** Sugar in the whole pack. Added sugars are part of the total, so the two are never summed. */
function PackSummary({ s }: View) {
  const sugars = s.rows('packTotals').filter(isSugar);
  const total = sugars.find((line) => line.nutrientId === 'totalSugars');
  const added = sugars.find((line) => line.nutrientId === 'addedSugars');
  const main = total ?? added;
  if (!main) return null;
  const fact = s.rows('nutrients').find((row) => row.id === main.id);
  const size = `${main.quantity} ${main.quantityUnit}`;
  return (
    <Panel>
      {s.rows('packs').some((pack) => pack.inferred) && <Notice kind="unclear" text={s.tr('packGuessed')} />}
      <h2 className="plain">{s.tr(main.nutrientId)}</h2>
      <div className="big-row">
        <strong className={s.busy ? 'big' : 'big landed'}>{main.displayAmount} {main.unit}</strong>
        <span className="soft">{s.tr('thisPack')} · {size}</span>
      </div>
      {total && added && <p className="of-which">{s.tr('ofWhichAdded')}: {added.displayAmount} {added.unit}</p>}
      {fact && (
        <p className="small">
          {s.tr('calculated')}: {fact.amount} {fact.unit} × {size} ÷ {fact.basisQuantity} {fact.basisUnit}
        </p>
      )}
    </Panel>
  );
}

const Listen = ({ s, row }: View & { row: Rec }) =>
  row.playback === true ? <ListenButton s={s} id={row.id} part={{ sectionId: row.id }} /> : null;

const KeptInEnglish = ({ s, row }: View & { row: Rec }) =>
  row.untranslated?.length ? <p className="small">{s.tr('englishKept')}</p> : null;

function Section({ s, row }: View & { row: Rec }) {
  const explained =
    row.kind === 'ingredients'
      ? s.rows('ingredientItems').filter((item) => item.explained === true && item.factId === row.id)
      : [];
  return (
    <Panel
      highlight={row.kind === 'declaration'}
      icon={icons[row.kind] ?? List}
      title={s.tr(row.kind)}
      end={<Listen s={s} row={row} />}
    >
      <p className={row.kind === 'declaration' ? 'stated' : 'long'} lang={row.locale}>{row.text}</p>
      <KeptInEnglish s={s} row={row} />
      {explained.length > 0 && (
        <>
          <p className="small above">{s.tr('tapIngredient')}</p>
          <div className="chips">
            {explained.map((item) => (
              <Chip key={item.id} disabled={s.busy} onClick={() => void s.explain(item)}>
                <Info size={17} aria-hidden />{item.translation ?? item.text}
              </Chip>
            ))}
          </div>
        </>
      )}
    </Panel>
  );
}

/** One-line facts, such as the date and the vegetarian mark, on one card. */
function ShortFacts({ s, rows }: View & { rows: Rec[] }) {
  return (
    <Panel>
      {rows.map((row, i) => {
        const until = localDay(row.until);
        return (
          <Fragment key={row.id}>
            {i > 0 && <hr />}
            <PanelTitle icon={icons[row.kind] ?? List} title={s.tr(row.kind)} end={<Listen s={s} row={row} />} />
            <p className="long">{row.text}</p>
            <KeptInEnglish s={s} row={row} />
            {until && openDays(until).length > 0 && (
              <button className="link" onClick={() => s.openSheet({ kind: 'remind', until })}>
                <Bell size={19} aria-hidden />{s.tr('remind')}
              </button>
            )}
          </Fragment>
        );
      })}
    </Panel>
  );
}

/**
 * Allergens saved for the family, looked up in this browser. Nothing about
 * them is sent. It says only what was or was not seen, because a label that
 * does not name an allergen does not make the food free of it.
 */
function FamilyCheck({ s }: View) {
  const cared = s.people.filter((person) => person.allergens.length);
  if (!cared.length || !s.settled || s.result?.state === 'failed') return null;
  const seen = new Set<string>(
    [...s.rows('declarations'), ...s.rows('ingredientItems')].flatMap((row) => (row.allergens as string[]) ?? []),
  );
  return (
    <div className="family">
      {cared.map((person) => {
        const found = allergensSeen(person.allergens, seen);
        const names = (found.length ? found : person.allergens).map(s.tr).join(', ');
        return (
          <p key={person.id} className={found.length ? 'seen' : ''}>
            <User size={21} aria-hidden />
            <span>
              {s.tr(found.length ? 'familySeen' : 'familyUnseen').replace('{name}', () => person.name).replace('{x}', () => names)}
            </span>
          </p>
        );
      })}
    </div>
  );
}

function Nutrition({ s }: View) {
  const facts = mainRows(s.rows('nutrients'));
  if (!facts.length) return null;
  const totals = s.rows('derived');
  const { tr } = s;
  const lines = facts.map((fact) => ({ fact, total: s.printed ? undefined : totals.find((line) => line.id === fact.id) }));
  /** What an amount refers to, such as "As printed · 100 ml". */
  const basis = (fact: Rec, total?: Rec) =>
    [
      tr(total ? 'calculated' : 'printed'), '·', !total && fact.basisKind === 'serve' && tr('serving'),
      total?.quantity ?? fact.basisQuantity, total?.quantityUnit ?? fact.basisUnit,
    ].filter(Boolean).join(' ');
  const amounts = new Set(lines.map((line) => basis(line.fact, line.total)));
  // The amount is printed once when every row shares it.
  const shared = amounts.size === 1 ? [...amounts][0] : null;
  const chosen = !s.printed && totals.length ? { quantity: totals[0].quantity, unit: totals[0].quantityUnit } : {};
  return (
    <Panel
      icon={Table2}
      title={tr('nutrition')}
      end={s.offers('speechLocales') && <ListenButton s={s} id="nutrition" part={{ sectionId: 'nutrition', ...chosen }} />}
    >
      <div className="chips">
        <Chip selected={s.printed} disabled={s.busy} onClick={() => { feel.choice(); s.stopAudio(); s.show({ printed: true }); }}>
          {tr('printed')}
        </Chip>
        {s.rows('packs').map((pack) => (
          <Chip
            key={pack.id}
            disabled={s.busy}
            selected={!s.printed && totals.some((line) => line.quantity === pack.quantity && line.quantityUnit === pack.unit)}
            onClick={() => void s.showWholePack(pack)}
          >
            {tr('whole')} · {pack.quantity} {pack.unit}
          </Chip>
        ))}
      </div>
      {/* Ruled like the table on a pack. */}
      <table>
        {shared && <caption>{shared}</caption>}
        <tbody>
          {lines.map(({ fact, total }, i) => (
            <tr key={fact.id} className={isPart(facts, i) ? 'part' : ''}>
              <th scope="row">
                {tr(fact.nutrientId)}
                {!shared && <small>{basis(fact, total)}</small>}
              </th>
              <td>{total?.displayAmount ?? printedAmount(fact)} {fact.unit}</td>
            </tr>
          ))}
        </tbody>
      </table>
    </Panel>
  );
}

/**
 * What WHO publishes about the ingredients, in three groups of our own. The
 * colours only tell the groups apart, so none is red or green.
 */
function Who({ s, row }: View & { row: Rec }) {
  return (
    <Panel icon={Globe} title={s.tr('whoSays')} end={<Listen s={s} row={row} />}>
      <p className="small">{row.about}</p>
      {((row.groups ?? []) as Rec[]).map((group) => (
        <div key={group.group} className={`who ${group.group}`}>
          <h3><b>{group.group}</b>{group.title}</h3>
          {(group.rows as Rec[]).map((item, i) => (
            <div key={i} className="who-row">
              <strong>{item.name}</strong>
              {item.note && <span>{item.note}</span>}
              <small>{item.title}</small>
            </div>
          ))}
        </div>
      ))}
      {row.rest && <p className="small above">{row.rest}</p>}
    </Panel>
  );
}

function Conversation({ s }: View) {
  const end = useRef<HTMLDivElement>(null);
  const count = s.exchanges.length;
  const pending = s.pending;
  useEffect(() => {
    if (!count && !pending) return;
    const calm = matchMedia('(prefers-reduced-motion: reduce)').matches;
    end.current?.scrollIntoView({ behavior: calm ? 'auto' : 'smooth', block: 'start' });
  }, [count, pending]);
  if (!count && !pending) return null;
  return (
    <div className="talk" aria-live="polite">
      {s.exchanges.map((exchange, i) => {
        const newest = i === count - 1 && !pending;
        return (
          <div key={exchange.answer.answerId} ref={newest ? end : undefined}>
            <Bubble s={s} question={exchange.question} edit={newest} />
            <Answer s={s} exchange={exchange} />
          </div>
        );
      })}
      {pending && <div ref={end}><Bubble s={s} question={pending} edit /></div>}
    </div>
  );
}

function Bubble({ s, question, edit }: View & { question: string; edit: boolean }) {
  return (
    <div className="bubble">
      {edit && (
        <button
          aria-label={s.tr('editQuestion')}
          title={s.tr('editQuestion')}
          onClick={() => {
            s.stopWaiting();
            s.show({ draft: question });
            document.getElementById('question')?.focus();
          }}
        >
          <Pencil size={19} />
        </button>
      )}
      <p>{question}</p>
    </div>
  );
}

const origins: Record<string, [LucideIcon, string]> = {
  printed: [FileText, 'fromLabel'],
  calculated: [Calculator, 'calculated'],
  reference: [BookOpenText, 'reference'],
};

function understood(tr: (key: string) => string, plan: Rec): string {
  const nutrients: Record<string, string> = { total_sugars: 'totalSugars', added_sugars: 'addedSugars' };
  const names: string[] =
    plan.topic === 'health_condition' ? plan.conditions
    : plan.topic === 'nutrient_amount' ? plan.nutrients.map((id: string) => nutrients[id] ?? id)
    : plan.topic === 'allergen' ? [plan.target.startsWith('a_') ? plan.target : 't_allergen']
    : [`t_${plan.topic}`];
  const { portion } = plan;
  const kinds: Record<string, string> = {
    whole_pack: 'whole', serve: 'serving', half_pack: 'half_pack', quarter_pack: 'quarter_pack',
  };
  const kind = portion && kinds[portion.kind];
  return [...names.map(tr), ...(portion ? [`${kind ? `${tr(kind)} ` : ''}${portion.quantity} ${portion.unit}`] : [])].join(' · ');
}

function Answer({ s, exchange: { answer } }: View & { exchange: Exchange }) {
  return (
    <Panel>
      <p className="small">{s.tr('understood')}: {understood(s.tr, answer.understood)}</p>
      {(answer.sentences as Rec[]).map((sentence, i) => {
        const [Icon, origin] = origins[sentence.origin] ?? [];
        const content = (
          <span>
            <span className={i ? 'long' : 'first'}>{sentence.text}</span>
            {Icon && <small><Icon size={16} aria-hidden />{s.tr(origin)}</small>}
            {sentence.factIds.length > 0 && <b>{s.tr('showProof')}</b>}
            {sentence.draft === true && <small>{s.tr('draft')}</small>}
          </span>
        );
        return sentence.factIds.length ? (
          <button key={i} className="sentence" onClick={() => s.showProof(sentence.factIds)}>
            {content}<ChevronRight size={20} aria-hidden />
          </button>
        ) : (
          <p key={i} className="sentence">{content}</p>
        );
      })}
      {answer.references.length > 0 && (
        <div className="small sources">
          <b>{s.tr('sources')}</b>
          {(answer.references as Rec[]).map((source) => <span key={source.id ?? source.title}>{source.title}</span>)}
        </div>
      )}
      {answer.playback === true && <ListenButton s={s} id={answer.answerId} part={{ answerId: answer.answerId }} wide />}
    </Panel>
  );
}
