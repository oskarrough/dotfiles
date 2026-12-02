#!/bin/bash

# Exit on errors
set -e

# Dropbox sits at a different path per machine: never hardcode DOTFILES (resolve it here) and re-run to repoint symlinks.
# pwd -P: link the physical path, so links into the Windows profile resolve from Windows too.
DOTFILES="$(cd "$(dirname "$0")" && pwd -P)"

# Keep output scannable: render $HOME as ~. (case form: bash 5.3's ${1/#pat/rep} is broken)
short() { case "$1" in "$HOME"|"$HOME"/*) printf '~%s' "${1#"$HOME"}";; *) printf '%s' "$1";; esac; }

# Colour only when writing to a terminal.
if [[ -t 1 ]]; then
    BOLD=$'\033[1m'
    RED=$'\033[31m'; GREEN=$'\033[32m'; CYAN=$'\033[36m'; RESET=$'\033[0m'
else
    BOLD=; RED=; GREEN=; CYAN=; RESET=
fi

# Unified diff of live ($2) vs repo ($1): '- live', '+ repo', labelled and coloured.
render_diff() {
    diff -u -L "live: $(short "$2")" -L "repo: $(short "$1")" "$2" "$1" | sed -E \
        -e "s/^(---|\+\+\+).*/${BOLD}&${RESET}/" \
        -e "s/^@@.*/${CYAN}&${RESET}/" \
        -e "s/^\+[^+].*/${GREEN}&${RESET}/" \
        -e "s/^-[^-].*/${RED}&${RESET}/"
}

IS_WSL=; [[ -n "${WSL_DISTRO_NAME:-}" ]] && IS_WSL=1
IS_FEDORA=; grep -qx 'ID=fedora' /etc/os-release 2>/dev/null && IS_FEDORA=1

step() { printf '\n%s\n' "${BOLD}== $1${RESET}"; }

# Fedora on WSL: install packages and tools first, so one run sets up a fresh distro. Safe to re-run.
bootstrap_fedora_wsl() {
    # Dotfiles live at <Dropbox>/Apps/dotfiles; derive the Windows Dropbox path from that.
    local dropbox
    dropbox="$(cd "$DOTFILES/../.." && pwd -P)"

    step "packages"
    # gawk: the mise installer needs it.
    sudo dnf install -y fish neovim git gawk jq ripgrep fd-find fzf zoxide bat git-delta unzip

    step "mise: node, jj"
    [[ -x "$HOME/.local/bin/mise" ]] || curl -fsSL https://mise.run | sh
    "$HOME/.local/bin/mise" use -g node@lts jj@latest

    step "Dropbox"
    # config.fish falls back to ~/Dropbox when there is no Linux Dropbox client.
    if [[ -e "$HOME/Dropbox" || -L "$HOME/Dropbox" ]]; then
        echo "ok: ~/Dropbox"
    else
        ln -s "$dropbox" "$HOME/Dropbox"
        echo "link: ~/Dropbox -> $dropbox"
    fi

    step "git"
    # Windows-mounted files have another owner, so git refuses them without this.
    # Machine-local XDG git config, so the shared ~/.gitconfig stays portable.
    if git config --file "$HOME/.config/git/config" --get-all safe.directory 2>/dev/null | grep -qxF "$dropbox/*"; then
        echo "ok: safe.directory"
    else
        mkdir -p "$HOME/.config/git"
        git config --file "$HOME/.config/git/config" --add safe.directory "$dropbox/*"
        echo "safe.directory: $dropbox/*"
    fi

    step "ssh-agent"
    # systemd user agent + AddKeysToAgent: passphrase asked once on first ssh use, never at shell start.
    systemctl --user enable --now ssh-agent.socket
    mkdir -p "$HOME/.ssh" && chmod 700 "$HOME/.ssh"
    if grep -qi '^ *AddKeysToAgent' "$HOME/.ssh/config" 2>/dev/null; then
        echo "ok: AddKeysToAgent"
    else
        printf '\nHost *\n    AddKeysToAgent yes\n' >> "$HOME/.ssh/config"
        chmod 600 "$HOME/.ssh/config"
        echo "ssh config: AddKeysToAgent yes"
    fi

    step "login shell"
    if [[ "$(getent passwd "$USER" | cut -d: -f7)" == /usr/bin/fish ]]; then
        echo "ok: fish"
    else
        sudo usermod -s /usr/bin/fish "$USER"
        echo "login shell: fish (open a new terminal)"
    fi

    step "link configs"
}

