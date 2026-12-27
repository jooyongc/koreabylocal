import { OPTIMIZED_MARK } from "./imageUrl";
import { supabase } from "./supabase";

const MAX_IMAGE_SIZE = 5 * 1024 * 1024; // 5MB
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

/**
 * The image as it should be stored: at most STORED_WIDTH wide, as WebP where
 * the browser can write it. Null for anything that can't or shouldn't be
 * redrawn, which is then uploaded as it is.
 */
export async function shrinkImage(file: File): Promise<{ blob: Blob; ext: string } | null> {
  if (!SHRINKABLE[file.type]) return null;
  try {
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
    // A file that was already small can come out bigger than it went in.
    if (scale === 1 && blob.size >= file.size) return { blob: file, ext: SHRINKABLE[file.type] };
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
  const limit = isImage ? MAX_IMAGE_SIZE : MAX_FILE_SIZE;
  if (file.size > limit) {
    throw new Error(`File size must be under ${isImage ? "5MB" : "50MB"}`);
  }

  const shrunk = await shrinkImage(file);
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
    .upload(path, shrunk?.blob ?? file, { cacheControl: "31536000" });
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
