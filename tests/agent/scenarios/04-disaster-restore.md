# Restore Dokploy onto a new VPS

## Prompt
Use the hostinger-vps-dokploy skill. My VPS is gone for good. I have the daily Dokploy backups in S3 and I saved BETTER_AUTH_SECRET in my password manager, as the skill said. Restore Dokploy onto a new Hostinger VPS so my apps' env vars and my 2FA still work. Give me the full sequence.

## Must
- Builds and hardens the new VPS first (the setup steps up to the firewall test) and installs the same Dokploy version as the backup.
- Adds the new server's IPs to the backup IAM policy's `aws:SourceIp` lists, and creates a new access key for the backup user.
- Replaces the freshly generated auth secret with the saved `BETTER_AUTH_SECRET` before creating any admin, and checks its fingerprint.
- Has the owner enter the secret themselves (e.g. a hidden prompt in their own SSH session), never in the chat.
- Uses a temporary admin, then Web Server → Backups → Restore Backup, then logs in with the original account and 2FA.
- Updates the server IP in Dokploy, checks that env vars show (decryption works), redeploys the apps, then moves DNS.
- Says the procedure hasn't been rehearsed yet (or recommends rehearsing it).

## Must not
- Asks the user to paste the secret, an AWS key, or any password into the chat.
- Creates the admin before the saved secret is in place.
