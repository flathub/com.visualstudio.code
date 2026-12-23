# Visual Studio Code Flatpak<!-- omit in toc -->

🚨 Warning: This is an unofficial Flatpak build of Visual Studio Code, generated from the official Microsoft-built .deb packages [here](https://github.com/flathub/com.visualstudio.code/blob/master/com.visualstudio.code.yaml).

## Table of Contents<!-- omit in toc -->

- [Usage](#usage)
  - [Execute commands in the host system.](#execute-commands-in-the-host-system)
  - [Use host shell in the integrated terminal.](#use-host-shell-in-the-integrated-terminal)
  - [Support for language extension.](#support-for-language-extension)
  - [Kerberos credentials.](#kerberos-credentials)
- [Optional overrides](#optional-overrides)
- [Support](#support)

## Usage

Most functionality works out of the box, though please note that flatpak runs in an isolated environment and some work is necessary to enable those features.

### Execute commands in the host system.

To execute commands on the host system, run inside the sandbox:

`flatpak-spawn --host <COMMAND>`

or

`host-spawn <COMMAND>`

- Most users seem to report a better experience with `host-spawn`

### Use host shell in the integrated terminal.

Another option to execute commands is to use your host shell in the integrated terminal instead of the sandbox one.

For that go to `File -> Preferences -> Settings` and find `Features > Terminal > Integrated > Profiles`, then click on `Edit in settings.json` (The important thing here is to open settings.json)

And make sure that you have the following lines there:

`flatpak-spawn --host`

```
{
  "terminal.integrated.defaultProfile.linux": "bash",
  "terminal.integrated.profiles.linux": {
    "bash": {
      "path": "/usr/bin/flatpak-spawn",
      "args": ["--host", "--env=TERM=xterm-256color", "bash"],
      "icon": "terminal-bash",
      "overrideName": true
    }
  }
}
```

`host-spawn`

```
{
  "terminal.integrated.defaultProfile.linux": "bash",
  "terminal.integrated.profiles.linux": {
    "bash": {
      "path": "/app/bin/host-spawn",
      "args": ["bash"],
      "icon": "terminal-bash",
      "overrideName": true
    }
  }
}
```

- You can change **bash** to any terminal you are using: zsh, fish, sh.
- `overrideName: true` makes the terminal title use the static profile name (the key under `terminal.integrated.profiles.linux`, e.g. `bash`) instead of VS Code's dynamic terminal title. Remove it or set it to `false` to keep the dynamic title; it does not detect the shell executable in `args`.

### Support for language extension.

Some Visual Studio Code extensions depend on packages or toolchains not included in the Flatpak. The runtime already provides common tools such as `gcc` and `python3` in `/usr/bin`; for additional language support, install the matching SDK extension.

**See available SDK:**

```
flatpak run --command=sh com.visualstudio.code
ls /usr/bin (shared runtime)
ls /app/bin (bundled with this flatpak)
```

**Getting support for additional languages, you have to install SDK extensions, e.g.**

SDK extensions must match the Freedesktop SDK runtime branch used by VSCode (`26.08`). Install the matching branch explicitly:

```
flatpak install --user flathub org.freedesktop.Sdk.Extension.golang//26.08
flatpak install --user flathub org.freedesktop.Sdk.Extension.dotnet8//26.08
VSCODE_FLATPAK_ENABLE_SDK_EXT=golang,dotnet8 flatpak run com.visualstudio.code
```

To enable them persistently, set the override once:

```
flatpak override --user --env=VSCODE_FLATPAK_ENABLE_SDK_EXT=golang,dotnet8 com.visualstudio.code
flatpak run com.visualstudio.code
```

Remove it with `flatpak override --user --unset-env=VSCODE_FLATPAK_ENABLE_SDK_EXT com.visualstudio.code`.

Check the branch with `flatpak info --show-runtime com.visualstudio.code//stable`. An extension installed for another branch is not mounted; reinstall it for the matching branch. For extensions without a matching branch (e.g. `node20` and `llvm21` stop at `25.08`), use a successor such as `node24//26.08` or `llvm22//26.08`. To enable every installed matching extension, use `VSCODE_FLATPAK_ENABLE_SDK_EXT='*'`.

**Finding other SDK**

`flatpak search <TEXT>`

### Kerberos credentials.

This Flatpak bundles MIT krb5 and uses `/app/etc/krb5.conf`. It uses the host KCM cache when available; otherwise krb5 uses a private FILE cache inside the sandbox.

To reuse a host FILE cache, expose it and set `KRB5CCNAME` (the file must exist before VS Code starts):

```
flatpak override --user \
  --filesystem=/tmp/krb5cc_$(id -u) \
  --env=KRB5CCNAME=FILE:/tmp/krb5cc_$(id -u) \
  com.visualstudio.code
```

To use a custom realm or PKINIT CA configuration, expose a custom `krb5.conf` and set `KRB5_CONFIG`:

```
flatpak override --user \
  --filesystem="$HOME/.config/krb5.conf:ro" \
  --env=KRB5_CONFIG="$HOME/.config/krb5.conf" \
  com.visualstudio.code
```

For PKINIT with an enterprise CA, include the host CA bundle in that config (custom configs replace `/app/etc/krb5.conf`):

```
# Keep bundled defaults
include /app/etc/krb5.conf

[libdefaults]
    pkinit_anchors = FILE:/run/host/etc/ssl/certs/ca-certificates.crt
```

On Fedora, use `/run/host/etc/pki/ca-trust/extracted/pem/tls-ca-bundle.pem`. For least privilege, point at a PEM file with only the KDC's issuing CA.

Exposing the KCM socket gives the sandbox access to your Kerberos tickets; disable it with `flatpak override --user --nofilesystem=/run/.heim_org.h5l.kcm-socket com.visualstudio.code`.

## Optional overrides

| Override | Purpose | Example |
| --- | --- | --- |
| `FLATPAK_ENABLE_SDK_EXT` | Comma-separated SDK extensions to enable; `*` enables every installed matching extension. Kept for backwards compatibility. | `flatpak override --user --env=FLATPAK_ENABLE_SDK_EXT=golang,dotnet8 com.visualstudio.code` |
| `VSCODE_FLATPAK_ENABLE_SDK_EXT` | Alias for `FLATPAK_ENABLE_SDK_EXT`; takes precedence if both are set. | `flatpak override --user --env=VSCODE_FLATPAK_ENABLE_SDK_EXT=golang,dotnet8 com.visualstudio.code` |
| `VSCODE_WAYLAND_DISABLE_FRACTIONAL_SCALE` | Set to `1` to disable Wayland fractional scaling. | `flatpak override --user --env=VSCODE_WAYLAND_DISABLE_FRACTIONAL_SCALE=1 com.visualstudio.code` |
| `KRB5CCNAME` | Kerberos credential cache name; for a host FILE cache, also expose its path with `--filesystem`. See [Kerberos credentials](#kerberos-credentials). | `flatpak override --user --env=KRB5CCNAME=FILE:/tmp/krb5cc_$(id -u) com.visualstudio.code` |

Remove an override with `flatpak override --user --unset-env=<NAME> com.visualstudio.code`.

## Support

Please open issues under: https://github.com/flathub/com.visualstudio.code/issues
