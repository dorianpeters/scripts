#!/usr/bin/env bash
set -e

# Helper to check if a command exists in PATH
has_cmd() {
  command -v "$1" >/dev/null 2>&1
}

echo "==> Detecting OS and updating system packages..."

OS="$(uname -s)"

if [ "$OS" = "Darwin" ]; then
  echo "--> Detected macOS"
  if has_cmd brew; then
    echo "Updating Homebrew packages..."
    brew update && brew upgrade && brew cleanup
  else
    echo "Warning: Homebrew not found. Skipping macOS system package update."
  fi

elif [ "$OS" = "Linux" ]; then
  if has_cmd apt-get; then
    echo "--> Detected Debian/Ubuntu (or WSL2 Ubuntu)"
    sudo apt-get update
    sudo apt-get upgrade -y
    sudo apt-get autoremove -y
  elif has_cmd dnf; then
    echo "--> Detected Fedora / RHEL-family"
    sudo dnf upgrade -y
    sudo dnf autoremove -y
  else
    echo "Warning: Neither apt nor dnf detected. Skipping system package manager."
  fi
else
  echo "Unsupported OS: $OS. Skipping system package manager."
fi

# Dev Environment Updates

echo "==> Updating dev tools..."

# Update mise (if installed)
if has_cmd mise; then
  echo "--> Updating mise and managed runtimes..."
  mise self-update -y || echo "mise self-update skipped (e.g. managed via brew/dnf)"
  mise upgrade
else
  echo "--> mise not found in PATH, skipping."
fi

# Update uv tools (if installed)
if has_cmd uv; then
  echo "--> Upgrading uv global tools..."
  uv tool upgrade --all
else
  echo "--> uv not found in PATH, skipping."
fi

# Update Antigravity CLI (if installed)
if has_cmd agy; then
  echo "--> Updating Antigravity CLI (agy)..."
  agy update || echo "agy update skipped"
fi

# Update Linux direct-installed /usr/local/bin CLI tools (yq, ast-grep)
if [ "$OS" = "Linux" ]; then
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
  esac

  if [ -n "$YQ_ARCH" ]; then
    if [ -x /usr/local/bin/yq ]; then
      echo "--> Updating yq (/usr/local/bin/yq)..."
      TMP_YQ="$(mktemp)"
      if curl -fsSL -o "$TMP_YQ" "https://github.com/mikefarah/yq/releases/latest/download/yq_linux_${YQ_ARCH}"; then
        sudo install -m 0755 "$TMP_YQ" /usr/local/bin/yq
      else
        echo "yq update skipped"
      fi
      rm -f "$TMP_YQ"
    fi

    if [ -x /usr/local/bin/ast-grep ]; then
      echo "--> Updating ast-grep (/usr/local/bin/ast-grep)..."
      TMP_AG="$(mktemp -d)"
      if curl -fsSL -o "$TMP_AG/ast-grep.zip" "https://github.com/ast-grep/ast-grep/releases/latest/download/app-${AST_GREP_ARCH}-unknown-linux-gnu.zip" && unzip -qo "$TMP_AG/ast-grep.zip" -d "$TMP_AG/out"; then
        if [ -f "$TMP_AG/out/ast-grep" ]; then
          sudo install -m 0755 "$TMP_AG/out/ast-grep" /usr/local/bin/ast-grep
        elif [ -f "$TMP_AG/out/sg" ]; then
          sudo install -m 0755 "$TMP_AG/out/sg" /usr/local/bin/ast-grep
        fi
        if [ -f "$TMP_AG/out/sg" ]; then
          sudo install -m 0755 "$TMP_AG/out/sg" /usr/local/bin/sg
        elif [ -f /usr/local/bin/ast-grep ]; then
          sudo ln -sf /usr/local/bin/ast-grep /usr/local/bin/sg
        fi
      else
        echo "ast-grep update skipped"
      fi
      rm -rf "$TMP_AG"
    fi
  fi
fi

echo "==> All updates complete!"
