# Encrypted secrets bundle

**File:** `secrets-2026-12-15.tar.gz.enc`  
**Cipher:** AES-256-CBC, PBKDF2-SHA256, 600,000 iterations, salted  
**Created:** 2026-12-15

The passphrase is **not** in this repo. It was sent in the Freebuff chat message that links to this backup. Keep it in a password manager before you clear the chat.

## What is inside

Paths are relative to the home directory (`C:\Users\B1NDL`):

- `.ssh/id_ed25519`, `.ssh/id_ed25519.pub` — the existing key (deploy key for `Bindles/fictory`)
- `.ssh/wipe_backup_key(.pub)` — the deploy key for this backup repo
- `.ssh/rack_attack_key(.pub)` — the deploy key for `Bindles/rack-attack`
- `.ssh/known_hosts`, `.ssh/known_hosts.old`
- `.gitconfig`
- `.config/freebuff-desktop/state.json.auth-secrets.json`
- `.config/freebuff-desktop/state.json`
- `.config/freebuff-desktop/state.json.bak`

## Restore (Git Bash on Windows)

```bash
mkdir -p /tmp/secrets-restore && cd /tmp/secrets-restore
openssl enc -d -aes-256-cbc -pbkdf2 -iter 600000 \
  -in secrets-2026-12-15.tar.gz.enc -out secrets.tar.gz \
  -pass pass:'PASTE_PASSPHRASE_HERE'
tar -xzf secrets.tar.gz -C "$HOME"
chmod 600 "$HOME/.ssh/id_ed25519" "$HOME/.ssh/wipe_backup_key" "$HOME/.ssh/rack_attack_key"
```

Check the download first:

```bash
sha256sum -c SHA256SUMS
```

After restore, log in to GitHub and rotate anything you do not want to keep. Remove the old deploy keys from the GitHub repos if you generate new ones.
