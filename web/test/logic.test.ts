import { readFileSync } from 'node:fs';
import { describe, expect, it } from 'vitest';
import { productPage } from '../productPage';
import { readWords } from '../scripts/words.mjs';
import { Api, failure, ScanError, stillStarting } from '../src/api';
import { allergensSeen, isPart, mainRows, portionLines, printedAmount, shownAmount, totalOf } from '../src/label';
import { edgeWidth, lightIn, sharpest } from '../src/photo';
import { calendarFile, localDay, openDays, reminderTime, shortDate } from '../src/remind';
import { wavFile } from '../src/sound';
import { languages, webWords } from '../src/words';
import shared from '../src/words.json';

describe('wording', () => {
  it('is the same as in the Android app', () => {
    expect(shared).toEqual(readWords());
  });
  it('has every key in every language', () => {
    const own = Object.keys(webWords['en-IN']);
    for (const locale of Object.keys(languages)) {
      expect(Object.keys(webWords[locale])).toEqual(own);
      expect(Object.keys((shared as Record<string, object>)[locale]).sort()).toEqual(Object.keys(shared['en-IN']).sort());
    }
  });
  it('keeps the places that are filled in', () => {
    const words = shared as Record<string, Record<string, string>>;
    for (const locale of Object.keys(languages)) {
      expect(words[locale].familyUnseen).toMatch(/\{name\}.*\{x\}|\{x\}.*\{name\}/);
      expect(words[locale].daysBefore).toContain('{n}');
      expect(words[locale].remindCheck).toContain('{date}');
    }
  });
});

describe('amounts', () => {
  it('rounds like the server, and never rounds a "less than" down', () => {
    expect(shownAmount(37.25)).toBe('37.25');
    expect(shownAmount(0.125)).toBe('0.13');
    expect(shownAmount(100)).toBe('100');
    expect(shownAmount(0.001)).toBe('<0.01');
    expect(shownAmount(0.121, 'lessThan')).toBe('<0.13');
    expect(shownAmount(0.5, 'atMost')).toBe('≤0.5');
    expect(shownAmount(0)).toBe('0');
  });
  it('shows printed qualifiers', () => {
    expect(printedAmount({ amount: '0.1', comparison: 'lessThan' })).toBe('<0.1');
    expect(printedAmount({ amount: '4', comparison: null })).toBe('4');
    expect(totalOf({ displayAmount: '<0.2' })).toBe(0.2);
  });
  it('prefers per 100 g and kilocalories', () => {
    const rows = mainRows([
      { id: 1, nutrientId: 'energy', basisKind: 'quantity', unit: 'kJ' },
      { id: 2, nutrientId: 'energy', basisKind: 'serve', unit: 'kcal' },
      { id: 3, nutrientId: 'energy', basisKind: 'quantity', unit: 'kcal' },
    ]);
    expect(rows.map((row) => row.id)).toEqual([3]);
  });
  it('sets parts in under their total only', () => {
    const rows = ['totalSugars', 'addedSugars', 'fat', 'saturatedFat', 'transFat'].map((nutrientId) => ({ nutrientId }));
    expect(rows.map((_, i) => isPart(rows, i))).toEqual([false, true, false, true, true]);
    expect(isPart([{ nutrientId: 'addedSugars' }], 0)).toBe(false);
  });
  it('lists one line for each portion amount', () => {
    const lines = portionLines([
      { nutrientId: 'sodium', unit: 'mg' }, { nutrientId: 'energy', unit: 'kJ' }, { nutrientId: 'totalSugars', unit: 'g' },
    ]);
    expect(lines.map((line) => line.nutrientId)).toEqual(['totalSugars', 'sodium']);
  });
});

describe('family allergens', () => {
  it('counts nuts of an unnamed kind both ways', () => {
    expect(allergensSeen(['a_milk', 'a_peanut'], new Set(['a_nut_unspecified']))).toEqual(['a_nut_unspecified']);
    expect(allergensSeen(['a_nut_unspecified'], new Set(['a_peanut']))).toEqual(['a_peanut']);
    expect(allergensSeen(['a_egg'], new Set(['a_milk']))).toEqual([]);
  });
});

