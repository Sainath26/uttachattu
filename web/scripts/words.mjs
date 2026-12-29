// Copies the wording of the Android app into src/words.json, so that both apps
// say the same thing. Run "npm run words" after changing mobile/lib/copy.dart.
import { readFileSync, writeFileSync } from 'node:fs';

export function readWords() {
  const dart = readFileSync(new URL('../../mobile/lib/copy.dart', import.meta.url), 'utf8');
  const start = dart.indexOf('const words = {') + 'const words = '.length;
  const map = dart.slice(start, dart.indexOf('\n};', start) + 2);
  // A Dart map of plain strings is also a JavaScript object. This file is ours.
  return new Function(`return ${map}`)();
}

if (process.argv[1]?.endsWith('words.mjs')) {
  const words = readWords();
  writeFileSync(new URL('../src/words.json', import.meta.url), `${JSON.stringify(words, null, 1)}\n`);
  console.log(Object.entries(words).map(([k, v]) => `${k} ${Object.keys(v).length}`).join(', '));
}
