#!/usr/bin/env bash
# Download pinned CLI tools into .local/bin (removed with the rest of .local at cleanup).
. "$(dirname "$0")/env.sh"
if [ ! -x "$LOCAL/bin/terragrunt.exe" ] && [ ! -x "$LOCAL/bin/terragrunt" ]; then
  case "$(uname -s)" in
    MINGW*|MSYS*) curl -fsSL -o "$LOCAL/bin/terragrunt.exe" "https://github.com/gruntwork-io/terragrunt/releases/download/$TERRAGRUNT_VERSION/terragrunt_windows_amd64.exe" ;;
    *) curl -fsSL -o "$LOCAL/bin/terragrunt" "https://github.com/gruntwork-io/terragrunt/releases/download/$TERRAGRUNT_VERSION/terragrunt_linux_amd64" && chmod +x "$LOCAL/bin/terragrunt" ;;
  esac
  log "terragrunt $TERRAGRUNT_VERSION installed in .local/bin"
fi
