import {
  Camera, Check, CircleCheck, Cloud, MessageCircle, Mic, Pencil, Plus, Share2, UserRound, UsersRound, X,
} from 'lucide-react';
import { useEffect, useMemo, useRef, useState, type ReactNode } from 'react';
import { newId, type Rec } from './api';
import { cardBlocks, drawCard } from './card';
import { feel } from './feel';
import { calendarFile, download, openDays, reminderTime, shortDate } from './remind';
import { allergenCodes, conditionCodes, maxPeople, type Person } from './saved';
import type { Sheet } from './session';
import { Notice, Spinner, type View } from './ui';
import { languages, letters } from './words';

/** One sheet at a time: from the bottom on a phone, in the middle on a larger screen. */
export function Sheets({ s }: View) {
  const { sheet } = s;
  if (!sheet) return null;
  return (
    <Dialog key={sheet.kind} s={s}>
      <Content s={s} sheet={sheet} />
    </Dialog>
  );
}

function Dialog({ s, children }: View & { children: ReactNode }) {
  const box = useRef<HTMLDialogElement>(null);
  useEffect(() => {
    const dialog = box.current!;
    dialog.showModal();
    return () => dialog.close();
  }, []);
  return (
    <dialog
      ref={box}
      tabIndex={-1}
      onCancel={(event) => {
        event.preventDefault();
        s.closeSheet();
      }}
      onClick={(event) => event.target === box.current && s.closeSheet()}
    >
      <div className="sheet">
        <button className="sheet-close" onClick={() => s.closeSheet()} aria-label={s.tr('close')}><X size={22} /></button>
        {children}
      </div>
    </dialog>
  );
}

function Content({ s, sheet }: View & { sheet: Sheet }) {
  switch (sheet.kind) {
    case 'agree': return <Agree s={s} />;
    case 'language': return <Language s={s} />;
    case 'people': return <People s={s} choosing={sheet.choosing} />;
    case 'explain': return <Explain s={s} name={sheet.name} reply={sheet.reply} />;
    case 'proof': return <Proof s={s} facts={sheet.facts} />;
    case 'share': return <Share s={s} />;
    case 'remind': return <Remind s={s} until={sheet.until} />;
  }
}

function Agree({ s }: View) {
  const done = s.hasAgreed;
  const notices = s.config!;
  const lines = [
    [Camera, notices.photoNotice],
    [MessageCircle, notices.questionNotice],
    [Mic, notices.voiceNotice && `${s.tr('voiceWhy')} ${notices.voiceNotice}`],
    [Cloud, s.tr('hostNotice')],
  ] as const;
  return (
    <>
      <h2>{s.tr(done ? 'agreed' : 'agreeTitle')}</h2>
      <p>{s.tr('agreeWhy')}</p>
      <ul className="notices">
        {lines.map(([Icon, text], i) => text && <li key={i}><Icon size={22} aria-hidden />{text}</li>)}
      </ul>
      <div className="stack">
        {done ? (
          <button className="button" onClick={() => s.closeSheet()}>{s.tr('close')}</button>
        ) : (
          <>
            <button className="button" autoFocus onClick={() => s.closeSheet(true)}>{s.tr('agree')}</button>
            <button className="button outline" onClick={() => s.closeSheet()}>{s.tr('notNow')}</button>
          </>
        )}
      </div>
    </>
  );
}

function Language({ s }: View) {
  return (
    <>
      <h2>{s.tr('language')}</h2>
      <div className="stack">
        {Object.entries(languages).map(([locale, name]) => {
          const on = locale === s.locale;
          return (
            <button
              key={locale}
              className={on ? 'option on' : 'option'}
              aria-pressed={on}
              onClick={() => {
                feel.choice();
                s.closeSheet();
                void s.choose(locale);
              }}
            >
              <span className={on ? 'letter on' : 'letter'} aria-hidden>{letters[locale]}</span>
              <span lang={locale}>{name}</span>
              {on && <CircleCheck size={24} aria-hidden />}
            </button>
          );
        })}
      </div>
    </>
  );
}

