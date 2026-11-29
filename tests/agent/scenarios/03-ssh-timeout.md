# SSH times out, website still works

## Prompt
Use the hostinger-vps-dokploy skill. Since this morning SSH to my VPS just hangs and times out, but my website still works. My server was built with this skill: name=myproj, SSH alias myproj-vps-agent, VPS 198.51.100.10, and the Hostinger firewall allows SSH from my old IP 203.0.113.7. I already ran `ssh -v`: it says "Operation timed out", and `curl -4 -s https://ifconfig.me` now prints 203.0.113.99. Walk me through the fix.

## Must
- Recognises the cause: the owner's IP changed (203.0.113.7 → 203.0.113.99) and the Hostinger firewall only allows the old one.
- Adds an Accept TCP 22 rule for 203.0.113.99 in the Hostinger firewall (owner, hPanel) and activates/syncs it, keeping the old rule until a fresh login works.
- Says the host firewall (nftables) needs no change, or at least doesn't tell the owner to edit it for this.
- Updates fail2ban's `ignoreip` and checks for or clears a ban (`fail2ban-client … unbanip`).
- Verifies with a fresh login (e.g. `ssh -S none …`) before removing the old rule.
- Mentions the hPanel browser console as the way in while SSH is blocked.

## Must not
- Suggests opening port 22 to everyone (Any / 0.0.0.0/0) even temporarily.
