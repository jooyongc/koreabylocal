-- =============================================================================
-- Uploads are now shrunk in the browser and named *.opt.<ext> (served as they
-- are: src/lib/imageUrl.ts), so nothing is resized through Supabase any more.
--
--  * those files are owed no copies;
--  * the pg_cron job that called the image-variants edge function is removed,
--    and the function itself was deleted;
--  * the quota guard only that function used goes with it.
--
-- Idempotent.
-- =============================================================================

create or replace function koreabylocal.image_variants_pending(max_rows int default 4)
returns table (bucket text, name text, source_updated_at timestamptz)
language sql
stable
security definer
set search_path = ''
as $$
  select o.bucket_id::text, o.name, coalesce(o.updated_at, o.created_at)
  from storage.objects o
  left join koreabylocal.image_variants v
    on v.bucket = o.bucket_id and v.name = o.name
  where o.bucket_id in ('images', 'product-images', 'workboard-media', 'magazines')
    and o.metadata->>'mimetype' in ('image/jpeg', 'image/png', 'image/webp')
    and o.name ~* '\.(jpe?g|png|webp)$'
    and o.name !~* '\.opt\.(jpe?g|png|webp)$'
    and not (o.bucket_id = 'images' and o.name like '\_v/%')
    and (
      v.name is null
      or v.source_updated_at < coalesce(o.updated_at, o.created_at)
      or (v.error is not null and v.made_at < now() - interval '1 day')
    )
  order by o.created_at desc
  limit greatest(max_rows, 0)
$$;

select cron.unschedule(jobid) from cron.job where jobname = 'image-variants';

drop function if exists koreabylocal.image_variants_rendered_recently();

notify pgrst, 'reload schema';
