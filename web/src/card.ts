import type { Rec } from './api';
import { isMissing, isSugar } from './label';
import type { Session } from './session';

interface Block {
  title: string;
  text: string;
  amount?: string;
  highlight?: boolean;
}

/** Label facts only. A family profile or a question is never in the picture. */
export function cardBlocks(s: Session): Block[] {
  const { tr } = s;
  const all = s.rows('localizedSections');
  const sugars = s.rows('packTotals').filter(isSugar);
  const sugar = sugars.find((line) => line.nutrientId === 'totalSugars') ?? sugars[0];
  const guessed = s.rows('packs').some((pack) => pack.inferred);
  const lines = (kind: string) =>
    all
      .filter((row: Rec) => row.kind === kind && !isMissing(row))
      .map((row) => ({ title: tr(kind), text: row.text as string, highlight: kind === 'declaration' }));
  return [
    ...(sugar
      ? [{
          title: tr(sugar.nutrientId),
          amount: `${sugar.displayAmount} ${sugar.unit}`,
          text: `${tr('thisPack')} · ${sugar.quantity} ${sugar.quantityUnit}${guessed ? `\n${tr('packGuessed')}` : ''}`,
        }]
      : []),
    ...(all.some((row) => row.kind === 'declaration')
      ? []
      : [{ title: tr('declaration'), text: tr('unknown'), highlight: true }]),
    ...['declaration', 'date', 'diet', 'ingredients', 'details'].flatMap(lines),
    ...(s.rows('issues').length ? [{ title: tr('original'), text: tr('partial'), highlight: true }] : []),
  ];
}

const family = '"Anek Latin", "Anek Tamil", "Anek Telugu", "Anek Devanagari", "Anek Kannada", sans-serif';

/** Draws the picture to share, exactly as the sheet shows it. */
export async function drawCard(blocks: Block[], footer: string): Promise<Blob> {
  const wide = 720;
  const words = blocks.map((block) => block.title + block.text).join('') + footer;
  await Promise.all(['400 30px', '600 26px', '700 40px'].map((font) => document.fonts.load(`${font} ${family}`, words)));
  const canvas = document.createElement('canvas');
  const pen = canvas.getContext('2d')!;
  const wrap = (text: string, font: string, room: number) => {
    pen.font = `${font} ${family}`;
    return text.split('\n').flatMap((part) => {
      const lines = [''];
      for (const word of part.split(/\s+/)) {
        const longer = `${lines.at(-1)} ${word}`.trim();
        if (lines.at(-1) && pen.measureText(longer).width > room) lines.push(word);
        else lines[lines.length - 1] = longer;
      }
      return lines;
    });
  };
  const laid = blocks.map((block) => {
    const title = wrap(block.title, '600 26px', wide - 112);
    const text = wrap(block.text, block.highlight ? '600 31px' : '400 30px', wide - 112);
    return { ...block, title, text, high: 44 + title.length * 34 + (block.amount ? 96 : 0) + text.length * 44 };
  });
  const foot = wrap(footer, '400 24px', wide - 64);
  const high = 126 + laid.reduce((sum, block) => sum + block.high + 16, 0) + foot.length * 34 + 28;
  // A very long ingredients list must still fit in one picture.
  const scale = Math.min(2, 8000 / high);
  canvas.width = wide * scale;
  canvas.height = high * scale;
  pen.scale(scale, scale);
  pen.fillStyle = '#f3f8ef';
  pen.fillRect(0, 0, wide, high);
  pen.fillStyle = '#ffb81f';
  pen.fillRect(0, 0, wide, 102);
  for (let x = 0; x < wide; x += 14) {
    pen.fillStyle = '#d99200';
    pen.fillRect(x, 82, 3, 20);
    pen.fillStyle = '#ffcb57';
    pen.fillRect(x + 3, 82, 5, 20);
  }
  pen.fillStyle = '#15211c';
  pen.font = `700 40px ${family}`;
  pen.fillText('Uttachathu', 32, 58);
  let y = 126;
  for (const block of laid) {
    pen.fillStyle = block.highlight ? '#ffe7b5' : '#ffffff';
    pen.beginPath();
    pen.roundRect(24, y, wide - 48, block.high, 28);
    pen.fill();
    let line = y + 44;
    pen.fillStyle = block.highlight ? '#68480a' : '#55635c';
    pen.font = `600 26px ${family}`;
    for (const text of block.title) {
      pen.fillText(text, 56, line);
      line += 34;
    }
    pen.fillStyle = '#15211c';
    if (block.amount) {
      pen.font = `600 84px ${family}`;
      pen.fillText(block.amount, 54, line + 58);
      line += 96;
    }
    pen.font = `${block.highlight ? '600 31px' : '400 30px'} ${family}`;
    for (const text of block.text) {
      pen.fillText(text, 56, line + 8);
      line += 44;
    }
    y += block.high + 16;
  }
  pen.fillStyle = '#55635c';
  pen.font = `400 24px ${family}`;
  for (const text of foot) {
    y += 32;
    pen.fillText(text, 32, y);
  }
  return new Promise((done, failed) =>
    canvas.toBlob((blob) => (blob ? done(blob) : failed(new Error('No picture'))), 'image/png'),
  );
}
