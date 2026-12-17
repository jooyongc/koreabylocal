-- 12/17 보안 정리 (서울 dhdjuldbdzbeddsggroh, koreabylocal · koreadecode · storage). 한 트랜잭션.
-- 12/17 서울 DB 에 직접 적용한 기록(koreadecode 부분 포함 — 두 사이트가 같은 DB·auth 를 씀). 다시 실행해도 안전.
-- locallivelab 스키마는 건드리지 않는다.
BEGIN;
SET LOCAL lock_timeout = '5s';

-- ============================================================
-- 1. koreabylocal: 자기 role 을 admin 으로 바꾸는 권한 상승 막기
-- ============================================================
-- 보안 1: 로그인 사용자가 자기 profiles.role 을 'admin' 으로 바꿔 관리자가 되는 구멍 막기
-- 관리자(is_admin)·service_role·postgres 만 role 을 정하거나 바꿀 수 있다. 일반 사용자는 'customer' 로만 만들 수 있고 role 을 바꿀 수 없다.
CREATE OR REPLACE FUNCTION koreabylocal.profiles_guard_role()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $$
begin
  if current_user in ('anon', 'authenticated') and not koreabylocal.is_admin() then
    if tg_op = 'INSERT' and coalesce(new.role, 'customer') <> 'customer' then
      raise exception 'role 은 관리자만 정할 수 있음' using errcode = '42501';
    elsif tg_op = 'UPDATE' and new.role is distinct from old.role then
      raise exception 'role 은 관리자만 바꿀 수 있음' using errcode = '42501';
    end if;
  end if;
  return new;
end;
$$;
REVOKE ALL ON FUNCTION koreabylocal.profiles_guard_role() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS profiles_guard_role ON koreabylocal.profiles;
CREATE TRIGGER profiles_guard_role BEFORE INSERT OR UPDATE ON koreabylocal.profiles
  FOR EACH ROW EXECUTE FUNCTION koreabylocal.profiles_guard_role();

