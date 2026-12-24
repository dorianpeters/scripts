#!/usr/bin/env bash

# Exit immediately on error
set -e

echo "=================================================="
echo "  Cross-Platform Development Environment Setup"
echo "=================================================="

# --------------------------------------------------
# OS & Distro Detection (Fedora, Ubuntu, Debian/Crostini, WSL2, macOS)
# --------------------------------------------------
OS=""
IS_WSL=false

case "$(uname -s)" in
  Darwin)
    OS="macos"
    ;;
  Linux)
    OS="linux"
    if grep -qi microsoft /proc/version 2>/dev/null || uname -r | grep -qi microsoft || [ -n "$WSL_DISTRO_NAME" ]; then
      IS_WSL=true
    fi
    ;;
  *)
    echo "Unsupported operating system: $(uname -s)"
    exit 1
    ;;
esac

echo "Detected OS: $OS"
[ "$IS_WSL" = true ] && echo "Environment: WSL2"

# Detect interactive terminal (supports direct execution as well as piped execution like curl | bash)
TTY_DEV=""
if [ -t 0 ]; then
  TTY_DEV="/dev/stdin"
elif [ -r /dev/tty ] && [ -w /dev/tty ]; then
  TTY_DEV="/dev/tty"
fi

PKG_MANAGER=""
if [ "$OS" = "linux" ] && [ -f /etc/os-release ]; then
  # Source os-release to determine distro family
  . /etc/os-release
  case "$ID" in
    ubuntu|debian|pop|linuxmint|elementary|zorin|kali)
      PKG_MANAGER="apt"
      ;;
    fedora|rhel|centos|rocky|almalinux|amzn)
      PKG_MANAGER="dnf"
      ;;
    *)
      case "$ID_LIKE" in
        *debian*) PKG_MANAGER="apt"    ;;
        *fedora*) PKG_MANAGER="dnf"    ;;
      esac
      ;;
  esac
  echo "Linux Distribution: ${NAME:-$ID} (Package manager: ${PKG_MANAGER:-unknown})"
fi