# Desktop-only configs, skipped on WSL.
is_desktop_only() {
    case "$1" in aerospace/*|hypr/*|waybar/*|kitty/*) return 0;; *) return 1;; esac
}

if [[ -n "$IS_WSL" && -n "$IS_FEDORA" ]]; then
    bootstrap_fedora_wsl
fi

# Source paths are relative to $DOTFILES; targets are absolute.
LINKS=(
    "aerospace/aerospace.toml:$HOME/.config/aerospace/aerospace.toml"
    "fish/config.fish:$HOME/.config/fish/config.fish"
    "fish/functions/bb.fish:$HOME/.config/fish/functions/bb.fish"
    "fish/conf.d/fish_mode_prompt.fish:$HOME/.config/fish/conf.d/fish_mode_prompt.fish"
    "fish/fish_plugins:$HOME/.config/fish/fish_plugins"
    "git/.gitconfig:$HOME/.gitconfig"
    "herdr/config.toml:$HOME/.config/herdr/config.toml"
    "hypr/hyprland.lua:$HOME/.config/hypr/hyprland.lua"
    "kitty/kitty.conf:$HOME/.config/kitty/kitty.conf"
    "kitty/current-theme.conf:$HOME/.config/kitty/current-theme.conf"
    "nvim/init.lua:$HOME/.config/nvim/init.lua"
    "tmux/tmux.conf:$HOME/.tmux.conf"
    "vim/.vimrc:$HOME/.vimrc"
    "emacs/init.el:$HOME/.config/emacs/init.el"
    "waybar/config.jsonc:$HOME/.config/waybar/config.jsonc"
    "waybar/style.css:$HOME/.config/waybar/style.css"
    "jj/config.toml:$HOME/.config/jj/config.toml"
    "omp/config.yml:$HOME/.omp/agent/config.yml"
    "bb/theme/oskar/theme.css:$HOME/.bb/theme/oskar/theme.css"
    "pi/settings.json:$HOME/.pi/agent/settings.json"
)

# The shared agent prompt lives in the notes vault, which sits beside Dropbox's Apps, or at ~/sites/notes on hetzner.
for vault in "$DOTFILES/../../Notes" "$HOME/sites/notes"; do
    if [[ -f "$vault/prompts/global-agents.md" ]]; then
        prompt="$(cd "$vault" && pwd -P)/prompts/global-agents.md"
        LINKS+=(
            "$prompt:$HOME/.claude/CLAUDE.md"
            "$prompt:$HOME/.codex/AGENTS.md"
            "$prompt:$HOME/.pi/agent/AGENTS.md"
        )
        break
    fi
done
[[ -n "${prompt:-}" ]] || echo "skip: global-agents.md (no notes vault found)"

WINDOWS_COPIES=()

# Add Windows configs only when WSL can resolve the Windows user profile.
if [[ -n "${WSL_DISTRO_NAME:-}" ]] && command -v powershell.exe >/dev/null 2>&1 && command -v wslpath >/dev/null 2>&1; then
    if windows_profile_win="$(powershell.exe -NoProfile -Command '[Environment]::GetFolderPath("UserProfile")' 2>/dev/null)"; then
        windows_profile_win="${windows_profile_win//$'\r'/}"
        windows_profile="$(wslpath "$windows_profile_win")"
        # Copied, not linked: Windows cannot read symlinks made from WSL. Re-run after editing them.
        WINDOWS_COPIES=(
            "komorebi/komorebi.json:$windows_profile/.config/komorebi/komorebi.json"
            "komorebi/komorebi.bar.json:$windows_profile/.config/komorebi/komorebi.bar.json"
            "whkdrc:$windows_profile/.config/whkdrc"
        )
    else
        echo "skip: Windows configs (could not resolve Windows profile)"
    fi
fi

next_backup_path() {
    local destination="$1"
    local backup="${destination}.bak"
    local number=1

    while [[ -e "$backup" || -L "$backup" ]]; do
        backup="${destination}.bak.${number}"
        ((number += 1))
    done

    printf '%s\n' "$backup"
}

link_config() {
    local relative_source="$1"
    local destination="$2"
    local source="$DOTFILES/$relative_source"
    [[ "$relative_source" == /* ]] && source="$relative_source"
    local temporary="${destination}.dotfiles.$$"
    local backup=""
    local old_target=""

    if [[ ! -e "$source" ]]; then
        echo "skip: $relative_source (not found)"
        return
    fi

    if ! mkdir -p "$(dirname "$destination")" 2>/dev/null; then
        echo "skip: $relative_source (target dir unavailable: $(short "$(dirname "$destination")"))"
        return
    fi

    rm -f "$temporary"
    ln -s "$source" "$temporary"

    # Existing real file that differs from ours: show it, require confirmation.
    if [[ -f "$destination" && ! -L "$destination" ]] && ! cmp -s "$source" "$destination"; then
        printf '\n%s\n' "${BOLD}── $relative_source differs from $(short "$destination")${RESET}"
        render_diff "$source" "$destination"
        printf '\n  replace %s? [y/N] ' "$(short "$destination")"
        read -r reply || reply=""
        printf '\n'
        if [[ ! "$reply" =~ ^[Yy]$ ]]; then
            rm -f "$temporary"
            echo "skip: $relative_source (kept existing file)"
            return
        fi
    fi

    if [[ -L "$destination" ]]; then
        old_target="$(readlink "$destination")"
        rm "$destination"
    elif [[ -e "$destination" ]]; then
        if cmp -s "$source" "$destination"; then
            rm "$destination"
        else
            backup="$(next_backup_path "$destination")"
            mv "$destination" "$backup"
            echo "backup: $(short "$destination") -> $(short "$backup")"
        fi
    fi

    if ! mv "$temporary" "$destination"; then
        rm -f "$temporary"
        if [[ -n "$backup" ]]; then
            mv "$backup" "$destination"
        elif [[ -n "$old_target" ]]; then
            ln -s "$old_target" "$destination"
        fi
        return 1
    fi

    echo "link: $relative_source -> $(short "$destination")"
}

for link in "${LINKS[@]}"; do
    if [[ -n "$IS_WSL" ]] && is_desktop_only "${link%%:*}"; then
        echo "skip: ${link%%:*} (desktop only)"
        continue
    fi
    link_config "${link%%:*}" "${link#*:}"
done

# Copy a file into the Windows profile; confirm first if the live copy has local changes.
copy_config() {
    local relative_source="$1"
    local destination="$2"
    local source="$DOTFILES/$relative_source"

    if [[ ! -e "$source" ]]; then
        echo "skip: $relative_source (not found)"
        return
    fi
    mkdir -p "$(dirname "$destination")"

    # Earlier runs left WSL symlinks here, which Windows cannot read: replace them.
    [[ -L "$destination" ]] && rm "$destination"

    if [[ -f "$destination" ]]; then
        if cmp -s "$source" "$destination"; then
            echo "ok: $relative_source (copy up to date)"
            return
        fi
        printf '\n%s\n' "${BOLD}── $relative_source differs from $(short "$destination")${RESET}"
        render_diff "$source" "$destination"
        printf '\n  overwrite %s? [y/N] ' "$(short "$destination")"
        read -r reply || reply=""
        printf '\n'
        if [[ ! "$reply" =~ ^[Yy]$ ]]; then
            echo "skip: $relative_source (kept existing file)"
            return
        fi
    fi

    cp "$source" "$destination"
    echo "copy: $relative_source -> $(short "$destination")"
}

for copy in "${WINDOWS_COPIES[@]}"; do
    copy_config "${copy%%:*}" "${copy#*:}"
done

# Install fish plugins from the linked fish_plugins (fisher + hydro).
if [[ -n "$IS_WSL" && -n "$IS_FEDORA" ]]; then
    step "fish plugins"
    fish -c 'type -q fisher; or curl -fsSL https://raw.githubusercontent.com/jorgebucaran/fisher/main/functions/fisher.fish | source; fisher update'
fi

# Restore GNOME keybindings when dconf is available.
if command -v dconf &> /dev/null; then
    dconf load /org/gnome/settings-daemon/plugins/media-keys/ < "$DOTFILES/gnome/gnome-media-keys.dconf"
    dconf load /org/gnome/desktop/wm/keybindings/ < "$DOTFILES/gnome/gnome-wm-keys.dconf"
    echo "dconf: GNOME keybindings restored"
fi

echo "done."
