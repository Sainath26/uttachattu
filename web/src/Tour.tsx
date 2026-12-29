import {
  Camera, Check, ChevronRight, CircleCheck, CircleX, Download, FlipHorizontal2, Images, Megaphone, Mic, Presentation,
  ShieldCheck, Sun, UserRound, UsersRound, Volume2, X, ZoomIn,
} from 'lucide-react';
import { useState, type ReactNode } from 'react';
import { feel } from './feel';
import { Panel, type View } from './ui';
import { languages } from './words';

/** Five screens for someone who has never seen this. Everything on them is made up. */
export function Tour({ s }: View) {
  const [at, setAt] = useState(0);
  const { tr } = s;
  const pages: [ReactNode, string, string, ReactNode?][] = [
    [
      <div className="art scanned"><Label /><i /><span className="tag">சர்க்கரை · చక్కెర · चीनी · ಸಕ್ಕರೆ</span></div>,
      'tourWelcome', 'tourWelcomeText',
      <div className="chips middle">
        {Object.entries(languages).map(([locale, name]) => (
          <button key={locale} className="chip" lang={locale} aria-pressed={locale === s.locale} onClick={() => { feel.choice(); void s.choose(locale); }}>
            {name}
          </button>
        ))}
      </div>,
    ],
    [
      <div className="art pack">
        <Label mark />
        <div>{['ingredients', 'nutrition', 'tagWeight'].map((key) => <span key={key} className="tag"><Check size={16} />{tr(key)}</span>)}</div>
      </div>,
      'tourWhat', 'tourWhatText',
    ],
    [
      <div className="art shots">
        {['photoGood', 'photoFar', 'photoBlurred', 'photoDark'].map((key) => (
          <figure key={key} className={key}>
            <div><Label /></div>
            <figcaption>{key === 'photoGood' ? <CircleCheck size={18} /> : <CircleX size={18} />}{tr(key)}</figcaption>
          </figure>
        ))}
      </div>,
      'tourPhoto', 'tourPhotoText',
    ],
    [
      <div className="art example">
        <strong>49.2 g</strong>
        <small>{tr('totalSugars')} · {tr('thisPack')}</small>
        <p className="seen"><Megaphone size={20} />{tr('t_allergen')}: {tr('a_milk')}, {tr('a_gluten')}</p>
        <p><Mic size={20} />{tr('s_dates')}</p>
        <p><Volume2 size={20} />{tr('readAll')}</p>
      </div>,
      'tourGet', 'tourGetText',
    ],
    [
      <div className="art people"><i><UserRound size={52} /></i><i><UserRound size={72} /></i><i><UserRound size={52} /></i></div>,
      'tourYours', 'tourYoursText',
      <button className="button outline" onClick={() => s.openSheet({ kind: 'people', choosing: false })}>
        <UsersRound size={20} aria-hidden />{tr('tourFamily')}
      </button>,
    ],
  ];
  const [art, title, words, extra] = pages[at];
  const last = at === pages.length - 1;
  const go = (to: number) => {
    feel.choice();
    setAt(to);
  };
  return (
    <div className="tour">
      <div className="tour-art">
        <button className="link" onClick={() => s.endTour()}>{tr('tourSkip')}</button>
        <div key={at} className="tour-picture" aria-hidden>{art}</div>
        <div className="crimp" aria-hidden />
      </div>
      <main className="tour-words">
        <div key={at} className="tour-text">
          <h1>{tr(title)}</h1>
          <p>{tr(words)}</p>
          {extra}
        </div>
        <div className="tour-end">
          <div className="dots">
            {pages.map((_, i) => (
              <button key={i} className={i === at ? 'on' : ''} aria-label={`${i + 1} / ${pages.length}`} aria-current={i === at} onClick={() => go(i)} />
            ))}
          </div>
          <button className="button wide" onClick={() => (last ? s.endTour() : go(at + 1))}>{tr(last ? 'tourStart' : 'tourNext')}</button>
        </div>
      </main>
    </div>
  );
}

/** Made-up print, as on the back of a pack. */
const Label = ({ mark = false }) => (
  <div className={mark ? 'label marked' : 'label'} lang="en">
    <p>INGREDIENTS: Wheat flour, sugar, palm oil, milk solids, salt, emulsifier (INS 322).<br />CONTAINS WHEAT, MILK.</p>
    <dl>
      {[['NUTRITION', 'per 100 g'], ['Energy', '482 kcal'], ['Total sugars', '24.6 g'], ['Added sugars', '22.1 g'], ['Sodium', '312 mg']].map(([name, amount]) => (
        <div key={name}><dt>{name}</dt><dd>{amount}</dd></div>
      ))}
    </dl>
    <p>NET QUANTITY: 200 g</p>
  </div>
);

/** The newest Android test version. docs/index.html links to the same file. */
export const androidApp = 'https://github.com/Sainath26/uttachattu/releases/download/v0.1.2/Uttachathu-0.1.2.apk';

/** How it works, for whenever someone wants it again. */
export function Help({ s }: View) {
  const { tr } = s;
  return (
    <div className="app">
      <header className="top">
        <div className="top-row">
          <h1>{tr('help')}</h1>
          <button className="plain-icon" onClick={() => s.closeHelp()} aria-label={tr('close')}><X size={24} /></button>
        </div>
        <div className="crimp" aria-hidden />
      </header>
      <main className="page narrow">
        <button className="button wide" onClick={() => s.openTour()}><Presentation size={20} aria-hidden />{tr('helpTour')}</button>
        <Panel icon={Camera} title={tr('howTitle')}>
          <ul className="steps">
            {([[FlipHorizontal2, 'howSide'], [ZoomIn, 'howClose'], [Sun, 'howLight'], [Images, 'howParts']] as const).map(([Icon, key]) => (
              <li key={key}><Icon size={24} aria-hidden />{tr(key)}</li>
            ))}
          </ul>
        </Panel>
        <div className="rows">
          <a href={androidApp}><Download size={22} aria-hidden /><span>{tr('getApp')}</span></a>
          <button onClick={() => s.openSheet({ kind: 'people', choosing: false })}><UsersRound size={22} aria-hidden /><span>{tr('tourFamily')}</span><ChevronRight size={20} aria-hidden /></button>
          {s.hasAgreed && (
            <button onClick={() => s.openSheet({ kind: 'agree' })}><ShieldCheck size={22} aria-hidden /><span>{tr('agreed')}</span><ChevronRight size={20} aria-hidden /></button>
          )}
        </div>
      </main>
    </div>
  );
}
