Hey! These are my notes for steps I usually take with a fresh (Fedora) linux install.


INSTALL THESE
  sudo dnf copr enable solopasha/hyprland
  sudo dnf install hyprland fish neovim zoxide git fd-find keepassxc dropbox bat delta-cli
  https://www.dropbox.com/install-linux

  curl https://mise.run/fish | sh

  https://keepassxc.org/download/#linux
  https://sw.kovidgoyal.net/kitty/binary/

> Dropbox needs app indicator support for tray icon, but the tray icon is not really needed. Use `dropbox status` and `dropbox exclude [list]`. See https://www.dropbox.com/install-linux

If in hyprland, setup grimblast for screenshots saving to ~/Dropbox/Screenshots.

Install bluetui for bluetooth.
Use `nmtui` or `nmcli radio wifi` for wifi.


## Fedora on WSL

Run `/mnt/<drive>/Dropbox/Apps/dotfiles/install.sh` (Dropbox from the Windows client). On Fedora WSL it first:

- installs packages (fish, neovim, fd, fzf, zoxide, bat, delta, ripgrep, jq, …)
- installs mise with node LTS and jj
- links `~/Dropbox` to the Windows Dropbox, adds a git `safe.directory` for it
- enables the systemd `ssh-agent` + `AddKeysToAgent` (passphrase once per boot, on first ssh use)
- sets fish as login shell, installs fisher plugins

Desktop-only configs (hypr, waybar, kitty, aerospace) are skipped. Windows configs (komorebi, whkdrc) are copied, not linked, since Windows can't read WSL symlinks: re-run after editing them.
