# Deploy apps on Dokploy (B1–B10)

Legend: 👤 owner · 🤖 agent · ✅ check · 🛑 stop · ⚠️ trap. "On the server" = as root through `ssh -o BatchMode=yes <name>-vps-agent`.

Prerequisite: phases 1–5 done. The examples use a Node app; the Dokploy and Swarm settings apply to any language. Panel steps are the owner's: the agent has no Dokploy login and no API key by design.

---

## B1. Before the first app: capacity, build choice, allowlists

**Build in CI and push to GHCR (recommended, "option A").** GitHub builds the image; the VPS only downloads and runs it, so there are no RAM spikes and no frozen host. Every deploy is an immutable image tagged with its git SHA: **rolling back = set the image tag to the known-good SHA and deploy.** Env vars live in Dokploy; the image holds code only.

**Build on the VPS ("option B")** with Dokploy's GitHub App: simpler, but builds compete with production for RAM and CPU (Dokploy's own docs warn local builds can freeze a production server). Needs KVM 2 or larger, one build at a time, never at peak hours, `<SWAP_SIZE>` 4G. When installing the GitHub App choose **"Only select repositories"**. Turn auto-deploy **off** for workers. Build-time gotcha: a variable read during the build (e.g. by a `postinstall` code generator) must also be set under **build-time variables**, or the build fails.

Rough sizing (measure later in Dokploy → Monitoring):

| Process | RAM |
|---|---|
| Dokploy + its Postgres + Traefik | ~1 GB |
| Web/API container | ~300–600 MB, **×2 for a few seconds** during a start-first deploy |
| Worker container | ~200–300 MB |
| Build on the VPS (install + codegen + native modules) | ~1.5–2.5 GB, plus all CPU for minutes |

**IP allowlists:** before the first deploy, check every external service the app calls for an allowlist that would block the new server: database network restrictions, Redis allowlists, API keys restricted by IP, cloud IAM `aws:SourceIp` conditions (e.g. an email-sending user). Add `<VPS_IPV4>` (and `<VPS_IPV6>` if used).

✅ The build option is chosen, and every allowlist that needs it has the VPS IP.

---

## B2. Images from GitHub (GHCR)

- [ ] 👤 Add [`templates/github-deploy-workflow.yml`](../templates/github-deploy-workflow.yml) as `.github/workflows/deploy.yml` (set `file:` to your production Dockerfile). Leave `DOKPLOY_DEPLOY_ENABLED` unset for now. Push once.
- [ ] 👤 **GHCR read token for Dokploy:** GitHub → Settings → Developer settings → Personal access tokens → **Tokens (classic)** → name `dokploy-ghcr-pull`, **only `read:packages`**, 1-year expiry. ⚠️ GHCR doesn't accept fine-grained tokens for this; Dokploy's docs list broader scopes, but pulling needs only this one. Save it in the password manager.

Dockerfile rules that matter on the VPS:
- Run as a non-root user.
- Start the process **directly** (`CMD ["node", "dist/server.js"]`), not through `npm`/`pnpm`/`sh -c`, so SIGTERM reaches it and shutdowns are clean.
- No real credentials in the image; build steps that need a variable get a placeholder.
- Build for the VPS architecture (`linux/amd64` on Hostinger KVM).

✅ The workflow run is green, and GitHub → profile → Packages shows the image with a `<sha>` tag.

---

## B3. A web app or API behind Traefik

