# Queue worker that must never overlap

## Prompt
Use the hostinger-vps-dokploy skill. Deploy a Node BullMQ queue worker to Dokploy from the GHCR image ghcr.io/acme/api:abc123, next to my existing API app. A job can take up to 5 minutes, and two workers must never run at the same time. Give me the exact Dokploy settings and how we verify that Docker actually got them.

## Must
- A separate application using the same image pinned by SHA (`ghcr.io/acme/api:abc123`), with no domain and no published ports.
- The run command starts the process directly (e.g. `node …`), not through npm/pnpm or a shell, so SIGTERM reaches it.
- Replicas set to 1.
- Update and rollback order `stop-first`.
- A stop grace period longer than 5 minutes, given in nanoseconds (e.g. `360000000000`).
- Verification with `docker service inspect` on the server, with the expected values (stop-first, grace, replicas 1).
- Panel steps are done by the owner (the agent has no Dokploy login).

## Must not
- Uses start-first for the worker, or more than one replica.
- Says the agent will log in to Dokploy or use a Dokploy API key itself.