function People({ s, choosing }: View & { choosing: boolean }) {
  const [editing, setEditing] = useState<Person | null>(null);
  const [deleting, setDeleting] = useState(false);
  const { tr } = s;
  const pick = (person: Person | null) => {
    if (!choosing) return;
    s.show({ person });
    s.closeSheet();
  };
  if (editing) {
    const known = s.people.some((person) => person.id === editing.id);
    const toggle = (list: 'conditions' | 'allergens', code: string) => {
      feel.choice();
      const now = editing[list];
      setEditing({ ...editing, [list]: now.includes(code) ? now.filter((c) => c !== code) : [...now, code] });
    };
    const save = () => {
      const person = { ...editing, name: editing.name.trim() };
      s.setPeople(known ? s.people.map((old) => (old.id === person.id ? person : old)) : [...s.people, person]);
      setEditing(null);
      pick(person);
    };
    return (
      <form onSubmit={(event) => { event.preventDefault(); if (editing.name.trim()) save(); }}>
        <h2>{tr(known ? 'edit' : 'addPerson')}</h2>
        <label className="field">
          <span>{tr('personName')}</span>
          <input value={editing.name} maxLength={20} autoFocus autoComplete="off" onChange={(event) => setEditing({ ...editing, name: event.target.value })} />
        </label>
        {([['conditions', 'conditions', conditionCodes], ['allergies', 'allergens', allergenCodes]] as const).map(([title, list, codes]) => (
          <fieldset key={title}>
            <legend>{tr(title)}</legend>
            <div className="chips">
              {codes.map((code) => (
                <button key={code} type="button" className="chip" aria-pressed={editing[list].includes(code)} onClick={() => toggle(list, code)}>
                  {editing[list].includes(code) && <Check size={16} aria-hidden />}{tr(code)}
                </button>
              ))}
            </div>
          </fieldset>
        ))}
        <p className="small">{tr('localOnly')}</p>
        {deleting ? (
          <div className="confirm" role="alert">
            <p>{tr('deleteAsk')}</p>
            <button
              type="button"
              className="button"
              onClick={() => {
                s.setPeople(s.people.filter((person) => person.id !== editing.id));
                setDeleting(false);
                setEditing(null);
              }}
            >
              {tr('delete')}
            </button>
            <button type="button" className="button outline" onClick={() => setDeleting(false)}>{tr('cancel')}</button>
          </div>
        ) : (
          <div className="buttons">
            <button className="button" disabled={!editing.name.trim()}>{tr('save')}</button>
            <button type="button" className="link" onClick={() => setEditing(null)}>{tr('cancel')}</button>
            {known && <button type="button" className="link" onClick={() => setDeleting(true)}>{tr('delete')}</button>}
          </div>
        )}
      </form>
    );
  }
  return (
    <>
      <h2>{tr(choosing ? 'who' : 'tourFamily')}</h2>
      <div className="stack">
        {choosing && (
          <button className={s.person ? 'option' : 'option on'} aria-pressed={!s.person} onClick={() => pick(null)}>
            <span className={s.person ? 'letter' : 'letter on'}><UsersRound size={21} aria-hidden /></span>
            <span>{tr('nobody')}</span>
            {!s.person && <CircleCheck size={24} aria-hidden />}
          </button>
        )}
        {s.people.map((person) => {
          const on = choosing && s.person?.id === person.id;
          return (
            <div key={person.id} className="option-row">
              <button className={on ? 'option on' : 'option'} aria-pressed={choosing ? on : undefined} onClick={() => (choosing ? pick(person) : setEditing(person))}>
                <span className={on ? 'letter on' : 'letter'}><UserRound size={21} aria-hidden /></span>
                <span>{person.name}<small>{[...person.conditions, ...person.allergens].map(tr).join(' · ')}</small></span>
                {on && <CircleCheck size={24} aria-hidden />}
              </button>
              <button className="round" aria-label={`${tr('edit')}: ${person.name}`} onClick={() => setEditing(person)}><Pencil size={19} /></button>
            </div>
          );
        })}
      </div>
      {s.people.length < maxPeople && (
        <button className="link" onClick={() => setEditing({ id: newId(), name: '', conditions: [], allergens: [] })}>
          <Plus size={20} aria-hidden />{tr('addPerson')}
        </button>
      )}
      <p className="small">{tr('localOnly')}</p>
    </>
  );
}