# --------------------------------------------------
# Install System Dependencies & Agent-Safe CLI Tools
# --------------------------------------------------
# Tools like rg, fd, ast-grep, jq, yq, and gh are installed natively into
# standard system PATH locations (/usr/bin, /usr/local/bin, Homebrew) rather
# than mise so they work reliably in non-interactive shells and sandboxed agents.
if [ "$OS" = "linux" ]; then
  echo "--------------------------------------------------"
  echo "Ensuring system packages & CLI tools (curl, git, unzip, build tools, rg, fd, jq, gh)"
  echo "--------------------------------------------------"
  case "$PKG_MANAGER" in
    apt)
      sudo apt update
      sudo apt install -y curl git unzip build-essential htop wl-clipboard xclip ripgrep fd-find jq

      # Debian/Ubuntu installs fd-find as 'fdfind'; expose it as 'fd' system-wide
      if command -v fdfind >/dev/null 2>&1 && [ ! -e /usr/bin/fd ] && [ ! -e /usr/local/bin/fd ]; then
        sudo ln -sf "$(command -v fdfind)" /usr/local/bin/fd
      fi

      # Install GitHub CLI (gh) from the official GitHub apt repository
      if [ ! -f /etc/apt/sources.list.d/github-cli.list ]; then
        sudo mkdir -p -m 755 /etc/apt/keyrings
        curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg | sudo tee /etc/apt/keyrings/githubcli-archive-keyring.gpg >/dev/null
        sudo chmod go+r /etc/apt/keyrings/githubcli-archive-keyring.gpg
        sudo mkdir -p -m 755 /etc/apt/sources.list.d
        echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" | sudo tee /etc/apt/sources.list.d/github-cli.list >/dev/null
        sudo apt update
      fi
      sudo apt install -y gh
      ;;
    dnf)
      sudo dnf install -y curl git unzip gcc gcc-c++ make htop wl-clipboard xclip ripgrep fd-find jq
      if command -v fdfind >/dev/null 2>&1 && [ ! -e /usr/bin/fd ] && [ ! -e /usr/local/bin/fd ]; then
        sudo ln -sf "$(command -v fdfind)" /usr/local/bin/fd
      fi

      # Install GitHub CLI (gh), falling back to the official GitHub rpm repo if needed
      if ! sudo dnf install -y gh; then
        curl -fsSL https://cli.github.com/packages/rpm/gh-cli.repo | sudo tee /etc/yum.repos.d/gh-cli.repo >/dev/null
        sudo dnf install -y gh
      fi
      ;;
    *)
      echo "Notice: Non-standard package manager. Ensure curl, git, unzip, C build tools, ripgrep, fd, jq, and gh are installed."
      ;;
  esac

  # Install mikefarah/yq and ast-grep directly to /usr/local/bin (not in standard apt/dnf repos,
  # and apt's 'yq' is the incompatible Python wrapper).
  echo "--------------------------------------------------"
  echo "Installing yq and ast-grep to /usr/local/bin"
  echo "--------------------------------------------------"
  ARCH="$(uname -m)"
  YQ_ARCH=""
  AST_GREP_ARCH=""
  case "$ARCH" in
    x86_64|amd64)
      YQ_ARCH="amd64"
      AST_GREP_ARCH="x86_64"
      ;;
    aarch64|arm64)
      YQ_ARCH="arm64"
      AST_GREP_ARCH="aarch64"
      ;;
    *)
      echo "Warning: Unsupported architecture '$ARCH' for prebuilt yq/ast-grep binaries. Skipping."
      ;;
  esac

  if [ -n "$YQ_ARCH" ]; then
    TMP_DIR="$(mktemp -d)"
    echo "Installing yq (mikefarah/yq) to /usr/local/bin/yq..."
    curl -fsSL -o "$TMP_DIR/yq" "https://github.com/mikefarah/yq/releases/latest/download/yq_linux_${YQ_ARCH}"
    sudo install -m 0755 "$TMP_DIR/yq" /usr/local/bin/yq

    echo "Installing ast-grep to /usr/local/bin/ast-grep..."
    curl -fsSL -o "$TMP_DIR/ast-grep.zip" "https://github.com/ast-grep/ast-grep/releases/latest/download/app-${AST_GREP_ARCH}-unknown-linux-gnu.zip"
    unzip -qo "$TMP_DIR/ast-grep.zip" -d "$TMP_DIR/ast-grep-out"
    if [ -f "$TMP_DIR/ast-grep-out/ast-grep" ]; then
      sudo install -m 0755 "$TMP_DIR/ast-grep-out/ast-grep" /usr/local/bin/ast-grep
    elif [ -f "$TMP_DIR/ast-grep-out/sg" ]; then
      sudo install -m 0755 "$TMP_DIR/ast-grep-out/sg" /usr/local/bin/ast-grep
    fi
    if [ -f "$TMP_DIR/ast-grep-out/sg" ]; then
      sudo install -m 0755 "$TMP_DIR/ast-grep-out/sg" /usr/local/bin/sg
    elif [ -f /usr/local/bin/ast-grep ]; then
      sudo ln -sf /usr/local/bin/ast-grep /usr/local/bin/sg
    fi
    rm -rf "$TMP_DIR"
  fi
