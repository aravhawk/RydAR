import type { Card, Page } from "./pages.ts";

export const WIDTH = 1200;
export const HEIGHT = 630;
export const cardFile = (page: Page) => `og/${page.path.slice(1).replaceAll('/', '-')}.png`;
// What the image says, for og:image:alt and twitter:image:alt.
export function cardAlt({ title, sub }: Card) {
  const flat = (value: string | string[]) => (Array.isArray(value) ? value.join(' ') : value).replace(/\.$/, '');
  return `RydAR: ${flat(title)}${sub ? `. ${flat(sub)}` : ''}. The RydAR logo beside a bending road.`;
}
