# Duetoo Licensing Worker (Cloudflare Workers + D1)

Spec 051 / Spec 031 backend for:
- **7-Day Free Trial** (`POST /v1/trial/start`) — 1 trial per `host_id` & `email` (anti-reset)
- **14-Day Closed Beta** (`POST /v1/beta/activate`) — invite-code gated
- **Buy-Once Perpetual Licenses** (`POST /v1/license/activate`, `POST /v1/license/deactivate`)

## Quick Deploy
```bash
cd backend/licensing
npm install
npx wrangler d1 create duetoo-licensing-db
# Paste database_id into wrangler.toml
npx wrangler d1 execute duetoo-licensing-db --remote --file=schema.sql
npx wrangler secret put ED25519_PRIVATE_KEY_PKCS8_B64
npx wrangler deploy
```
