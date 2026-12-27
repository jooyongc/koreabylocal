// Makes the resized WebP copies owed to any public image that was uploaded
// without being shrunk first (another app, the dashboard), here with sharp
// (libvips, the library behind Supabase's own resizer), so it uses none of the
// plan's image-transformation quota. Files named *.opt.<ext> are served as
// they are and are never owed. The Mac mini runs its own pinned copy of this on
// a schedule (launchd kr.localcontentslab.image-copies, ~/kbl-image-copies), so
// a change here has to be copied over there. See
// supabase/migrations/20261227000000_image_variants_shrunk_uploads.sql.
//
//   node --env-file=.env.local scripts/image-variants.mjs --dry
//
//   node scripts/image-variants.mjs --dry        # list what is owed
//   node scripts/image-variants.mjs --limit=5    # make five
//   node scripts/image-variants.mjs              # make all
//
// Needs SUPABASE_URL (or VITE_SUPABASE_URL) and SUPABASE_SERVICE_ROLE_KEY, and
// sharp, which the app itself doesn't depend on: `npm i --no-save sharp` first.
import sharp from "sharp";

// Keep in step with src/lib/imageUrl.ts.
const WIDTHS = [400, 600, 800, 1200, 1920];
const QUALITY = 75;
const CONCURRENCY = 4;

const base = process.env.SUPABASE_URL ?? process.env.VITE_SUPABASE_URL;
const key = process.env.SUPABASE_SERVICE_ROLE_KEY;
if (!base || !key) {
  console.error("SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY must be set.");
  process.exit(2);
}
const arg = (name) => process.argv.find((a) => a.startsWith(`--${name}=`))?.split("=")[1];
const dry = process.argv.includes("--dry");
const limit = Number(arg("limit") ?? 100000);

const auth = { apikey: key, Authorization: `Bearer ${key}` };
const profile = { "Accept-Profile": "koreabylocal", "Content-Profile": "koreabylocal" };
const encode = (name) => name.split("/").map(encodeURIComponent).join("/");

async function call(url, init) {
  const res = await fetch(url, init);
  if (!res.ok) throw new Error(`${init?.method ?? "GET"} ${url.replace(base, "")}: ${res.status} ${(await res.text()).slice(0, 200)}`);
  return res;
}

const pending = await (await call(`${base}/rest/v1/rpc/image_variants_pending`, {
  method: "POST",
  headers: { ...auth, ...profile, "Content-Type": "application/json" },
  body: JSON.stringify({ max_rows: limit }),
})).json();

console.log(`${pending.length} image(s) owed copies`);
if (pending.length === 0) process.exit(0);
if (dry) {
  for (const p of pending.slice(0, 20)) console.log(`  ${p.bucket}/${p.name}`);
  process.exit(0);
}

let done = 0, failed = 0, bytesIn = 0, bytesOut = 0;

// A file that can't be resized is recorded too, and offered again only a day later.
const record = (image, error) =>
  call(`${base}/rest/v1/image_variants?on_conflict=bucket,name`, {
    method: "POST",
    headers: { ...auth, ...profile, "Content-Type": "application/json", Prefer: "resolution=merge-duplicates,return=minimal" },
    body: JSON.stringify({
      bucket: image.bucket, name: image.name, source_updated_at: image.source_updated_at,
      via: "sharp", error, made_at: new Date().toISOString(),
    }),
  });

async function makeCopies(image) {
  const original = Buffer.from(await (await call(`${base}/storage/v1/object/public/${image.bucket}/${encode(image.name)}`)).arrayBuffer());
  // rotate() applies the EXIF orientation, as Supabase's resizer does.
  const decoded = sharp(original, { failOn: "none" }).rotate();
  let out = 0;
  for (const width of WIDTHS) {
    const copy = await decoded.clone().resize({ width, withoutEnlargement: true }).webp({ quality: QUALITY }).toBuffer();
    out += copy.length;
    await call(`${base}/storage/v1/object/images/_v/${image.bucket}/${encode(image.name)}.w${width}.webp`, {
      method: "POST",
      headers: { ...auth, "Content-Type": "image/webp", "Cache-Control": "max-age=31536000", "x-upsert": "true" },
      body: copy,
    });
  }
  await record(image, null);
  bytesIn += original.length;
  bytesOut += out;
}

const queue = [...pending];
await Promise.all(Array.from({ length: CONCURRENCY }, async () => {
  for (let image = queue.shift(); image; image = queue.shift()) {
    try {
      await makeCopies(image);
      done++;
    } catch (e) {
      failed++;
      // fetch() hides why it failed in `cause`.
      const why = e.cause ? `${e.message} (${e.cause.code ?? e.cause.message})` : e.message;
      console.error(`  failed ${image.bucket}/${image.name}: ${why}`);
      // A dropped connection isn't the file's fault: leave it owed for the next run.
      if (!e.cause) await record(image, why).catch((r) => console.error(`  not recorded: ${r.message}`));
    }
    if ((done + failed) % 25 === 0) console.log(`  ${done + failed}/${pending.length}`);
  }
}));

const mb = (b) => (b / 1e6).toFixed(1);
console.log(`made ${done}, failed ${failed}; originals ${mb(bytesIn)} MB -> all ${WIDTHS.length} copies ${mb(bytesOut)} MB`);
if (failed) process.exit(1);