-- ============================================================
-- 2. koreadecode 관리자 = koreadecode.admins 에 든 계정만
--    (지금까지는 로그인만 하면 관리자였음. auth 를 koreabylocal 과 같이 써서 가입한 누구나 해당)
-- ============================================================
CREATE TABLE IF NOT EXISTS koreadecode.admins (
  user_id    uuid PRIMARY KEY REFERENCES auth.users (id) ON DELETE CASCADE,
  note       text,
  created_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE koreadecode.admins ENABLE ROW LEVEL SECURITY;   -- 정책 없음: 아래 is_admin()(SECURITY DEFINER)만 읽음
REVOKE ALL ON koreadecode.admins FROM PUBLIC, anon, authenticated;
INSERT INTO koreadecode.admins (user_id, note)
  SELECT id, 'koreadecode 관리자(회사 계정)' FROM auth.users
   WHERE email IN ('localmaster@localcontentslab.com', 'koreabylocal@gmail.com')
ON CONFLICT (user_id) DO NOTHING;
DO $$ BEGIN
  IF (SELECT count(*) FROM koreadecode.admins) <> 2 THEN RAISE EXCEPTION 'koreadecode.admins 가 2명이 아님'; END IF;
END $$;

CREATE OR REPLACE FUNCTION koreadecode.is_admin()
 RETURNS boolean
 LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO ''
AS $$
  select auth.uid() is not null
     and exists (select 1 from koreadecode.admins where user_id = auth.uid());
$$;
REVOKE ALL ON FUNCTION koreadecode.is_admin() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION koreadecode.is_admin() TO anon, authenticated, service_role;   -- RLS 정책 안에서 불림

-- ============================================================
-- 3. koreadecode 표 정책: "로그인하면 누구나 / 익명 누구나 쓰기" → 관리자만
--    공개 읽기(글·설정·제휴 링크·특가 등)는 그대로 둔다. service_role(워크보드·함수)은 RLS 를 거치지 않음.
-- ============================================================
-- posts (관리자 화면: 글 목록·작성·수정·삭제. 공개 읽기는 published 만)
DROP POLICY IF EXISTS "Admin full access" ON koreadecode.posts;
DROP POLICY IF EXISTS "kd admin all" ON koreadecode.posts;
CREATE POLICY "kd admin all" ON koreadecode.posts FOR ALL TO authenticated
  USING (koreadecode.is_admin()) WITH CHECK (koreadecode.is_admin());

-- site_settings (관리자 화면: 첫 화면·소개 문구)
DROP POLICY IF EXISTS "Authenticated users can insert site_settings" ON koreadecode.site_settings;
DROP POLICY IF EXISTS "Authenticated users can update site_settings" ON koreadecode.site_settings;
DROP POLICY IF EXISTS "kd admin insert" ON koreadecode.site_settings;
CREATE POLICY "kd admin insert" ON koreadecode.site_settings FOR INSERT TO authenticated
  WITH CHECK (koreadecode.is_admin());
DROP POLICY IF EXISTS "kd admin update" ON koreadecode.site_settings;
CREATE POLICY "kd admin update" ON koreadecode.site_settings FOR UPDATE TO authenticated
  USING (koreadecode.is_admin()) WITH CHECK (koreadecode.is_admin());

-- affiliate_presets (익명 쓰기·삭제 = 저장형 XSS 위험. 관리자 화면만 씀)
DROP POLICY IF EXISTS "Allow anon delete on affiliate_presets" ON koreadecode.affiliate_presets;
DROP POLICY IF EXISTS "Allow anon insert on affiliate_presets" ON koreadecode.affiliate_presets;
DROP POLICY IF EXISTS "Allow anon update on affiliate_presets" ON koreadecode.affiliate_presets;
DROP POLICY IF EXISTS "Allow authenticated delete on affiliate_presets" ON koreadecode.affiliate_presets;
DROP POLICY IF EXISTS "Allow authenticated insert on affiliate_presets" ON koreadecode.affiliate_presets;
DROP POLICY IF EXISTS "Allow authenticated update on affiliate_presets" ON koreadecode.affiliate_presets;
DROP POLICY IF EXISTS "kd admin all" ON koreadecode.affiliate_presets;
CREATE POLICY "kd admin all" ON koreadecode.affiliate_presets FOR ALL TO authenticated
  USING (koreadecode.is_admin()) WITH CHECK (koreadecode.is_admin());

-- hotel_deals · deal_snapshots (수집 스크립트는 secret 키로 바꿈 → service_role)
DROP POLICY IF EXISTS "Allow authenticated all on hotel_deals" ON koreadecode.hotel_deals;
DROP POLICY IF EXISTS "Allow authenticated manage hotel_deals" ON koreadecode.hotel_deals;
DROP POLICY IF EXISTS "Allow anon delete on hotel_deals" ON koreadecode.hotel_deals;
DROP POLICY IF EXISTS "Allow anon insert on hotel_deals" ON koreadecode.hotel_deals;
DROP POLICY IF EXISTS "Allow anon update on hotel_deals" ON koreadecode.hotel_deals;
DROP POLICY IF EXISTS "kd admin all" ON koreadecode.hotel_deals;
CREATE POLICY "kd admin all" ON koreadecode.hotel_deals FOR ALL TO authenticated
  USING (koreadecode.is_admin()) WITH CHECK (koreadecode.is_admin());
DROP POLICY IF EXISTS "Allow authenticated all on deal_snapshots" ON koreadecode.deal_snapshots;
DROP POLICY IF EXISTS "Allow authenticated manage deal_snapshots" ON koreadecode.deal_snapshots;
DROP POLICY IF EXISTS "Allow anon insert on deal_snapshots" ON koreadecode.deal_snapshots;
DROP POLICY IF EXISTS "kd admin all" ON koreadecode.deal_snapshots;
CREATE POLICY "kd admin all" ON koreadecode.deal_snapshots FOR ALL TO authenticated
  USING (koreadecode.is_admin()) WITH CHECK (koreadecode.is_admin());

-- affiliate_click_logs (쓰는 코드 없음)
DROP POLICY IF EXISTS "Allow authenticated manage on affiliate_click_logs" ON koreadecode.affiliate_click_logs;
DROP POLICY IF EXISTS "Allow anon insert on affiliate_click_logs" ON koreadecode.affiliate_click_logs;
DROP POLICY IF EXISTS "Allow authenticated read on affiliate_click_logs" ON koreadecode.affiliate_click_logs;
DROP POLICY IF EXISTS "kd admin all" ON koreadecode.affiliate_click_logs;
CREATE POLICY "kd admin all" ON koreadecode.affiliate_click_logs FOR ALL TO authenticated
  USING (koreadecode.is_admin()) WITH CHECK (koreadecode.is_admin());

-- affiliate_links · concierge_* · personas · ai_config: 관리 = 관리자만, 공개 읽기는 그대로
DROP POLICY IF EXISTS "Auth can manage affiliate links" ON koreadecode.affiliate_links;
DROP POLICY IF EXISTS "kd admin all" ON koreadecode.affiliate_links;
CREATE POLICY "kd admin all" ON koreadecode.affiliate_links FOR ALL TO authenticated
  USING (koreadecode.is_admin()) WITH CHECK (koreadecode.is_admin());
DROP POLICY IF EXISTS "Auth can manage categories" ON koreadecode.concierge_categories;
DROP POLICY IF EXISTS "kd admin all" ON koreadecode.concierge_categories;
CREATE POLICY "kd admin all" ON koreadecode.concierge_categories FOR ALL TO authenticated
  USING (koreadecode.is_admin()) WITH CHECK (koreadecode.is_admin());
DROP POLICY IF EXISTS "Auth can manage options" ON koreadecode.concierge_options;
DROP POLICY IF EXISTS "kd admin all" ON koreadecode.concierge_options;
CREATE POLICY "kd admin all" ON koreadecode.concierge_options FOR ALL TO authenticated
  USING (koreadecode.is_admin()) WITH CHECK (koreadecode.is_admin());
DROP POLICY IF EXISTS "Admin personas" ON koreadecode.personas;
DROP POLICY IF EXISTS "kd admin all" ON koreadecode.personas;
CREATE POLICY "kd admin all" ON koreadecode.personas FOR ALL TO authenticated
  USING (koreadecode.is_admin()) WITH CHECK (koreadecode.is_admin());
DROP POLICY IF EXISTS "Authenticated users can update config" ON koreadecode.ai_config;
DROP POLICY IF EXISTS "Anyone can read active config" ON koreadecode.ai_config;   -- 시스템 프롬프트 공개 → 관리자만(쓰는 코드 없음)
DROP POLICY IF EXISTS "kd admin read" ON koreadecode.ai_config;
CREATE POLICY "kd admin read" ON koreadecode.ai_config FOR SELECT TO authenticated USING (koreadecode.is_admin());
DROP POLICY IF EXISTS "kd admin update" ON koreadecode.ai_config;
CREATE POLICY "kd admin update" ON koreadecode.ai_config FOR UPDATE TO authenticated
  USING (koreadecode.is_admin()) WITH CHECK (koreadecode.is_admin());

-- AI 로그·사용 제한 표: 누구나 읽기(질문 내용·ip_hash 노출)·쓰기·삭제 → 관리자 읽기만 (쓰는 코드 없음)
DROP POLICY IF EXISTS "Anyone can insert concierge logs" ON koreadecode.ai_concierge_logs;
DROP POLICY IF EXISTS "Anyone can read concierge logs" ON koreadecode.ai_concierge_logs;
DROP POLICY IF EXISTS "kd admin read" ON koreadecode.ai_concierge_logs;
CREATE POLICY "kd admin read" ON koreadecode.ai_concierge_logs FOR SELECT TO authenticated USING (koreadecode.is_admin());
DROP POLICY IF EXISTS "Anyone can insert logs" ON koreadecode.ai_decode_logs;
DROP POLICY IF EXISTS "Anyone can read logs" ON koreadecode.ai_decode_logs;
DROP POLICY IF EXISTS "kd admin read" ON koreadecode.ai_decode_logs;
CREATE POLICY "kd admin read" ON koreadecode.ai_decode_logs FOR SELECT TO authenticated USING (koreadecode.is_admin());
DROP POLICY IF EXISTS "Anyone can delete old rate limits" ON koreadecode.ai_rate_limits;
DROP POLICY IF EXISTS "Anyone can insert rate limits" ON koreadecode.ai_rate_limits;
DROP POLICY IF EXISTS "Anyone can read rate limits" ON koreadecode.ai_rate_limits;
DROP POLICY IF EXISTS "kd admin read" ON koreadecode.ai_rate_limits;
CREATE POLICY "kd admin read" ON koreadecode.ai_rate_limits FOR SELECT TO authenticated USING (koreadecode.is_admin());

-- ============================================================
-- 4. koreadecode 커뮤니티: 미적용 SQL 2개(scripts/community-admin.sql · community-add-boards.sql)를
--    새 구조로 적용. 운영자 = koreadecode.admins (원본은 auth 전원을 운영자로 넣었음 → 공용 auth 라 위험)
-- ============================================================
ALTER TABLE koreadecode.community_posts DROP CONSTRAINT IF EXISTS community_posts_board_slug_check;
ALTER TABLE koreadecode.community_posts ADD CONSTRAINT community_posts_board_slug_check
  CHECK (board_slug IN ('daiso','oliveyoung','skinclinic','ktx','subway','myeongdong','busan','jeju','jeonju','pharmacy','money','esim','livingalone','studyinkorea','kpop'));

CREATE OR REPLACE FUNCTION koreadecode.community_assert_moderator()
returns void language plpgsql stable security definer set search_path = '' as $$
begin
  if not koreadecode.is_admin() then
    raise exception 'Not allowed.' using errcode = '42501';
  end if;
end $$;

CREATE OR REPLACE FUNCTION koreadecode.community_admin_list(p_filter text default 'held', p_limit integer default 100)
returns json language plpgsql stable security definer set search_path = '' as $$
declare
  result json;
  lim integer := least(greatest(coalesce(p_limit, 100), 1), 300);
begin
  perform koreadecode.community_assert_moderator();
  if p_filter not in ('held', 'reported', 'recent') then
    raise exception 'Invalid filter.' using errcode = 'P0001';
  end if;
  with items as (
    select 'post'::text as type, p.id, p.id as post_id, p.board_slug, p.author_name, p.author_role,
           p.title, p.body, p.hidden, p.vote_count, p.created_at
      from koreadecode.community_posts p
    union all
    select 'comment', c.id, c.post_id, p.board_slug, c.author_name, c.author_role,
           p.title, c.body, c.hidden, c.vote_count, c.created_at
      from koreadecode.community_comments c join koreadecode.community_posts p on p.id = c.post_id
  ), counted as (
    select i.*, (select count(*) from koreadecode.community_reports r
                  where r.target_type = i.type and r.target_id = i.id)::int as reports
      from items i
  )
  select coalesce(json_agg(row_to_json(x)), '[]'::json) into result from (
    select * from counted
     where case p_filter when 'held' then hidden when 'reported' then reports > 0 else true end
     order by created_at desc
     limit lim
  ) x;
  return result;
end $$;

CREATE OR REPLACE FUNCTION koreadecode.community_admin_counts()
returns json language plpgsql stable security definer set search_path = '' as $$
begin
  perform koreadecode.community_assert_moderator();
  return json_build_object(
    'held', (select count(*) from koreadecode.community_posts where hidden)
          + (select count(*) from koreadecode.community_comments where hidden),
    'reported', (select count(distinct (target_type, target_id)) from koreadecode.community_reports),
    'posts_today', (select count(*) from koreadecode.community_posts where created_at > now() - interval '24 hours'),
    'comments_today', (select count(*) from koreadecode.community_comments where created_at > now() - interval '24 hours')
  );
end $$;

CREATE OR REPLACE FUNCTION koreadecode.community_admin_set_hidden(p_type text, p_id text, p_hidden boolean)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform koreadecode.community_assert_moderator();
  if p_type = 'post' then
    update koreadecode.community_posts set hidden = p_hidden where id = p_id;
  elsif p_type = 'comment' then
    update koreadecode.community_comments set hidden = p_hidden where id = p_id;
  else
    raise exception 'Invalid type.' using errcode = 'P0001';
  end if;
  if not found then
    raise exception 'Not found.' using errcode = 'P0002';
  end if;
  if not p_hidden then
    delete from koreadecode.community_reports where target_type = p_type and target_id = p_id;
  end if;
end $$;

CREATE OR REPLACE FUNCTION koreadecode.community_admin_delete(p_type text, p_id text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform koreadecode.community_assert_moderator();
  if p_type = 'post' then
    delete from koreadecode.community_reports where target_type = 'comment'
      and target_id in (select id from koreadecode.community_comments where post_id = p_id);
    delete from koreadecode.community_posts where id = p_id;
  elsif p_type = 'comment' then
    delete from koreadecode.community_reports where target_type = 'comment'
      and target_id in (
        with recursive t as (
          select id from koreadecode.community_comments where id = p_id
          union all
          select c.id from koreadecode.community_comments c join t on c.parent_id = t.id
        ) select id from t);
    delete from koreadecode.community_comments where id = p_id;
  else
    raise exception 'Invalid type.' using errcode = 'P0001';
  end if;
  if not found then
    raise exception 'Not found.' using errcode = 'P0002';
  end if;
  delete from koreadecode.community_reports where target_type = p_type and target_id = p_id;
end $$;

REVOKE ALL ON FUNCTION koreadecode.community_assert_moderator() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION koreadecode.community_admin_list(text, integer) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION koreadecode.community_admin_counts() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION koreadecode.community_admin_set_hidden(text, text, boolean) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION koreadecode.community_admin_delete(text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION koreadecode.community_assert_moderator() TO authenticated;
GRANT EXECUTE ON FUNCTION koreadecode.community_admin_list(text, integer) TO authenticated;
GRANT EXECUTE ON FUNCTION koreadecode.community_admin_counts() TO authenticated;
GRANT EXECUTE ON FUNCTION koreadecode.community_admin_set_hidden(text, text, boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION koreadecode.community_admin_delete(text, text) TO authenticated;

-- ============================================================
-- 5. koreabylocal: 쓰는 코드 없는 익명 직접 쓰기 정책 제거, 서버 전용 함수 실행 권한 회수
-- ============================================================
DROP POLICY IF EXISTS sub_insert ON koreabylocal.subscribers;          -- 구독은 rpc subscribe(검증 포함)로만
DROP POLICY IF EXISTS inquiries_insert ON koreabylocal.inquiries;      -- 문의는 create-inquiry-checkout 함수(service)로만
REVOKE EXECUTE ON FUNCTION koreabylocal.cleanup_old_view_logs() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION koreabylocal.increment_view_count(text, bigint) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION koreabylocal.handle_new_user() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION koreabylocal.cleanup_old_view_logs() TO service_role;
GRANT EXECUTE ON FUNCTION koreabylocal.increment_view_count(text, bigint) TO service_role;

-- 검색 경로 고정(보안 점검 경고 5개). 본문은 pg_catalog·스키마 붙은 이름만 씀
ALTER FUNCTION koreabylocal.set_updated_at() SET search_path = '';
ALTER FUNCTION koreabylocal.stays_touch_updated_at() SET search_path = '';
ALTER FUNCTION koreadecode.community_ip_hash() SET search_path = '';
ALTER FUNCTION koreadecode.community_is_spam(text) SET search_path = '';
ALTER FUNCTION koreadecode.generate_slug() SET search_path = '';

-- ============================================================
-- 6. Storage
-- ============================================================
-- images: 로그인 누구나 올리기·덮어쓰기·지우기 → 두 사이트 관리자만 (서버 변환 함수는 service_role)
DROP POLICY IF EXISTS "Authenticated upload images" ON storage.objects;
DROP POLICY IF EXISTS "Authenticated update images" ON storage.objects;
DROP POLICY IF EXISTS "Authenticated delete images" ON storage.objects;
DROP POLICY IF EXISTS "images admin insert" ON storage.objects;
CREATE POLICY "images admin insert" ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'images' AND (koreabylocal.is_admin() OR koreadecode.is_admin()));
DROP POLICY IF EXISTS "images admin update" ON storage.objects;
CREATE POLICY "images admin update" ON storage.objects FOR UPDATE TO authenticated
  USING (bucket_id = 'images' AND (koreabylocal.is_admin() OR koreadecode.is_admin()))
  WITH CHECK (bucket_id = 'images' AND (koreabylocal.is_admin() OR koreadecode.is_admin()));
DROP POLICY IF EXISTS "images admin delete" ON storage.objects;
CREATE POLICY "images admin delete" ON storage.objects FOR DELETE TO authenticated
  USING (bucket_id = 'images' AND (koreabylocal.is_admin() OR koreadecode.is_admin()));

-- product-images: 익명 아무 경로나 올리기 → 문의 첨부(ask/ 폴더)만 익명 허용, 나머지는 관리자
DROP POLICY IF EXISTS "kbl product-images insert" ON storage.objects;
DROP POLICY IF EXISTS "kbl product-images ask upload" ON storage.objects;
CREATE POLICY "kbl product-images ask upload" ON storage.objects FOR INSERT TO anon, authenticated
  WITH CHECK (bucket_id = 'product-images' AND (storage.foldername(name))[1] = 'ask');
DROP POLICY IF EXISTS "kbl product-images admin insert" ON storage.objects;
CREATE POLICY "kbl product-images admin insert" ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'product-images' AND koreabylocal.is_admin());
-- 버킷 자체에 크기·형식 제한(지금 든 파일: jpeg 72 · png 84 · pdf 1, 최대 약 4MB)
UPDATE storage.buckets SET file_size_limit = 10485760,
  allowed_mime_types = ARRAY['image/jpeg','image/png','image/gif','image/webp','image/avif','application/pdf']
 WHERE id = 'product-images';

COMMIT;