- [ ] 👤 Dokploy → Projects → new project → environment `production` → **Create Application**.
- [ ] 👤 **Provider = Docker:** image `ghcr.io/<owner>/<repo>:<sha>` (by SHA, never `:latest`), registry URL `ghcr.io`, username `<owner>`, password = the GHCR read token.
- [ ] 👤 **Environment:** paste **real values**. ⚠️ Variable references from other hosts (e.g. Railway's `${{shared.X}}`) are rejected with "Invalid service environment variable", and an app's env does **not** expand `${VAR}` from another Dokploy service. Never set debug or fault-injection switches in production.
- [ ] 👤 **Domains:** host `<APP_DOMAIN>`, path `/`, container port `<APP_PORT>`, HTTPS on, Let's Encrypt. This tells Traefik to route to the app; Dokploy writes the routing, gets and renews the certificate, redirects HTTP → HTTPS, and moves traffic to the new container during a deploy. **Leave Advanced → Ports empty.** The app must listen on `0.0.0.0` (its container interface), not `127.0.0.1`.
- [ ] 👤 DNS: A record `<APP_DOMAIN>` → `<VPS_IPV4>`, TTL 60 while you might still switch back to an old host.
- [ ] **Proxy trust:** exactly one proxy (Traefik) sits in front of the app, so the app trusts **one** hop (Express: `app.set("trust proxy", 1)`; other frameworks have an equivalent). Then the client IP the app sees is the visitor's (rate limiting relies on it), and a forged `X-Forwarded-For` is ignored, because Traefik replaces incoming `X-Forwarded-For` from clients it doesn't trust.
- [ ] **Health check** (Swarm Settings → Health Check): [`templates/swarm-healthcheck.json`](../templates/swarm-healthcheck.json) with `<APP_PORT>` filled in. It uses `node` because the image may not include curl; in another language use a binary that exists in the image. **Durations are nanoseconds** (30000000000 = 30 s). The `/health` route returns 200 without touching the database (a short database blip shouldn't kill containers) and is registered before the rate limiter. ⚠️ Form gotcha: [B9](#b9-dokploy-form-gotchas-and-checking-what-docker-got).
- [ ] **Update / rollback:** Dokploy's defaults (start-first, failure action rollback) are right for a web server: the new container starts next to the old one and only gets traffic once the health check passes; if it never passes, Swarm rolls back and the old one keeps serving. Stricter optional config: update [`templates/swarm-update-web.json`](../templates/swarm-update-web.json), rollback [`templates/swarm-rollback-web.json`](../templates/swarm-rollback-web.json).
- [ ] **Resources** (raw bytes, saved with the Save button inside their own card): e.g. limit `1073741824` (1 GiB), reservation `268435456` (256 MiB). A memory leak then can't eat the whole server (and take Dokploy, Traefik and its database with it). Leave room for **two** containers during a deploy.
- [ ] 👤 Deploy with plain **Deploy** (pulls the image, applies all current settings). "Deploy with clean cache" and "Rebuild" are for apps built from source.
- [ ] 👤 If a deploy webhook URL was ever visible (screenshot, chat), regenerate it: app → Deployments → ↻ next to the Webhook URL.

✅ Check what Docker actually got ([B9 command](#b9-dokploy-form-gotchas-and-checking-what-docker-got)): health test as a 4-item list, memory limit set, `update=start-first`. `curl -i https://<APP_DOMAIN>/health` → `200`.

---

## B4. A worker app (queue consumer, no web server)

- [ ] 👤 Same project, **Create Application**, provider Docker with the same image (`ghcr.io/<owner>/<repo>:<sha>`) and GHCR credentials as the web app; the command decides what runs. Env: the variables the worker reads (typically the same database and Redis URLs as the web app; paste real values).
- [ ] 👤 The settings below are on the app's **Advanced** tab (v0.30.x): Run Command, Replicas, Resources, and **Swarm Settings** (Health Check, Update Config, Rollback Config, Stop Grace Period).
- [ ] 👤 **Advanced → Run Command:** e.g. `node dist/worker.js`, Args empty. Dokploy splits it on spaces and runs it directly (no shell), so the stop signal reaches the process. ⚠️ **One space between words**, or an empty argument breaks it.
- [ ] No domain, no ports, no health check.
- [ ] **Replicas: 1.** Two replicas = two consumers.
- [ ] **Update and rollback Order: stop-first.** Dokploy's default (start-first) would run two workers side by side for a few seconds on every deploy. Update [`templates/swarm-update-worker.json`](../templates/swarm-update-worker.json), rollback [`templates/swarm-rollback-worker.json`](../templates/swarm-rollback-worker.json).
- [ ] **Stop grace period** longer than the longest job (Docker's default is 10 s before SIGKILL). In **nanoseconds**: a 5-minute job → 6 min = `360000000000`. The worker must finish its current job on SIGTERM (BullMQ: call `await worker.close()` in the SIGTERM handler) and log a clear "stopped" line. Last resort if the form and the database both fail: `docker service update --stop-grace-period 6m <service>`, then check it survives a redeploy.
- [ ] Make sure no other process consumes the same queue (e.g. the web app doesn't also start a worker in-process).
- [ ] BullMQ in code: set `concurrency` explicitly (`1` if jobs must never overlap even inside one worker). Long jobs keep their lock only while the lock renewal runs, so don't block the event loop for longer than `lockDuration` (30 s by default) or raise it; otherwise a long job is marked stalled and run a second time.
- [ ] Memory limit with headroom (e.g. 512 MiB limit, 128 MiB reservation; raise if RSS sits near the limit). Check with `docker stats --no-stream <container>` on the server.
- [ ] Make jobs idempotent: a retry after a crash can repeat side effects.

✅ On the server: `docker service inspect` ([B9](#b9-dokploy-form-gotchas-and-checking-what-docker-got)) shows `health=none … grace=6m0s update=stop-first rollback=stop-first replicas=1` and the command as a list; `docker service ls` shows the worker `1/1`; `docker service logs --tail 50 <service>` shows its "started" line; a harmless test job (enqueued the way your app normally adds jobs) is processed once. During a redeploy, `watch -n 2 docker service ps <service>` shows the old task `Shutdown` before the new one is `Running`.

Gotchas:
- ⚠️ Dokploy's Replicas field won't go below 1 (v0.30.x), so you can't create a worker "paused" with 0 replicas. Pause the queue instead.
- If a new worker fails to start, Swarm rolls back to the old image **and old env**; read the exited container's log (`docker ps -a`, `docker logs <id>`).
- Optional dry run: point the worker at a separate test Redis, start it, confirm "started", stop it and confirm "stopping" → "stopped" (proves the stop signal arrives), then restore the production env.
- ⚠️ BullMQ needs Redis `maxmemory-policy noeviction`; with eviction on, Redis may delete queue data when memory is full (B7). BullMQ's "connected workers" count is unreliable on some hosted Redis; check the worker container's own TCP connections to 6379 instead.

---

## B5. Scheduled jobs

A **Dokploy Schedule** of type *Application* runs a command inside the app's running container on a timer: it already has the code and env, so there's no second app and no extra copy of secrets.

- [ ] 👤 App → Schedules → add: cron expression **and** timezone `<SCHEDULE_TZ>` (without a timezone it's UTC), command, e.g. `node dist/jobs/refresh.js`.
- [ ] 👤 Click **Run now** once with a harmless run.

✅ The Schedules tab log shows the run succeeded (on the server: `/etc/dokploy/schedules/<schedule-app-name>/…log`), and the saved cron and timezone are what you entered. ⚠️ Reopen the schedule after saving: a weekly job has been found saved as monthly with no timezone.

If a run fails because the container was mid-deploy, click **Run now**. Make writes idempotent where reruns are possible.

---

## B6. Auto-deploy from GitHub

```
git push main → GitHub Actions builds the image → GHCR :<sha> and :main
             → POST https://<PANEL_DOMAIN>/api/application.update {applicationId, dockerImage: …:<sha>}
             → POST https://<PANEL_DOMAIN>/api/application.deploy {applicationId, title}
               (header x-api-key), web app first, then each worker, each call retried 5×
             → Dokploy pulls :<sha> with the GHCR read token → start-first swap behind the health check
```

The repo and the VPS never talk directly; they meet through GHCR and one HTTPS call.

- [ ] 👤 Create the app and **deploy once by hand** first (the image must exist in GHCR, and the app must exist in Dokploy).
- [ ] 👤 **Dokploy → Profile → API → generate an API key** (shown once; save it in the password manager). App IDs: the last part of the app's URL in Dokploy.
- [ ] 👤 **GitHub → repo → Settings → Secrets and variables → Actions:** secrets `DOKPLOY_API_KEY`, `DOKPLOY_WEB_APPLICATION_ID`, `DOKPLOY_WORKER_APPLICATION_ID` (if any); variables `DOKPLOY_URL=https://<PANEL_DOMAIN>`, then `DOKPLOY_DEPLOY_ENABLED=true` **last**. Limit production deploys to the `main` branch (the workflow does) and consider a GitHub environment with protection rules.
- [ ] 👤 **Test the full loop** with a harmless commit:

| Step | Where to check | Good looks like |
|---|---|---|
| Build | GitHub → Actions | green run |
| Image | GitHub → profile → Packages | new `<sha>` tag |
| Deploy call | log of the deploy step | both calls return JSON, no `curl: (22)` |
| Pinned | Dokploy → app → General | image field shows the new SHA |
| Deployed | Dokploy → app → Deployments | new entry titled with the short SHA |
| No downtime | `while true; do curl -s -o /dev/null -w "%{http_code}\n" https://<APP_DOMAIN>/health; sleep 1; done` during the deploy | 200 throughout, never 502 |
| New container | Dokploy → app → Logs | the app's "listening" line from the new container |

✅ Every row of the table above looks like its "Good looks like" column for one harmless commit.

If the web deploy call fails, the workflow stops, so a worker is never left on a different version. To deploy a worker by hand, set its image to the web app's current `:<sha>` and click Deploy; Deploy alone reuses the image the app is already pinned to. On a timeout, check Dokploy's Deployments tab before re-running. See the [Dokploy API reference](https://docs.dokploy.com/docs/api) for your version.

⚠️ The API key and any webhook URL are secrets. If one leaks, rotate it ([operations](operations.md#secret-rotation)).

---

## B7. Redis on the VPS (optional)

Use a managed Redis, or run it on the VPS with these rules:

- **Redis is never reachable from the internet.** One Dokploy **Compose** service from [`templates/redis-compose.yml`](../templates/redis-compose.yml), with **no `ports:` section**. Other apps reach it on the private `dokploy-network` at `<name>-redis:6379`. Both firewalls only let 80/443 in anyway.
- Password required (`--requirepass`, 64 hex characters from `openssl rand -hex 32`, generated and pasted by the owner), AOF persistence, a `--maxmemory` cap, `--maxmemory-policy noeviction` (BullMQ requires it), data on a named volume, image pinned.
- `${REDIS_PASSWORD}` only expands inside that compose file; other apps need the real value pasted into their env.
- Serverless clients (e.g. Vercel functions) never connect to Redis directly. Either put an HTTPS proxy in front of it on its own domain with a long token (e.g. Serverless Redis HTTP, which speaks the Upstash REST API), or have a server app on the VPS do the Redis work over the private network.
- Redis GUI on your computer: uncomment the `127.0.0.1:6379:6379` binding (server localhost only) and use an SSH tunnel. Never put a Redis web GUI behind a public domain.

**Host setting for Redis: `vm.overcommit_memory = 1`.** Redis saves by forking itself; with the kernel default (`0`) the fork can be refused when memory looks tight, Redis logs `Can't save in background: fork: Cannot allocate memory`, and jobs written since the last good save are at risk on a restart. Redis prints `WARNING overcommit_memory is set to 0!` at startup for this reason.

- [ ] 🤖 On the server (the line written is [`templates/sysctl-99-redis.conf`](../templates/sysctl-99-redis.conf)):

```bash
docker logs $(docker ps -q -f name=redis | head -1) 2>&1 | grep -i overcommit   # the warning, if present
echo 'vm.overcommit_memory = 1' > /etc/sysctl.d/99-redis.conf
sysctl --system >/dev/null && sysctl vm.overcommit_memory                        # expected: vm.overcommit_memory = 1
```

- [ ] 👤 Redeploy the Redis compose in Dokploy, then 🤖 re-run the `docker logs … | grep -i overcommit` line.

✅ No overcommit warning in the new Redis log; on the server `docker exec $(docker ps -q -f name=redis | head -1) redis-cli CONFIG GET maxmemory-policy` → `noeviction`; `nmap` from outside still shows 6379 filtered.

The trade-off: the setting applies to the whole host. A real memory shortage is then handled by the OOM killer instead of a failed allocation. The container memory limits (Redis `--maxmemory`, app limits in Dokploy) keep that from happening, so keep them set.

**Redis backups: decide, don't forget.** Redis data is **not** in the Dokploy S3 backup. That's fine while Redis only holds rate-limit counters and short-lived jobs (the AOF file survives restarts and redeploys, not the loss of the server). **Revisit the day Redis stores anything permanent:** then back up the volume, e.g. a Dokploy Schedule that runs `redis-cli BGSAVE` and copies `/data` to the backup bucket, and restore-test it.

---

## B8. Verify an app before it gets real traffic

- [ ] Health and TLS: `curl -i https://<APP_DOMAIN>/health` → 200; `curl -vI https://<APP_DOMAIN>/health 2>&1 | grep -E "subject|issuer|expire"` → issuer Let's Encrypt.
- [ ] `curl -I http://<APP_DOMAIN>/health` → 301/308 to HTTPS; your security headers (including HSTS from the app) present.
- [ ] Real client IP: a temporary debug route (behind an env flag) must show **your public IP**, not `172.x`/`10.x` (Docker) or the VPS IP; a forged `X-Forwarded-For` header must be ignored. Then remove the flag and redeploy.
- [ ] Rate-limit headers (e.g. `RateLimit-*`) on a public GET, and the remaining count goes down between requests (proves the limiter's store works).
- [ ] Internal routes return 401/403 without their secret.
- [ ] Functional checks with a test account: an authenticated read that hits the database, a harmless write + delete, a file upload, email delivery, any external API the app depends on.
- [ ] **Redeploy under load:** `npx autocannon -c 10 -d 120 "https://<APP_DOMAIN>/<real endpoint>"` while redeploying → zero non-2xx, zero errors. Write down peak RAM (Dokploy → Monitoring).
- [ ] **Deliberately broken deploy:** point the health check at `/health-broken` and deploy; the new container never becomes healthy, Swarm rolls back, the old one serves throughout (keep a curl loop running). Restore and redeploy.
- [ ] **Rollback by version:** deploy the previous image SHA, confirm it serves, return to the current one.
- [ ] Watch RAM/CPU in Dokploy → Monitoring for a day; raise memory limits if needed. Re-run `nmap`: only 22, 80, 443 open.

✅ Every box above passes.

---

## B9. Dokploy form gotchas, and checking what Docker got

- **Health Check → Test Commands:** each **Add Command** click makes one field, and each field becomes **one** list entry. Put `CMD` · `node` · `-e` · `fetch(…)` in **four** fields. A whole line (or JSON array) in one field is stored as one string and the check is invalid: harmless thanks to start-first (the new container never gets traffic), but it never deploys.
- **Resources** values must be saved with the Save button inside their own card.
- **Swarm Settings may not save** update config, rollback config and stop grace period (seen on v0.30.x: Docker got start-first and 10 s). **Always check what Docker actually got**, on the server:

```bash
docker service inspect <service> --format 'health={{with .Spec.TaskTemplate.ContainerSpec.Healthcheck}}{{json .Test}}{{else}}none{{end}} mem={{with .Spec.TaskTemplate.Resources}}{{with .Limits}}{{.MemoryBytes}}{{else}}none{{end}}{{else}}none{{end}} grace={{.Spec.TaskTemplate.ContainerSpec.StopGracePeriod}} update={{with .Spec.UpdateConfig}}{{.Order}}{{else}}default{{end}} rollback={{with .Spec.RollbackConfig}}{{.Order}}{{else}}default{{end}} replicas={{with .Spec.Mode.Replicated}}{{.Replicas}}{{end}} cmd={{json .Spec.TaskTemplate.ContainerSpec.Command}}'
```

The `{{with}}` wrappers keep the command working when a field is unset (a worker has no health check). Service names: `docker service ls`. Expected for a worker: `health=none mem=536870912 grace=6m0s update=stop-first rollback=stop-first replicas=1 cmd=["node","dist/worker.js"]`; for a web app: `health=["CMD","node","-e","fetch(...)"]`, a memory limit, `update=start-first`. `default` means Docker's default, which is start-first for updates.

- **Fallback with the Docker CLI** (quick, but check it survives the next Dokploy deploy, which may re-apply the saved form values): `docker service update --update-order stop-first --rollback-order stop-first --stop-grace-period 6m <service>`.

- **Writing the values into Dokploy's database** (what fixed it on v0.30.x). 🛑 Only with the owner's explicit OK for that one change, after a manual Dokploy backup. The agent first checks the real column names, then updates the one `application` row; the owner clicks **Deploy**; the agent re-runs the inspect above. Columns seen on v0.30.x: `healthCheckSwarm`, `memoryLimit`, `memoryReservation`, `updateConfigSwarm`, `rollbackConfigSwarm`, `stopGracePeriodSwarm`. The values stay editable in the UI afterwards.

```bash
PG=$(docker ps -q -f name=dokploy-postgres | head -1)
docker exec -i $PG psql -U dokploy -d dokploy -c '\d application' | grep -iE "swarm|memory|applicationId"   # confirm names first
docker exec -i $PG psql -U dokploy -d dokploy -c "UPDATE application SET \"stopGracePeriodSwarm\" = 360000000000 WHERE \"applicationId\" = '<APP_ID>';"
docker exec -i $PG psql -U dokploy -d dokploy -c "UPDATE application SET \"updateConfigSwarm\" = '{\"Parallelism\":1,\"Order\":\"stop-first\",\"FailureAction\":\"rollback\",\"Monitor\":10000000000}', \"rollbackConfigSwarm\" = '{\"Parallelism\":1,\"Order\":\"stop-first\",\"FailureAction\":\"pause\",\"Monitor\":10000000000}' WHERE \"applicationId\" = '<APP_ID>';"
```

The JSON values are the worker templates; a quoted JSON string works whether the column is `json`, `jsonb` or `text`. Expected output of each `UPDATE`: `UPDATE 1`.

---

## B10. Moving an app from another host

- Before anything, copy every env var from the old host into the password manager (not a repo file). Note builder, build and start commands, runtime version, cron jobs, peak RAM and monthly cost as a baseline. Drop host-specific variables (e.g. `RAILWAY_*`).
- Write down the known-good version (git SHA, image tag) before every risky step, and take an hPanel snapshot before risky server changes.
- Keep the old host running as the fallback. Keep the app's DNS TTL at 60 s until the old host is shut down, so switching back takes about a minute. Rehearse the switch back once.
- Move workers with **pause → drain (active jobs = 0) → stop old → start new → resume**, and confirm the old worker logged a clean stop. Two hosts must never consume the same queue at once: stopping one mid-job can leave work done but not recorded, and the retry does it again.
- Cut over clients one at a time, soak for a week or two, keep the old host for a few more weeks, test a restore (operations), then shut the old host down and rotate any secrets it held.
