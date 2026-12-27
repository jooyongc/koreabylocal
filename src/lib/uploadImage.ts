import { OPTIMIZED_MARK } from "./imageUrl";
import { supabase } from "./supabase";

const MAX_IMAGE_SIZE = 5 * 1024 * 1024; // 5MB, as stored
/** What may be picked: phone photos are over the stored limit until shrunk. */
export const MAX_PHOTO_SIZE = 25 * 1024 * 1024; // 25MB
const MAX_FILE_SIZE = 50 * 1024 * 1024; // 50MB

// What the site stores: nothing wider than the largest hero, at one quality.
const STORED_WIDTH = 1920;
const STORED_QUALITY = 0.8;
// GIF is left alone: redrawing it would drop the animation.
const SHRINKABLE: Record<string, string> = { "image/jpeg": "jpg", "image/png": "png", "image/webp": "webp" };

const encode = (canvas: HTMLCanvasElement, type: string) =>
  new Promise<Blob | null>((resolve) => canvas.toBlob(resolve, type, STORED_QUALITY));

function hasTransparency(ctx: CanvasRenderingContext2D): boolean {
  const { data } = ctx.getImageData(0, 0, ctx.canvas.width, ctx.canvas.height);
  for (let i = 3; i < data.length; i += 4) if (data[i] < 255) return true;
  return false;
}

/** Redrawing an animated WebP or PNG would keep only its first frame. */
async function isAnimated(file: File): Promise<boolean> {
  const head = new Uint8Array(await file.slice(0, 64 * 1024).arrayBuffer());
  const text = new TextDecoder("latin1").decode(head);
  if (file.type === "image/webp") return text.slice(12, 16) === "VP8X" && (head[20] & 0x02) !== 0;
  if (file.type !== "image/png") return false;
  // APNG announces itself with an acTL chunk ahead of the first image data.
  const animation = text.indexOf("acTL");
  return animation !== -1 && animation < text.indexOf("IDAT");
}

/**
 * The image as it should be stored: at most STORED_WIDTH wide, as WebP where
 * the browser can write it. An animation, or a file that redrawing would only
 * make bigger, is kept as picked. Null for anything that isn't a readable JPEG,
 * PNG or WebP, which is then uploaded unmarked.
 */
export async function shrinkImage(file: File): Promise<{ blob: Blob; ext: string } | null> {
  if (!SHRINKABLE[file.type]) return null;
  const asPicked = { blob: file, ext: SHRINKABLE[file.type] };
  try {
    if (await isAnimated(file)) return asPicked;
    // Applies the photo's EXIF orientation.
    const bitmap = await createImageBitmap(file);
    const scale = Math.min(1, STORED_WIDTH / bitmap.width);
    const canvas = document.createElement("canvas");
    canvas.width = Math.round(bitmap.width * scale);
    canvas.height = Math.max(1, Math.round(bitmap.height * scale));
    const ctx = canvas.getContext("2d");
    if (!ctx) return null;
    ctx.imageSmoothingQuality = "high";
    ctx.drawImage(bitmap, 0, 0, canvas.width, canvas.height);
    bitmap.close();

    let blob = await encode(canvas, "image/webp");
    // Safari can't write WebP and hands back a PNG instead.
    if (blob?.type !== "image/webp") {
      blob = await encode(canvas, file.type !== "image/jpeg" && hasTransparency(ctx) ? "image/png" : "image/jpeg");
    }
    if (!blob) return null;
    if (blob.size >= file.size) return asPicked;
    return { blob, ext: SHRINKABLE[blob.type] };
  } catch {
    // Not an image the browser can read.
    return null;
  }
}

export async function uploadImage(
  file: File,
  bucket = "product-images",
  folder?: string
): Promise<string> {
  const isImage = file.type.startsWith("image/");
  if (file.size > (isImage ? MAX_PHOTO_SIZE : MAX_FILE_SIZE)) {
    throw new Error(`File size must be under ${isImage ? "25MB" : "50MB"}`);
  }

  const shrunk = await shrinkImage(file);
  const body = shrunk?.blob ?? file;
  if (isImage && body.size > MAX_IMAGE_SIZE) {
    throw new Error("This image is still over 5MB after resizing. Please choose a smaller one.");
  }
  const ext = shrunk
    ? `${OPTIMIZED_MARK.slice(1)}.${shrunk.ext}`
    : (file.name.split(".").pop()?.toLowerCase() ?? "jpg");
  const name = `${Date.now()}-${Math.random().toString(36).slice(2, 8)}.${ext}`;
  // Visitors without an account may only upload into a folder the storage policy allows
  // (product-images: "ask/" for Ask a Local attachments); everything else is admin-only.
  const path = folder ? `${folder}/${name}` : name;

  // The name is unique per upload, so the file never changes: let browsers and
  // the CDN keep it for a year instead of revalidating on every view.
  const { error } = await supabase.storage
    .from(bucket)
    .upload(path, body, { cacheControl: "31536000" });
  if (error) throw error;

  const { data } = supabase.storage.from(bucket).getPublicUrl(path);
  return data.publicUrl;
}

/**
 * Uploads a paid e-book's PDF into the private `ebooks` bucket and returns
 * its storage path (not a public URL — the bucket isn't public). The
 * download-ebook edge function turns this path into a short-lived signed
 * URL on each valid download request.
 */
export async function uploadEbookFile(file: File): Promise<string> {
  if (file.type !== "application/pdf") {
    throw new Error("Please upload a PDF file");
  }
  if (file.size > MAX_FILE_SIZE) {
    throw new Error("File must be under 50MB");
  }

  const path = `${Date.now()}-${Math.random().toString(36).slice(2, 8)}.pdf`;
  const { error } = await supabase.storage.from("ebooks").upload(path, file);
  if (error) throw error;

  return path;
}
