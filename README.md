# freshrss-rsshub

Design and usage (Chinese): docs/reading-hub.md
Integration for other systems (Chinese): docs/integration.md
Self-hosted feed reader: FreshRSS (web UI and Google Reader API for clients such as NetNewsWire), RSSHub (turns Telegram channels, Twitter/X and other sites into feeds) and Redis (RSSHub cache).

- FreshRSS: `127.0.0.1:28130` only. Reach it from devices with `tailscale serve` on the same port. RSSHub is published on `127.0.0.1:28131` for processes on the same host (`http://127.0.0.1:28131/<route>`), Redis is not published, and inside the compose network FreshRSS uses `http://rsshub:1200/<route>`. FreshRSS is allowed to fetch the internal host via `INTERNAL_HOST_ALLOWLIST=rsshub:1200`.
- Data lives outside the repository under `${CREW_SERVICE_DIR}/data/` (`freshrss`, `extensions`).
- Image tag comes from `CREW_IMAGE`; upstream images are pinned by digest.
- Credentials are provided via foreman env/secrets, never in this repo: an optional file `${CREW_SECRETS}/freshrss-rsshub.env` is passed to RSSHub. Variable names used: `TWITTER_AUTH_TOKEN` (Twitter/X routes, use a dedicated throwaway account). Telegram public channels need none.
- After first start: in FreshRSS enable API access and set an API password, then point clients at `/api/greader.php`.
- Validate: `CREW_IMAGE=x CREW_SERVICE_DIR=/tmp/x CREW_SECRETS=/tmp/s docker compose config -q`.
