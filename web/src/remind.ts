/** A reminder is a calendar entry, because a website cannot wake a phone later. */

export const reminderDays = [1, 3, 7];

const two = (n: number) => String(n).padStart(2, '0');

/** "2027-03-14" as that day here, and not as midnight in London. */
export function localDay(text?: string): Date | null {
  const parts = /^(\d{4})-(\d\d)-(\d\d)$/.exec(text ?? '');
  return parts && new Date(+parts[1], +parts[2] - 1, +parts[3]);
}

export const shortDate = (day: Date) => `${two(day.getDate())}/${two(day.getMonth() + 1)}/${day.getFullYear()}`;

/** Nine in the morning, some days before the date. */
export const reminderTime = (until: Date, days: number) =>
  new Date(until.getFullYear(), until.getMonth(), until.getDate() - days, 9);

/** The choices that are still ahead. */
export const openDays = (until: Date, now = new Date()) =>
  reminderDays.filter((days) => reminderTime(until, days) > now);

const stamp = (at: Date) => at.toISOString().replace(/[-:]|\.\d+/g, '');
const escaped = (text: string) => text.replace(/[\\;,]/g, '\\$&').replace(/\r?\n/g, '\\n');

/** Lines longer than 75 bytes are folded, as calendar apps expect. */
function fold(line: string): string {
  const encoder = new TextEncoder();
  let out = '';
  let size = 0;
  for (const letter of line) {
    const bytes = encoder.encode(letter).length;
    if (size + bytes > 73) {
      out += '\r\n ';
      size = 1;
    }
    out += letter;
    size += bytes;
  }
  return out;
}

export function calendarFile(id: string, title: string, body: string, at: Date, now = new Date()): string {
  return [
    'BEGIN:VCALENDAR',
    'VERSION:2.0',
    'PRODID:-//Uttachathu//Web//EN',
    'BEGIN:VEVENT',
    `UID:${id}@uttachathu`,
    `DTSTAMP:${stamp(now)}`,
    `DTSTART:${stamp(at)}`,
    `DTEND:${stamp(new Date(at.getTime() + 15 * 60000))}`,
    `SUMMARY:${escaped(title)}`,
    `DESCRIPTION:${escaped(body)}`,
    'BEGIN:VALARM',
    'ACTION:DISPLAY',
    `DESCRIPTION:${escaped(title)}`,
    'TRIGGER:PT0M',
    'END:VALARM',
    'END:VEVENT',
    'END:VCALENDAR',
    '',
  ]
    .map(fold)
    .join('\r\n');
}

export function download(file: Blob, name: string) {
  const link = document.createElement('a');
  link.href = URL.createObjectURL(file);
  link.download = name;
  link.click();
  setTimeout(() => URL.revokeObjectURL(link.href), 10000);
}
