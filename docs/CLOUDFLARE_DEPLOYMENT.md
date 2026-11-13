# Cloudflare Pages Deployment Guide

This guide details how to deploy the Ajadico Gas operational web app to Cloudflare Pages for testing and staging.

## 1. Cloudflare Pages Configuration

The repository includes the required Cloudflare Pages configuration files in `web/` which are automatically bundled into `build/web`:

- **`web/_redirects`**: Enforces Single Page Application (SPA) routing so direct URL hits and refreshes route to `index.html`:
  ```
  /* /index.html 200
  ```
- **`web/_headers`**: Enforces strict security and cache headers:
  ```
  /*
    X-Content-Type-Options: nosniff
    X-Frame-Options: DENY
    Referrer-Policy: no-referrer
    Permissions-Policy: camera=(self), microphone=(), geolocation=()

  /
    Cache-Control: no-store

  /index.html
    Cache-Control: no-store

  /flutter_bootstrap.js
    Cache-Control: no-cache

  /main.dart.js
    Cache-Control: no-cache
  ```

---

## 2. Deployment Method A: Instant Direct Deploy via Wrangler (Recommended for Quick Testing)

You can deploy the compiled `build/web` bundle directly from your terminal using Cloudflare's `wrangler` CLI without configuring Git CI/CD.

### Step 1: Compile the Web Bundle with Backend Credentials
```powershell
$env:Path = "C:\Users\NEWUSER\AppData\Local\flutter\bin;" + $env:Path

flutter build web --release --no-pub `
  --dart-define=SUPABASE_URL="https://your-project.supabase.co" `
  --dart-define=SUPABASE_ANON_KEY="your-supabase-publishable-anon-key"
```

### Step 2: Deploy to Cloudflare Pages
```powershell
npx wrangler pages deploy build/web --project-name=ajadico-gas
```

* On first run, Wrangler will launch your browser for a 1-click Cloudflare authentication.
* Once uploaded, Cloudflare gives you an instant live URL:
  `https://ajadico-gas.pages.dev` (and preview URLs for every deployment).

---

## 3. Deployment Method B: Git-Connected Cloudflare Pages (Continuous Deployment)

If you connect your GitHub/GitLab repository to Cloudflare:

1. In the **Cloudflare Dashboard**, navigate to:
   **Workers & Pages** > **Create application** > **Pages** > **Connect to Git**.
2. Select this repository.
3. Configure the build settings:
   - **Framework preset**: `None`
   - **Build command**: `bash scripts/build_web.sh`
   - **Build output directory**: `build/web`
4. Under **Environment variables (Advanced)**, add:
   - `SUPABASE_URL`: `https://your-project.supabase.co`
   - `SUPABASE_ANON_KEY`: `your-supabase-publishable-anon-key`
5. Click **Save and Deploy**. Cloudflare will automatically build and publish on every Git push.

---

## 4. Local Web Smoke Testing

Before deploying, you can preview the production bundle locally:

```powershell
python -m http.server 8765 --bind 127.0.0.1 --directory build/web
```
Navigate to `http://127.0.0.1:8765` in your browser.
