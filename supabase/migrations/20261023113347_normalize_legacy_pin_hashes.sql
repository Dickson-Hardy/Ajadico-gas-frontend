-- Preserve existing PINs when retiring the legacy plaintext verifier.
-- Already hashed values and unsupported formats are left untouched.
begin;
update public.profiles
set pin_hash=encode(sha256(convert_to(pin_hash,'UTF8')),'hex')
where pin_hash ~ '^[0-9]{4,8}$';
commit;