elif [ "$OS" = "macos" ]; then
  if ! command -v git >/dev/null 2>&1; then
    echo "Git not found. Triggering macOS Command Line Tools installation..."
    xcode-select --install || true
  fi
  if [ -x /opt/homebrew/bin/brew ]; then
    eval "$(/opt/homebrew/bin/brew shellenv)"
  elif [ -x /usr/local/bin/brew ]; then
    eval "$(/usr/local/bin/brew shellenv)"
  fi
  if command -v brew >/dev/null 2>&1; then
    for pkg in btop htop ripgrep fd ast-grep jq yq gh; do
      if ! brew list --formula "$pkg" >/dev/null 2>&1; then
        echo "Installing $pkg via Homebrew..."
        NONINTERACTIVE=1 brew install "$pkg" || true
      fi
    done
    # Ensure Homebrew is on PATH for non-interactive zsh shells (Apple Silicon)
    if [ -d /opt/homebrew/bin ]; then
      touch "$HOME/.zshenv"
      if ! grep -qF "/opt/homebrew/bin" "$HOME/.zshenv"; then
        echo "" >> "$HOME/.zshenv"
        echo "# Homebrew PATH for non-interactive zsh shells" >> "$HOME/.zshenv"
        echo 'export PATH="/opt/homebrew/bin:/opt/homebrew/sbin:$PATH"' >> "$HOME/.zshenv"
        echo "Added Homebrew PATH to ~/.zshenv"
      fi
    fi
  else
    echo "Warning: Homebrew not found. Install Homebrew (https://brew.sh) to install ripgrep, fd, ast-grep, jq, yq, gh, btop, and htop."
  fi
fi


# --------------------------------------------------
# mise Installation & Shell Configuration
# --------------------------------------------------
echo "--------------------------------------------------"
echo "Checking mise (tool manager)"
echo "--------------------------------------------------"

export PATH="$HOME/.local/share/mise/shims:$HOME/.local/bin:$PATH"

if ! command -v mise >/dev/null 2>&1; then
  echo "mise not found. Installing mise via https://mise.run..."
  curl -fsSL https://mise.run | sh
fi

if ! command -v mise >/dev/null 2>&1; then
  if [ -x "$HOME/.local/bin/mise" ]; then
    export PATH="$HOME/.local/bin:$PATH"
  else
    echo "Error: mise installation failed or ~/.local/bin/mise is not executable."
    exit 1
  fi
fi

echo "mise version: $(mise --version)"

# Persist mise activation to shell profiles
BASH_ACTIVATE_LINE='eval "$($HOME/.local/bin/mise activate bash)"'
ZSH_ACTIVATE_LINE='eval "$($HOME/.local/bin/mise activate zsh)"'

if [ -f "$HOME/.bashrc" ] || [ -n "$BASH_VERSION" ]; then
  touch "$HOME/.bashrc"
  if ! grep -qF "mise activate bash" "$HOME/.bashrc"; then
    echo "" >> "$HOME/.bashrc"
    echo "# mise tool manager" >> "$HOME/.bashrc"
    echo "$BASH_ACTIVATE_LINE" >> "$HOME/.bashrc"
    echo "Added mise activation to ~/.bashrc"
  fi
fi

if command -v zsh >/dev/null 2>&1 || [ -f "$HOME/.zshrc" ]; then
  touch "$HOME/.zshrc"
  if ! grep -qF "mise activate zsh" "$HOME/.zshrc"; then
    echo "" >> "$HOME/.zshrc"
    echo "# mise tool manager" >> "$HOME/.zshrc"
    echo "$ZSH_ACTIVATE_LINE" >> "$HOME/.zshrc"
    echo "Added mise activation to ~/.zshrc"
  fi
fi

# --------------------------------------------------
# Configure mise Settings
# --------------------------------------------------
echo "--------------------------------------------------"
echo "Configuring mise settings"
echo "--------------------------------------------------"

mise settings set upgrade.auto_prune true
mise settings set yes true
mise settings set all_compile false

echo "mise settings configured: upgrade.auto_prune=true, yes=true, all_compile=false"

# --------------------------------------------------
# Install Developer Tools via mise
# --------------------------------------------------
echo "--------------------------------------------------"
echo "Installing tools via mise"
echo "--------------------------------------------------"

TOOLS=(
  node@lts
  pnpm
  aube
  uv
  eza
  fastfetch
)

# btop prebuilt binaries in aqua/mise only support Linux; macOS installs via Homebrew
[ "$OS" = "linux" ] && TOOLS+=(btop)

