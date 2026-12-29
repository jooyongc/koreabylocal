import type { BuyListNote } from "@/lib/buyListLinks";

export default function BuyListLink({ note, className }: { note: BuyListNote; className?: string }) {
  return (
    <p className={`text-[14.5px] leading-[1.7] text-muted ${className ?? ""}`}>
      {note.before}
      <a href={note.href} className="font-semibold text-accent underline">
        {note.link}
      </a>
      {note.after}
    </p>
  );
}
