#!/bin/bash

set -e
shopt -s nullglob

FIRST_RUN="${XDG_CONFIG_HOME}/flatpak-vscode-first-run"

function msg() {
  echo "flatpak-vscode: $*" >&2
}

function check_runtime() {
  local manifest="$1" field="$2" label="$3" name="$4" ref="$5"
  [[ -r "$manifest" && -n "$RUNTIME_BRANCH" ]] || return 0
  local branch
  branch=$(sed -n "s/.*\"$field\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p" "$manifest" | head -n 1)
  branch=${branch##*//}
  if [[ -n "$branch" && "$branch" != "$RUNTIME_BRANCH" ]]; then
    msg "$label \"$name\" was built for runtime \"$branch\", not \"$RUNTIME_BRANCH\"; it may be ABI-incompatible"
    msg "Install the matching branch with: flatpak install --user flathub $ref//$RUNTIME_BRANCH"
  fi
}

if [ ! -f "${FIRST_RUN}" ]; then
  WARNING_FILE="/app/share/vscode/flatpak-warning.txt"
  touch "${FIRST_RUN}"
fi

# Discord Rich Presence: expose Discord's IPC sockets at the path extensions expect.
for i in {0..9}; do
  if [ ! -S "$XDG_RUNTIME_DIR/discord-ipc-$i" ]; then
    ln -sfn -- "app/com.discordapp.Discord/discord-ipc-$i" "$XDG_RUNTIME_DIR/discord-ipc-$i" ||
      msg "Could not link Discord IPC socket $i"
  fi
done

PYTHON_SITEDIR=$(python3 <<EOFPYTHON
import os
import site
print(os.path.relpath(site.getusersitepackages(), site.getuserbase()))
EOFPYTHON
)

RUNTIME_BRANCH=""
if [[ -r /app/manifest.json ]]; then
  RUNTIME_BRANCH=$(sed -n 's/.*"runtime-version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' /app/manifest.json | head -n 1)
fi

for tool_dir in /app/tools/*; do
  tool_name=${tool_dir##*/}
  check_runtime "$tool_dir/manifest.json" sdk "Tool extension" "$tool_name" "com.visualstudio.code.tool.$tool_name"
  tool_bindir=$tool_dir/bin
  if [ -d "$tool_bindir" ]; then
    msg "Adding $tool_bindir to PATH"
    export PATH=$PATH:$tool_bindir
  fi
  tool_pythondir=$tool_dir/$PYTHON_SITEDIR
  if [ -d "$tool_pythondir" ]; then
    msg "Adding $tool_pythondir to PYTHONPATH"
    if [ -z "$PYTHONPATH" ]; then
      export PYTHONPATH=$tool_pythondir
    else
      export PYTHONPATH=$PYTHONPATH:$tool_pythondir
    fi
  fi
done

# Persist with: flatpak override --user --env=VSCODE_FLATPAK_ENABLE_SDK_EXT=golang,dotnet8 com.visualstudio.code
SDK_EXT="${VSCODE_FLATPAK_ENABLE_SDK_EXT-$FLATPAK_ENABLE_SDK_EXT}"
if [ "$SDK_EXT" = "*" ]; then
  SDK=()
  for d in /usr/lib/sdk/*; do
    SDK+=("${d##*/}")
  done
