// One sentence with a link to a related Korea Buy List post, on five pages and
// nowhere else. Kept in code so the article bodies in the database stay as they
// were written. Used by the app and by functions/_middleware.ts, so it stays
// free of DOM and Vite APIs.

export interface BuyListNote {
  before: string;
  link: string;
  after: string;
  href: string;
}

const BLOG = "https://koreabuylist.blogspot.com";

/** Guidebook slug -> the sentence, and the section heading it goes in front of. */
const GUIDE_NOTES: Record<string, BuyListNote & { beforeHeading: string }> = {
  "how-to-use-koreas-t-money-card-on-subways-and-buses-78my": {
    beforeHeading: "Common Mistakes Locals Warn You About",
    before: "For card price, refunds and transfer discounts, see the ",
    link: "T-money Card Guide 2026",
    after: " on Korea Buy List.",
    href: `${BLOG}/2026/09/tmoney-card-guide-korea-transport.html`,
  },
  "how-to-book-ktx-trains-in-korea-the-ultimate-guide-to-the-korail-pass": {
    beforeHeading: "1. What is the KORAIL Pass?",
    before: "Still deciding between KTX, SRT and the express bus? Compare ",
    link: "Seoul to Busan prices",
    after: " on Korea Buy List.",
    href: `${BLOG}/2026/10/seoul-to-busan-2026-ktx-vs-srt-vs-bus.html`,
  },
  "top-10-olive-young-best-sellers-november-2026": {
    beforeHeading: "Frequently asked questions",
    before: "Shopping beyond Olive Young? See the ",
    link: "Korea shopping list with prices",
    after: " on Korea Buy List.",
    href: `${BLOG}/2026/08/what-to-buy-in-korea.html`,
  },
};

export const WHERE_TO_STAY_NOTE: BuyListNote = {
  before: "Planning a shopping trip? Compare ",
  link: "Myeongdong, Hongdae and Gangnam hotels",
  after: " on Korea Buy List.",
  href: `${BLOG}/2026/08/seoul-shopping-hotels-areas.html`,
};

export const BUSAN_NOTE: BuyListNote = {
  before: "Choosing a base in Busan? Compare ",
  link: "Seomyeon and Nampo-dong",
  after: " on Korea Buy List.",
  href: `${BLOG}/2026/09/busan-seomyeon-nampo-hotels-shopping.html`,
};

/**
 * The article body with its sentence added, or the body unchanged for every
 * other slug. If the heading has since been renamed, the sentence goes at the
 * end of the body.
 */
export function withBuyListLink(slug: string, html: string): string {
  if (!Object.hasOwn(GUIDE_NOTES, slug)) return html;
  const { beforeHeading, before, link, after, href } = GUIDE_NOTES[slug];
  const heading = Array.from(html.matchAll(/<h2\b[^>]*>([\s\S]*?)<\/h2>/gi)).find(
    (m) => m[1].replace(/<[^>]*>/g, "").trim() === beforeHeading,
  );
  const at = heading?.index ?? html.length;
  return `${html.slice(0, at)}<p>${before}<a href="${href}">${link}</a>${after}</p>${html.slice(at)}`;
}
