const scanner = 'https://uttachattu-sqtr.vercel.app/app/';
const fonts = /<link rel="preconnect"[^\n]*\n<link rel="stylesheet" href="https:\/\/fonts[^\n]*\n/;

/**
 * Turns docs/index.html into the front page of the website: it uses the site's
 * own fonts and its own scanner. Fails if a part to change is gone.
 */
export function productPage(html: string): string {
  if (!fonts.test(html) || !html.includes(scanner)) throw new Error('docs/index.html changed. Update productPage.ts.');
  return html
    .replace(fonts, '<script type="module" src="/src/front.ts"></script>\n')
    .replaceAll(scanner, '/app/');
}