else
  SDK=()
  IFS=',' read -ra sdk_entries <<< "$SDK_EXT"
  for sdk_entry in "${sdk_entries[@]}"; do
    sdk_entry="${sdk_entry#"${sdk_entry%%[![:space:]]*}"}"
    sdk_entry="${sdk_entry%"${sdk_entry##*[![:space:]]}"}"
    [[ -z "$sdk_entry" ]] && continue
    if [[ ! "$sdk_entry" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ || "$sdk_entry" == *..* ]]; then
      msg "Ignoring invalid SDK extension name \"$sdk_entry\""
      continue
    fi
    SDK+=("$sdk_entry")
  done
fi

for i in "${SDK[@]}"; do
  if [[ -d /usr/lib/sdk/$i ]]; then
    check_runtime "/usr/lib/sdk/$i/manifest.json" runtime-version "SDK extension" "$i" "org.freedesktop.Sdk.Extension.$i"
    msg "Enabling SDK extension \"$i\""
    if [[ -f /usr/lib/sdk/$i/enable.sh ]]; then
      # shellcheck source=/dev/null
      . /usr/lib/sdk/"$i"/enable.sh
    else
      export PATH=$PATH:/usr/lib/sdk/$i/bin
    fi
  else
    if [[ -n "$RUNTIME_BRANCH" ]]; then
      msg "Requested SDK extension \"$i\" is not installed for runtime branch \"$RUNTIME_BRANCH\""
      msg "Install it for that branch with: flatpak install --user flathub org.freedesktop.Sdk.Extension.$i//$RUNTIME_BRANCH"
    else
      msg "Requested SDK extension \"$i\" is not installed"
    fi
    if command -v flatpak-spawn >/dev/null 2>&1; then
      INSTALLED_BRANCHES=$(flatpak-spawn --host flatpak list --runtime --columns=ref,branch 2>/dev/null |
        awk -F '\t' -v ext="org.freedesktop.Sdk.Extension.$i/" 'index($1, ext) == 1 || index($1, "runtime/" ext) == 1 { print $2 }' |
        sort -u | paste -sd, -)
      if [[ -n "$INSTALLED_BRANCHES" ]]; then
        msg "It is installed on branch(es) $INSTALLED_BRANCHES, which do not match the app's runtime"
      fi
    fi
  fi
done

# Create /etc/static/shells before than /etc/shells, because /etc/shells ls linkd etc/static/shells
# when use nixos is default has't /etc/static/shells
if [ ! -f /etc/static/shells ]; then
  mkdir -p /etc/static/
  printf '/usr/bin/%s\n' sh bash > /etc/static/shells
fi

if [ ! -e /etc/shells ] && [ -e /var/run/host/etc/shells ]; then
  ln -sfn -- /var/run/host/etc/shells /etc/shells ||
    msg "Could not link /etc/shells to /var/run/host/etc/shells"
fi

# Temporary workaround for issue #683, until Electron 44+ lands upstream:
# https://github.com/microsoft/vscode/issues/338363
# Enable with: flatpak override --user --env=VSCODE_WAYLAND_DISABLE_FRACTIONAL_SCALE=1 com.visualstudio.code
EXTRA_ARGS=()
if [[ "${VSCODE_WAYLAND_DISABLE_FRACTIONAL_SCALE:-}" == "1" ]]; then
  msg "Disabling WaylandFractionalScaleV1"
  EXTRA_ARGS+=("--disable-features=WaylandFractionalScaleV1")
fi

# Use the host KCM credential cache when its socket is exposed; otherwise leave
# KRB5CCNAME unset so krb5 uses its default FILE cache. Explicit values are kept.
if [[ -z "${KRB5CCNAME:-}" ]]; then
  if [[ -S /run/.heim_org.h5l.kcm-socket ]]; then
    export KRB5CCNAME=KCM:
  else
    unset KRB5CCNAME
  fi
fi

export NPM_CONFIG_CACHE="${XDG_CACHE_HOME}/npm"
export NPM_CONFIG_USERCONFIG="${XDG_CONFIG_HOME}/npmrc"
export NPM_CONFIG_PREFIX="${XDG_DATA_HOME}/node_modules"
export NPM_CONFIG_INIT_MODULE="${XDG_CONFIG_HOME}/npm-init.js"

exec env ELECTRON_RUN_AS_NODE=1 PATH="${PATH}:${XDG_DATA_HOME}/node_modules/bin" \
  /app/bin/zypak-wrapper.sh /app/extra/vscode/code /app/extra/vscode/resources/app/out/cli.js \
  --extensions-dir="${XDG_DATA_HOME}/vscode/extensions" \
  "${EXTRA_ARGS[@]}" "$@" "${WARNING_FILE}"
