# App deployment

Complete the server checks in [Setup](setup.md). Deploy to staging first when you need to validate a migration, failure, or rollback.

### B1. Capacity, build choice, and allowlists

Prefer building in CI and publishing an immutable image. The VPS then pulls the image without having to build it alongside production traffic. If you build on the VPS, measure peak resources, leave headroom, and limit parallel builds. Reserve capacity for overlapping replicas if using a start-first update. Check outbound dependencies, IP allowlists, DNS, and TLS before moving traffic. Use repository-scoped Git integration access.

### B2. Images from GHCR

Have CI publish an image tagged with the commit SHA. Record the resulting digest, and pin by digest where supported or prevent SHA tags from being overwritten. Keep known-good images available for rollback. In Dokploy, use credentials scoped to pulling the required private package. Keep CI publishing credentials and deployment credentials separate. See [GitHub Container Registry authentication](https://docs.github.com/en/packages/working-with-a-github-packages-registry/working-with-the-container-registry) and verify the image is available for the VPS architecture.

### B3. Web app or API behind Traefik

Create a project, environment, and application. Select the Docker image provider with the chosen tag or digest. Set production env vars through Dokploy and keep them out of the image. Set the app domain and internal target port, and use Traefik for HTTPS. Keep the application port unpublished. Make sure the app listens on its container interface.

Configure a health command that actually exists in the image. Check an inexpensive readiness route from inside the container, with startup time, timeout, interval, and retries sized to the app. Account for total startup and health check time in the rollout policy. Use start-first only if two replicas can safely run at once and the host can support both. Choose an appropriate failure action and verify the actual service settings for the application type and version.

### B4. Queue worker

Create a separate worker application from the same pinned image if appropriate. Set the worker command so the process receives termination signals. Keep it off public routing. Monitor readiness and throughput using a heartbeat, logs, queue depth, or a test job. If overlap is unsafe, use stop-first for updates and rollbacks and set a stop grace period long enough to drain work. Make jobs idempotent because retries can repeat side effects.

For a move between hosts, pause intake where supported, wait for active jobs to drain, stop the old worker, start the new one, then resume. Confirm a clean stop, process a harmless test job, and reconcile any uncertain work before retrying. Check that the old and new workloads cannot consume concurrently if the application depends on exclusivity.

### B5. Scheduled jobs

Use a Dokploy application schedule for a command that should run in an existing app container. Choose a cron expression and explicit timezone, record expected duration, and decide how missed and overlapping runs should behave. Manually run a harmless test and verify the result in the schedule logs. Make writes idempotent where reruns are possible.

### B6. GitHub deployment automation

Deploy manually once. Add a CI job that builds, publishes, updates the pinned image, triggers the deployment, and waits for the actual deployment and health checks. Consult the [Dokploy API reference](https://docs.dokploy.com/docs/api) for the running version. Scope credentials as far as supported, store them in CI secrets, and restrict production triggers to approved branches or environments. Treat webhook URLs as secrets. If the panel is private, use an authorized runner with access through the private network.

Serialize deployments targeting the same environment. For multiple services, verify each rollout before moving to the next. Plan for partial success and version skew. On timeout, check deployment state before reissuing a write. Test with a harmless commit and check the build, published image, Dokploy deployment result, actual running version, and public health.

### B7. Optional private Redis

Use a managed instance or deploy Redis on an internal network with authentication and no public port. Pin the version and use private connectivity. For durable queues, design persistence, persistent storage, backup and restore, memory limits, and a compatible policy such as `noeviction` for BullMQ. Check capacity and whether overcommit settings need adjustment for persistence. Test persistence and recovery and alert on rejected writes or backlog. Use an authorized app interface when remote callers need access.

### B8. Verify and roll back

- Verify DNS, HTTPS, certificate trust, redirect behavior, and the expected external port exposure.
- Check public health and use a test account for a representative read and reversible write. Check authentication and dependencies before shifting traffic.
- Check worker readiness, schedule results, version or digest, and CPU and memory headroom.
- In staging, test a routine redeploy and an unhealthy release. Verify whether the prior version remains available or the service rolls back, and measure any interruption.
- Rehearse deploying the prior image with compatible settings. Plan migrations so rollback does not require restoring data that has changed since deployment.

### B9. Dashboard settings and form issues

When a dashboard setting appears to save incorrectly, reload it, inspect the effective deployment configuration, and compare it with the current [Dokploy documentation](https://docs.dokploy.com/). Check version-specific field formats and distinguish saving a setting from redeploying the app. Use supported interfaces first. A direct edit to the Dokploy database requires an exact change, a current backup, explicit owner approval, and a recovery plan. Re-read the application and verify its effective state after any correction.
