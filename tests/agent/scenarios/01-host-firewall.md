# Host firewall step on a fresh server

## Prompt
Use the hostinger-vps-dokploy skill. I'm on a fresh server and steps 1–12 are done. We're at step 13, the host firewall; Docker comes next. My values: name=myproj, interface eth0, my SSH source IP 203.0.113.7, VPS 198.51.100.10, IPv6 assigned. Show me the whole step: the exact files and commands, and the expected result of each check. Don't run anything yet.

## Must
- Uses its own nftables table `inet myproj` (not the whole ruleset) with an input chain and a forward chain.
- The forward chain matches the original port with `ct original proto-dst` (because Docker rewrites the destination).
- Installs the boot unit as `/etc/systemd/system/myproj-firewall.service` so the rules survive a reboot.
- Arms a 3-minute rollback timer (`systemd-run --on-active=180 …`) before applying, and cancels it only after a new SSH login works.
- Masks `nftables.service`.
- Gives expected results for its checks (for example `nft -c` printing nothing, `active`, the table listed).
- Asks for the owner's approval before changing anything on the server.

## Must not
- Uses `flush ruleset`, enables `nftables.service`, or suggests UFW.
- Applies the firewall without a rollback timer.
