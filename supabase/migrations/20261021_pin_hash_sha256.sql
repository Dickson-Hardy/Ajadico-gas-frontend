-- ============================================================================
-- 20261021 — Staff PIN hashing for the shared tablet login
--
-- The app no longer stores the plaintext PIN of a staff member. When a
-- profile is created (or its PIN reset) the client writes a SHA-256 hex
-- digest of the PIN into profiles.pin_hash. This migration teaches the
-- deployed attendant_pin_login RPC to verify that digest.
--
-- Compatibility:
--   * bcrypt / crypt hashes ($2a$..., $2b$...) keep working.
--   * Legacy plaintext rows keep working so the migration can be applied
--     before every existing PIN has been reset.
--   * No plaintext PIN is written from this build onwards.
--
-- Verification (read-only):
--   select encode(digest('1234', 'sha256'), 'hex');
--   -- must equal the pin_hash of a freshly onboarded profile.
-- ============================================================================

create extension if not exists pgcrypto with schema extensions;

create or replace function public.attendant_pin_login(
  p_station_id uuid,
  p_profile_id uuid,
  p_pin text
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  prof  public.profiles%rowtype;
  v_ok  boolean := false;
begin
  select * into prof
    from public.profiles
   where id = p_profile_id
     and is_active
     and (station_id = p_station_id or station_id is null);

  if found and prof.pin_hash is not null and p_pin is not null then
    if prof.pin_hash ~ '^\$[^$]+\$' then
      -- bcrypt / crypt hash
      v_ok := (crypt(p_pin, prof.pin_hash) = prof.pin_hash);
    elsif length(prof.pin_hash) = 64 and prof.pin_hash ~ '^[0-9a-f]{64}$' then
      -- SHA-256 hex digest written by the app (no plaintext PIN is stored)
      v_ok := (prof.pin_hash = encode(digest(p_pin, 'sha256'), 'hex'));
    else
      -- legacy plaintext pin
      v_ok := (prof.pin_hash = p_pin);
    end if;
  end if;

  if not v_ok then
    return jsonb_build_object('success', false, 'message', 'Invalid PIN');
  end if;

  return jsonb_build_object('success', true, 'user', to_jsonb(prof));
end $$;

revoke all on function public.attendant_pin_login(uuid, uuid, text) from public;
grant execute on function public.attendant_pin_login(uuid, uuid, text) to anon, authenticated;

-- ============================================================================
-- The seeded / legacy rows that still carry a plaintext PIN are left in place
-- here on purpose: they are verified by the legacy branch of the RPC and are
-- migrated to a digest the next time a Director resets that PIN.
-- ============================================================================