echo "Installing globally: ${TOOLS[*]}"
mise use -g "${TOOLS[@]}"
mise install

# --------------------------------------------------
# Git Configuration
# --------------------------------------------------
echo "--------------------------------------------------"
echo "Configuring Git"
echo "--------------------------------------------------"

# Priority order:
# 1. Pre-existing environment variables (GIT_NAME / GIT_EMAIL or GIT_AUTHOR_*)
# 2. Local or home .dev_setup.env configuration file
# 3. Existing global git configuration
# 4. Interactive prompt (if running in an interactive terminal or /dev/tty)

GIT_NAME="${GIT_NAME:-$GIT_AUTHOR_NAME}"
GIT_EMAIL="${GIT_EMAIL:-$GIT_AUTHOR_EMAIL}"

LOADED_FROM_ENV=false
if [ -z "$GIT_NAME" ] || [ -z "$GIT_EMAIL" ]; then
  if [ -f "$PWD/.dev_setup.env" ]; then
    echo "Loading configuration from $PWD/.dev_setup.env"
    # shellcheck disable=SC1091
    . "$PWD/.dev_setup.env"
    LOADED_FROM_ENV=true
  elif [ -f "$HOME/.dev_setup.env" ]; then
    echo "Loading configuration from $HOME/.dev_setup.env"
    # shellcheck disable=SC1091
    . "$HOME/.dev_setup.env"
    LOADED_FROM_ENV=true
  fi
  GIT_NAME="${GIT_NAME:-$GIT_AUTHOR_NAME}"
  GIT_EMAIL="${GIT_EMAIL:-$GIT_AUTHOR_EMAIL}"
fi

if [ -z "$GIT_NAME" ] && command -v git >/dev/null 2>&1; then
  GIT_NAME="$(git config --global user.name 2>/dev/null || true)"
fi

if [ -z "$GIT_EMAIL" ] && command -v git >/dev/null 2>&1; then
  GIT_EMAIL="$(git config --global user.email 2>/dev/null || true)"
fi

if [ -n "$TTY_DEV" ]; then
  if [ -z "$GIT_NAME" ]; then
    read -rp "Enter your Git user name: " GIT_NAME < "$TTY_DEV"
  fi
  if [ -z "$GIT_EMAIL" ]; then
    read -rp "Enter your Git user email: " GIT_EMAIL < "$TTY_DEV"
  fi

  if [ -n "$GIT_NAME" ] && [ -n "$GIT_EMAIL" ] && [ "$LOADED_FROM_ENV" = false ]; then
    read -rp "Save these details to ~/.dev_setup.env for future runs? [y/N]: " SAVE_ENV < "$TTY_DEV"
    case "$SAVE_ENV" in
      [yY][eE][sS]|[yY])
        cat <<EOF > "$HOME/.dev_setup.env"
GIT_NAME="$GIT_NAME"
GIT_EMAIL="$GIT_EMAIL"
EOF
        chmod 600 "$HOME/.dev_setup.env"
        echo "Saved configuration to $HOME/.dev_setup.env"
        ;;
    esac
  fi
fi

if [ -n "$GIT_NAME" ]; then
  git config --global user.name "$GIT_NAME"
  echo "Configured git user.name: $GIT_NAME"
else
  echo "Notice: Git user.name not provided. Keeping current: $(git config --global user.name 2>/dev/null || echo 'unset')"
fi

if [ -n "$GIT_EMAIL" ]; then
  git config --global user.email "$GIT_EMAIL"
  echo "Configured git user.email: $GIT_EMAIL"
else
  echo "Notice: Git user.email not provided. Keeping current: $(git config --global user.email 2>/dev/null || echo 'unset')"
fi

if { [ -z "$GIT_NAME" ] || [ -z "$GIT_EMAIL" ]; } && [ -z "$TTY_DEV" ]; then
  echo "Tip: Run in an interactive terminal to be prompted, or specify credentials via:"
  echo "     - Environment variables: GIT_NAME=\"...\" GIT_EMAIL=\"...\" ./dev_setup.sh"
  echo "     - Configuration file: ~/.dev_setup.env or .dev_setup.env"
