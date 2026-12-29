const scanner = 'https://uttachattu-sqtr.vercel.app/app/';
const film = [' src="film.mp4"', ' poster="film.jpg"'];
const shots = ' src="shots/';
const fonts = /<link rel="preconnect"[^\n]*\n<link rel="stylesheet" href="https:\/\/fonts[^\n]*\n/;

/**
 * Turns docs/index.html into the front page of the website: it uses the site's
 * own fonts, film, pictures and scanner. Fails if a part to change is gone.
 */
export function productPage(html: string): string {
  if (!fonts.test(html) || !html.includes(scanner) || ![...film, shots].every((part) => html.includes(part))) throw new Error('docs/index.html changed. Update productPage.ts.');
  return html
    .replace(fonts, '<script type="module" src="/src/front.ts"></script>\n')
    .replace(film[0], ' src="../docs/film.mp4"')
    .replace(film[1], ' poster="../docs/film.jpg"')
    .replaceAll(shots, ' src="../docs/shots/')
    .replaceAll(scanner, '/app/');
}
