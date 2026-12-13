import { useEffect } from "react";

const KLOOK_SCRIPT_ID = "klook-fetch-iframe-init";
const KLOOK_SCRIPT_SRC = "https://affiliate.klook.com/widget/fetch-iframe-init.js";

/**
 * Klook's own loader turns any <ins class="klk-aff-widget"> on the page into
 * an iframe — it's a singleton script, so it's appended once per page load
 * and reused by every banner instance, never re-inserted on route changes.
 */
function ensureKlookScript() {
  if (typeof document === "undefined" || document.getElementById(KLOOK_SCRIPT_ID)) return;
  const script = document.createElement("script");
  script.id = KLOOK_SCRIPT_ID;
  script.type = "text/javascript";
  script.async = true;
  script.src = KLOOK_SCRIPT_SRC;
  document.body.appendChild(script);
}

/**
 * The 120x600 Klook hotel banner for a sticky sidebar. Desktop only (lg+) —
 * a 120px-wide vertical banner breaks narrower layouts, so it's hidden below
 * that rather than shrunk.
 */
export default function KlookSideBanner() {
  useEffect(() => {
    ensureKlookScript();
  }, []);

  return (
    <div className="hidden lg:block">
      <div className="mb-1.5 text-[11px] font-bold uppercase tracking-[0.1em] text-muted-3">Sponsored</div>
      <ins
        className="klk-aff-widget"
        data-wid="111664"
        data-bgtype="Hotel"
        data-adid="1645128"
        data-lang="en-BS"
        data-prod="banner"
        data-width="120"
        data-height="600"
      >
        <a href="//www.klook.com/?aid=">Klook.com</a>
      </ins>
    </div>
  );
}