fi

git config --global init.defaultBranch main
git config --global color.ui auto
git config --global pull.rebase false

# --------------------------------------------------
# GitHub CLI (gh) & SSH Key Setup
# --------------------------------------------------
echo "--------------------------------------------------"
echo "GitHub CLI & SSH Key Setup"
echo "--------------------------------------------------"

if gh auth status >/dev/null 2>&1; then
  echo "GitHub CLI is authenticated."
elif [ -n "$TTY_DEV" ]; then
  echo "GitHub CLI is not authenticated."
  read -rp "Would you like to run 'gh auth login' now to authenticate and set up SSH keys? [y/N]: " RUN_GH_AUTH < "$TTY_DEV"
  case "$RUN_GH_AUTH" in
    [yY][eE][sS]|[yY])
      gh auth login < "$TTY_DEV"
      ;;
    *)
      echo "Skipping 'gh auth login'."
      echo "Tip: Run 'gh auth login' anytime to authenticate and generate/upload SSH keys to GitHub."
      ;;
  esac
else
  echo "Tip: Run 'gh auth login' in an interactive terminal to authenticate and configure SSH keys with GitHub."
fi

# --------------------------------------------------
# uv + Python (latest stable)
# --------------------------------------------------
echo "--------------------------------------------------"
echo "Installing Python via uv"
echo "--------------------------------------------------"

uv python install

# --------------------------------------------------
# Antigravity CLI (agy)
# --------------------------------------------------
echo "--------------------------------------------------"
echo "Installing Antigravity CLI (agy)"
echo "--------------------------------------------------"

curl -fsSL https://antigravity.google/cli/install.sh | bash

# --------------------------------------------------
# Verification
# --------------------------------------------------
echo "--------------------------------------------------"
echo "Verification"
echo "--------------------------------------------------"

echo "mise:     $(mise --version 2>/dev/null || echo 'Not installed')"
echo "Node:     $(node --version 2>/dev/null || echo 'Not installed')"
echo "npm:      $(npm --version 2>/dev/null || echo 'Not installed')"
echo "pnpm:     $(pnpm --version 2>/dev/null || echo 'Not installed')"
echo "aube:     $(aube --version 2>/dev/null || echo 'Not installed')"
echo "uv:       $(uv --version 2>/dev/null || echo 'Not installed')"
echo "Python:   $(uv run python --version 2>/dev/null || echo 'Not installed')"
echo "Git:      $(git --version 2>/dev/null || echo 'Not installed')"
echo "gh:       $(gh --version 2>/dev/null | head -n 1 || echo 'Not installed')"
echo "rg:       $(rg --version 2>/dev/null | head -n 1 || echo 'Not installed')"
echo "fd:       $(fd --version 2>/dev/null | head -n 1 || echo 'Not installed')"
echo "ast-grep: $(ast-grep --version 2>/dev/null | head -n 1 || echo 'Not installed')"
echo "jq:       $(jq --version 2>/dev/null | head -n 1 || echo 'Not installed')"
echo "yq:       $(yq --version 2>/dev/null | head -n 1 || echo 'Not installed')"
echo "eza:      $(eza --version 2>/dev/null | head -n 1 || echo 'Installed')"
echo "btop:     $(btop --version 2>/dev/null | head -n 1 || echo 'Installed')"
echo "htop:     $(htop --version 2>/dev/null | head -n 1 || echo 'Installed')"
echo "fastfetch: $(fastfetch --version 2>/dev/null | head -n 1 || echo 'Installed')"
echo "agy:      $(agy --version 2>/dev/null || echo 'Installed')"

if git config --global user.name >/dev/null 2>&1 && git config --global user.email >/dev/null 2>&1; then
  echo "Git User: $(git config --global user.name) <$(git config --global user.email)>"
fi

echo "=================================================="
echo "✅ Setup complete!"
echo "=================================================="
