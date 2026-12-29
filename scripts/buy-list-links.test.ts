// deno test scripts/buy-list-links.test.ts
import { assertEquals } from "jsr:@std/assert@1";
import { withBuyListLink } from "../src/lib/buyListLinks.ts";

const KTX = "how-to-book-ktx-trains-in-korea-the-ultimate-guide-to-the-korail-pass";
const links = (html: string) => html.split("koreabuylist.blogspot.com").length - 1;

Deno.test("adds one link in front of the section heading", () => {
  const out = withBuyListLink(KTX, "<p>Intro</p><h2 id=\"a\"><strong>1. What is the KORAIL Pass?</strong></h2><p>x</p>");
  assertEquals(links(out), 1);
  assertEquals(out.indexOf("<p>Intro</p><p>Still deciding"), 0);
  assertEquals(out.endsWith("on Korea Buy List.</p><h2 id=\"a\"><strong>1. What is the KORAIL Pass?</strong></h2><p>x</p>"), true);
});

Deno.test("falls back to the end of the body when the heading is gone", () => {
  const out = withBuyListLink(KTX, "<p>Intro</p>");
  assertEquals(out.startsWith("<p>Intro</p><p>Still deciding"), true);
  assertEquals(links(out), 1);
});

Deno.test("leaves every other article alone", () => {
  for (const slug of ["another-guide", "", "constructor"]) {
    assertEquals(withBuyListLink(slug, "<h2>Frequently asked questions</h2>"), "<h2>Frequently asked questions</h2>");
  }
});