describe('photos', () => {
  const picture = (width: number, height: number, tone: (x: number, y: number) => number) => {
    const data = new Uint8ClampedArray(width * height * 4);
    for (let y = 0; y < height; y++) for (let x = 0; x < width; x++) data.fill(tone(x, y), (y * width + x) * 4, (y * width + x) * 4 + 4);
    return { data, width, height } as ImageData;
  };
  it('measures light', () => {
    expect(lightIn(picture(64, 64, () => 12))).toBeCloseTo(12);
  });
  it('tells soft print from sharp print', () => {
    const stripes = (soft: number) => (x: number) => {
      const at = x % 60;
      return 240 - 220 * Math.min(1, Math.max(0, at < 30 ? at / soft : 1 - (at - 30) / soft));
    };
    const sharp = edgeWidth(picture(600, 600, stripes(1)));
    const blurred = edgeWidth(picture(600, 600, stripes(12)));
    expect(sharp).toBeGreaterThan(0);
    expect(sharp).toBeLessThan(5.8);
    expect(blurred).toBeGreaterThan(5.8);
    expect(edgeWidth(picture(200, 200, () => 200))).toBe(0);
  });
  it('sends the sharper photo, and never one without print', () => {
    expect(sharpest([{ edge: 6 }, { edge: 2 }, { edge: 0 }]).edge).toBe(2);
    expect(sharpest([{ edge: 0 }, { edge: 6 }]).edge).toBe(6);
  });
});

describe('reminders', () => {
  const until = localDay('2027-03-14')!;
  it('are at nine in the morning on the days still ahead', () => {
    expect(shortDate(until)).toBe('14/03/2027');
    expect(reminderTime(until, 3)).toEqual(new Date(2027, 2, 11, 9));
    expect(openDays(until, new Date(2027, 2, 10))).toEqual([1, 3]);
    expect(openDays(until, new Date(2027, 2, 14))).toEqual([]);
    expect(localDay('soon')).toBeNull();
  });
  it('make a calendar file with folded lines and safe text', () => {
    const file = calendarFile('id', 'பால்; பொடி, பெரிய பொட்டலம் பெரிய பொட்டலம்', 'one\ntwo', new Date(Date.UTC(2027, 2, 11, 3, 30)));
    expect(file).toContain('DTSTART:20270311T033000Z');
    expect(file.replaceAll('\r\n ', '')).toContain('SUMMARY:பால்\\; பொடி\\, பெரிய');
    expect(file).toContain('DESCRIPTION:one\\ntwo');
    for (const line of file.split('\r\n')) expect(new TextEncoder().encode(line).length).toBeLessThanOrEqual(75);
  });
});

it('records in the form the server accepts', async () => {
  const data = new DataView(await wavFile(new Float32Array([0, 1, -1])).arrayBuffer());
  expect(data.byteLength).toBe(50);
  expect([data.getUint16(22, true), data.getUint32(24, true), data.getUint16(34, true)]).toEqual([1, 16000, 16]);
  expect([data.getInt16(46, true), data.getInt16(48, true)]).toEqual([32767, -32767]);
});

describe('the server', () => {
  const answer = (work: (url: string, init: RequestInit) => Response) => {
    globalThis.fetch = (async (url: string, init: RequestInit) => work(url, init)) as typeof fetch;
  };
  it('is still starting when the host shows its own page', async () => {
    answer(() => new Response('<html>', { status: 502 }));
    const error = await new Api().capabilities().catch((e) => e);
    expect(stillStarting(error)).toBe(true);
  });
  it('gives codes, and the access code goes only in its header', async () => {
    const api = new Api();
    api.accessKey = 'secret';
    answer((url, init) => {
      expect(url).toBe('/v1/capabilities');
      expect((init.headers as Record<string, string>)['X-Demo-Key']).toBe('secret');
      return Response.json({ code: 'access_required' }, { status: 401 });
    });
    expect(await api.capabilities().catch((e: ScanError) => e.code)).toBe('access_required');
    expect(failure(new ScanError('expired'))).toBe('expired');
  });
  it('gets a photo again with the same ID after a lost connection', async () => {
    const ids: unknown[] = [];
    answer((_, init) => {
      ids.push((init.body as FormData).get('requestId'));
      if (ids.length === 1) throw new TypeError('lost');
      return Response.json({ scanId: 's' }, { status: 202 });
    });
    await new Api().upload(new Blob(['x']), { locale: 'en-IN' });
    expect(ids).toHaveLength(2);
    expect(ids[0]).toBe(ids[1]);
  });
});

it('sends the site to the real server on Vercel', () => {
  const vercel = JSON.parse(readFileSync(new URL('../../vercel.json', import.meta.url), 'utf8'));
  expect(vercel.rewrites[0].destination).toMatch(/^https:\/\/.+\/v1\/:path\*$/);
});

it('makes the front page from the product page', () => {
  const page = productPage(readFileSync(new URL('../../docs/index.html', import.meta.url), 'utf8'));
  expect(page.match(/href="\/app\/"/g)).toHaveLength(4);
  expect(page).not.toContain('fonts.googleapis.com');
  expect(page).not.toContain('src="shots/');
  expect(page).toContain('src="../docs/film.mp4" poster="../docs/film.jpg"');
  expect(() => productPage('<html>')).toThrow();
});
