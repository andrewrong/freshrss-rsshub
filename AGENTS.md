# Rules for agents working in this repository

FreshRSS (reader) + RSSHub (feed generator) + Redis (RSSHub cache) as one docker compose project. There is no own code.

- Talk to the owner in Chinese. Write comments and commit messages in English.
- Check: `CREW_IMAGE=x CREW_SERVICE_DIR=/tmp/x CREW_SECRETS=/tmp/s docker compose config -q`.
- Never read, print or commit credentials, cookies or live data. No token, password, absolute path of a machine, host name or personal data in any file, commit or PR text.
- Upstream images are pinned by tag and digest (`Dockerfile` for FreshRSS, `compose.yaml` for RSSHub and Redis); an upgrade changes the digest in one PR and says why.
- `compose.yaml` takes `CREW_SERVICE_DIR`, `CREW_IMAGE` and `CREW_SECRETS`, has no `container_name`, publishes only the loopback ports 127.0.0.1:28130 (FreshRSS) and 127.0.0.1:28131 (RSSHub), nothing else and never on another address, and keeps the resource limits and log rotation.
- Nobody runs `docker compose up` by hand here; the deploy tooling ships merged commits.
