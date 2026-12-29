const parts: [string | RegExp, string][] = [
  // The website serves its own fonts.
  [/<link rel="preconnect"[^\n]*\n<link rel="stylesheet" href="https:\/\/fonts[^\n]*\n/, '<script type="module" src="/src/front.ts"></script>\n'],
  ['<!-- web:nav -->', '<a class="open" href="/app/">Open the scanner</a>'],
  ['<p class="state">Coming to Android. In development now.</p>', '<p class="state">Try it in your browser. The Android app is in development.</p>'],
  [
    '<!-- web:hero -->',
    '<p class="try"><a class="open" href="/app/">Scan a label now</a><span>For now, you need an access code from the team.</span></p>',
  ],
];

/** Turns docs/index.html into the front page of the website. Fails if a place to change is gone. */
export function productPage(html: string): string {
  return parts.reduce((page, [from, to]) => {
    const next = page.replace(from, () => to);
    if (next === page) throw new Error(`docs/index.html no longer has ${from}`);
    return next;
  }, html);
}
