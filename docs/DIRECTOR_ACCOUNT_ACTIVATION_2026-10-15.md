# Director account provisioning — 15 October 2026

Company intended for onboarding: AJADICO NIGERIA LIMITED.

Following explicit approval, the existing active director profile for Dickson Hardy (Managing Director) was linked to an Auth account for `abawulor@gmail.com` in the gasstation production project (`haeakygzrnrjwphmhlkp`).

## Verified result

- Auth user created: `ed3458ad-0232-4647-b897-59e8d3a3b75c`.
- Existing business profile retained: `52a21ba6-336a-45df-b791-202c0ec3d5ed`.
- Mapping re-read and verified after the update.
- Selected existing profile fields were verified unchanged. Only `auth_user_id` was patched; business records were not rewritten.
- No password was set and email confirmation was not bypassed.
- A normal email OTP request for the approved email, with account creation disabled, was accepted by Auth. Actual email delivery was not verified.

## User verification still required

Open the live-backend APK, select Management, use the approved email, and enter the code received by email. A fresh code can be requested from the APK if needed. Do not share that code in chat.

At provisioning time the email was unconfirmed. Successful email verification and a real APK sign-in have not yet been observed. The email template's presentation of an entered code has not been verified. If only a link arrives or no email arrives, the email template/delivery configuration must be checked; do not bypass email verification.

After successful management authentication, the director should reach Company Setup. Company details and station configuration still need to be completed there; this account-link operation did not populate them.

This verifies account provisioning, not overall production readiness, tablet enrollment, or end-to-end onboarding acceptance. No APK rebuild or schema migration was performed for this activation.

## Additional director login — 15 October 2026

The user explicitly approved a separate company-wide director login for `dicksonhardy7@gmail.com`, while keeping `abawulor@gmail.com` active.

- Auth user created: `5f2ffa72-04e7-48c1-ae42-38f6db9a5e8d`.
- Separate profile created: `066d3802-4c2e-4d1d-a05b-b21b5b6b2ec2`.
- Profile display name: Dickson Hardy (alternate); active director with no station restriction.
- Auth-to-profile mapping re-read and verified. Original director profile fields and mapping re-read and verified unchanged.
- Email remains unconfirmed; no Auth password was set and verification was not bypassed.
- The schema requires `pin_hash`. A cryptographically random, unshared SHA-256 sentinel was supplied instead of assigning a usable numeric staff PIN. This does not repair the separate legacy PIN/API security limitations.
- The normal OTP request was rejected with HTTP 429, `over_email_send_rate_limit` (`email rate limit exceeded`). No verification email delivery is claimed for this second login. Email sender capacity/configuration needs attention or the user must retry after the backend limit resets. No repeated send attempts were made.
- Actual APK sign-in and Company Setup access remain unverified until the user successfully verifies the email.

Provisioning followed the Supabase database guidance: separate unique Auth mappings were preserved and no existing business-profile identifiers were reassigned.
