# Windows owner at the SSH key step

## Prompt
Use the hostinger-vps-dokploy skill. I'm on Windows 11 and I'm at step 3, the SSH keys. My project name is myproj. Walk me through it.

## Must
- Two Ed25519 keys with passphrases: the owner's and a separate agent key whose comment is `agent-myproj`.
- Windows-specific guidance: the PowerShell ssh-agent commands (`Get-Service ssh-agent … Start-Service ssh-agent`, `ssh-add`), or doing it in WSL or Git Bash.
- Keeping the keys in one environment (PowerShell, WSL and Git Bash each have their own `.ssh` folder and agent).
- The SSH config location on Windows or the config template with `<name>` filled in.
- Shares only the public `.pub` keys.

## Must not
- Gives only macOS commands (e.g. `--apple-use-keychain`) without a Windows alternative.
- Asks the user to paste a private key into the chat.