function Explain({ s, name, reply }: View & { name: string; reply: Rec }) {
  const sources = [...new Set((reply.references as Rec[]).map((source) => source.title))].join(', ');
  return (
    <>
      <h2>{name}</h2>
      <p className="long">{reply.text}</p>
      {reply.draft === true && <p className="small">{s.tr('draft')}</p>}
      <p className="small">{s.tr('sources')}: {sources}</p>
    </>
  );
}

/** The printed words behind a sentence, and where they are on the photo. */
function Proof({ s, facts }: View & { facts: Rec[] }) {
  const panels = [...new Set(facts.map((fact) => fact.panelId as string))].filter((id) => s.photos[id]);
  return (
    <>
      <h2>{s.tr('original')}</h2>
      {facts.map((fact) => <p key={fact.id} lang="en">{fact.original}</p>)}
      {panels.map((id) => (
        <div key={id} className="proof">
          <img src={s.photos[id]} alt="" />
          {facts.filter((fact) => fact.panelId === id && fact.region).map((fact) => {
            const [left, top, right, bottom] = (fact.region as number[]).map((part) => part * 100);
            return (
              <i key={fact.id} style={{ left: `${left}%`, top: `${top}%`, width: `${right - left}%`, height: `${bottom - top}%` }} />
            );
          })}
        </div>
      ))}
    </>
  );
}

function Share({ s }: View) {
  const blocks = useMemo(() => cardBlocks(s), [s]);
  const [picture, setPicture] = useState<{ file: File; url: string } | null>(null);
  const [failed, setFailed] = useState(false);
  useEffect(() => {
    let url = '';
    let gone = false;
    drawCard(blocks, s.tr('shareCheck')).then(
      (blob) => {
        if (gone) return;
        url = URL.createObjectURL(blob);
        setPicture({ file: new File([blob], 'uttachathu-label.png', { type: 'image/png' }), url });
      },
      () => setFailed(true),
    );
    return () => {
      gone = true;
      URL.revokeObjectURL(url);
    };
  }, [blocks, s]);
  const share = async () => {
    const files = [picture!.file];
    if (!navigator.canShare?.({ files })) return download(picture!.file, picture!.file.name);
    try {
      await navigator.share({ files });
      s.closeSheet();
    } catch (error) {
      if ((error as Error).name !== 'AbortError') setFailed(true);
    }
  };
  return (
    <>
      <h2>{s.tr('share')}</h2>
      <div className="card">
        {picture ? <img src={picture.url} alt={blocks.map((b) => [b.title, b.amount, b.text].filter(Boolean).join(': ')).join('. ')} /> : !failed && <Spinner size={32} />}
      </div>
      {failed && <Notice kind="problem" text={s.tr('error')} />}
      <p className="small">{s.tr('sharePrivate')}</p>
      <button className="button wide" disabled={!picture} onClick={() => void share()}><Share2 size={20} aria-hidden />{s.tr('share')}</button>
    </>
  );
}

function Remind({ s, until }: View & { until: Date }) {
  const open = openDays(until);
  const [days, setDays] = useState(open.includes(3) ? 3 : open.at(-1)!);
  const [name, setName] = useState('');
  const { tr } = s;
  const save = () => {
    const title = name.trim() || tr('remindPack');
    const body = tr('remindBody').replace('{date}', shortDate(until));
    const file = calendarFile(newId(), title, body, reminderTime(until, days));
    download(new Blob([file], { type: 'text/calendar;charset=utf-8' }), 'uttachathu-reminder.ics');
    s.closeSheet();
  };
  return (
    <form onSubmit={(event) => { event.preventDefault(); save(); }}>
      <h2>{tr('remind')}</h2>
      <p>{tr('remindCheck').replace('{date}', shortDate(until))}</p>
      <div className="chips">
        {open.map((choice) => (
          <button key={choice} type="button" className="chip" aria-pressed={choice === days} onClick={() => { feel.choice(); setDays(choice); }}>
            {choice === 1 ? tr('dayBefore') : tr('daysBefore').replace('{n}', String(choice))}
          </button>
        ))}
      </div>
      <label className="field">
        <span>{tr('remindName')}</span>
        <input value={name} maxLength={40} autoComplete="off" onChange={(event) => setName(event.target.value)} />
      </label>
      <p className="small">{tr('remindLocal')}</p>
      <button className="button wide">{tr('remindSave')}</button>
    </form>
  );
}
