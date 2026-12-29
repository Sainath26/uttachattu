import type { Rec } from './api';

/** What the label says, arranged for the screen. Nothing here rates a food. */

export const isSugar = (row: Rec) => ['totalSugars', 'addedSugars'].includes(row.nutrientId);

export const isMissing = (row: Rec) => ['date_missing', 'diet_missing'].includes(row.id);

/** The amount with its < or ≤ sign, as it is on the label. */
export const printedAmount = (fact: Rec) =>
  `${{ lessThan: '<', atMost: '≤' }[fact.comparison as string] ?? ''}${fact.amount}`;

/**
 * One row per nutrient. Per 100 g or ml is shown when printed, and the serving
 * column stays under the original label.
 */
export function mainRows(facts: Rec[]): Rec[] {
  const rank = (fact: Rec) => (fact.basisKind === 'serve' ? 2 : 0) + (fact.unit === 'kJ' ? 1 : 0);
  const chosen = new Map<string, Rec>();
  for (const fact of facts) {
    const current = chosen.get(fact.nutrientId);
    if (!current || rank(fact) < rank(current)) chosen.set(fact.nutrientId, fact);
  }
  return [...chosen.values()];
}

/** Set in under the amount it is part of, as on a pack. */
export function isPart(rows: Rec[], index: number) {
  const before = rows[index - 1]?.nutrientId;
  switch (rows[index].nutrientId) {
    case 'addedSugars':
      return before === 'totalSugars';
    case 'saturatedFat':
    case 'transFat':
      return ['fat', 'saturatedFat', 'transFat'].includes(before);
    default:
      return false;
  }
}

/**
 * The backend's rounding: two decimals, half up. A printed "less than" stays
 * one, and is rounded up so that it is never too low.
 */
export function shownAmount(value: number, comparison?: string | null): string {
  const plain = (hundredths: number) => String(Number((hundredths / 100).toFixed(2)));
  if (comparison) return `${comparison === 'lessThan' ? '<' : '≤'}${plain(Math.ceil(value * 100 - 1e-6))}`;
  const hundredths = Math.round(value * 100 + 1e-6);
  return value > 0 && hundredths === 0 ? '<0.01' : plain(hundredths);
}

/** One line for each amount shown, without a second line for kilojoules. */
export const portionLines = (totals: Rec[]): Rec[] =>
  ['totalSugars', 'addedSugars', 'energy', 'sodium'].flatMap(
    (id) => totals.find((line) => line.nutrientId === id && line.unit !== 'kJ') ?? [],
  );

export const totalOf = (line: Rec) =>
  Number(String(line.amount ?? line.displayAmount).replace(/[<≤]/g, ''));

/**
 * Which of a person's allergens the label names. "Nuts" with no kind given
 * counts for peanuts and tree nuts, and the other way round.
 */
export function allergensSeen(cared: string[], seen: Set<string>): string[] {
  const kinds = ['a_peanut', 'a_tree_nut'];
  const anyNut = 'a_nut_unspecified';
  const found = cared.flatMap((code) => {
    if (seen.has(code)) return [code];
    if (kinds.includes(code) && seen.has(anyNut)) return [anyNut];
    return code === anyNut ? kinds.filter((kind) => seen.has(kind)) : [];
  });
  return [...new Set(found)];
}
