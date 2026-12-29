/** Small things kept in this browser. A private window may refuse to keep any. */
export const saved = {
  get(key: string): string | null {
    try {
      return localStorage.getItem(`uttachathu.${key}`);
    } catch {
      return null;
    }
  },
  set(key: string, value: string | null) {
    try {
      if (value === null) localStorage.removeItem(`uttachathu.${key}`);
      else localStorage.setItem(`uttachathu.${key}`, value);
    } catch {
      // Asked for again next time.
    }
  },
};

export const conditionCodes = ['diabetes', 'high_blood_pressure'];
export const allergenCodes = [
  'a_milk',
  'a_peanut',
  'a_tree_nut',
  'a_nut_unspecified',
  'a_soy',
  'a_gluten',
  'a_egg',
  'a_fish',
  'a_crustacean',
  'a_sulphite',
];
export const maxPeople = 6;

export interface Person {
  id: string;
  name: string;
  conditions: string[];
  allergens: string[];
}

export function loadPeople(): Person[] {
  try {
    const list = JSON.parse(saved.get('people') ?? '[]') as Person[];
    return list.filter((p) => p.id && p.name && Array.isArray(p.conditions) && Array.isArray(p.allergens));
  } catch {
    return [];
  }
}

export const savePeople = (people: Person[]) => saved.set('people', JSON.stringify(people));

/** The only part of a profile that leaves this browser. */
export const codesOf = ({ conditions, allergens }: Person) => ({ conditions, allergens });
