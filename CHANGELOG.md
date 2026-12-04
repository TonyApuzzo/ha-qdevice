# Changelog

All notable changes to this add-on are documented here.  The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and commit messages follow
[Conventional Commits](https://www.conventionalcommits.org/).

## 1.0.3 - 2026-12-04

### Fixed
- The image failed to build (`unable to select packages: libcrypto3-3.5.9-r2 ... breaks: openssl-3.5.10-r0`)
  because the base image pins exact OpenSSL library versions that Alpine had already replaced.  The
  libraries are now unpinned so they install in step with `openssl` (now 3.5.10).

### Removed
- armhf, armv7 and i386 support.  Home Assistant no longer supports 32-bit systems and the add-on base
  image stopped updating them at 18.2.1.

### Added
- GitHub Actions test builds on amd64 and aarch64 for every push and pull request, plus a weekly
  build to catch breakage caused by base image or Alpine package updates.

## 1.0.2 - 2026-12-04

> Does not build: Alpine shipped OpenSSL 3.5.10 after the base image pinned 3.5.9-r2.  Fixed in 1.0.3.

### Changed
- Rebuilt on add-on base image v21.1.1 (OpenSSL 3.5.9-r2).  Updating the add-on rebuilds it on the
  current `stable` base image.
- Repository, README and add-on metadata now point to this fork
  ([TonyApuzzo/ha-qdevice](https://github.com/TonyApuzzo/ha-qdevice)); LICENSE records the fork's
  derivation while keeping the original copyright notice.

## 1.0.1

### Fixed
- The SSH server is no longer started when Initial_Setup is OFF.  Root login was already refused in that
  state, but sshd was still running and listening.

## 1.0.0 - 2026-11-27

### Changed
- Rebased the image on the Alpine-based Home Assistant add-on base image (`ghcr.io/hassio-addons/base`)
  instead of Debian: about 50 MB instead of about 157 MB.  `corosync-qnetd` is built from the
  corosync-qdevice sources in a multi-stage build (Alpine has no package for it); only the qnetd daemon
  is built, not the qdevice client.
- `Authorized_Keys` is now a list option (one key per entry).  The multiline string option was collapsed
  into a single line each time the configuration was edited in Home Assistant.  If you had set it as a
  string, re-enter it once as a list.
- The qnetd certificate database is created on first start with `corosync-qnetd-certutil -i` when none
  exists in `/data`, so it is no longer baked into the image.  Existing databases and SSH host keys in
  `/data` are reused unchanged.
- sshd runs without PAM: during Initial_Setup a configured root password is accepted through
  `PasswordAuthentication`; otherwise password login stays disabled.

### Added
- sshd logs to the add-on log (`-e`, `LogLevel VERBOSE`) and the fingerprint of each installed
  authorized key is logged, to make failed key logins diagnosable.

## 0.3.0-rc1

### Added
- Persist the corosync-qnetd state (`/etc/corosync/qnetd`) in the add-on's `/data` volume, so QDevice
  certificates survive restarts and updates.
- Persist the SSH host keys in `/data/ssh`, so the host key no longer changes when the add-on is
  rebuilt or reinstalled (no more `known_hosts` cleanup on the Proxmox nodes).
- `Authorized_Keys` option: paste the root public keys of your Proxmox nodes (one per line) instead of
  using a root password for the initial setup.  The README shows a one-liner to collect them from a node.
  The option is optional and only used while `Initial_Setup` is ON.
- Add-on icon.

### Changed
- `Env_root_Password` is now optional.  Without it, password login is locked and root can only log in
  with a key (`PermitRootLogin prohibit-password`) during the initial setup.
- Smaller, more secure Docker image: `apt-get dist-upgrade` at build, `--no-install-recommends`, apt
  caches/docs/man pages removed in a single layer, setuid/setgid bits stripped, and no SSH host keys
  baked into the image.
- README: note that the add-on was also tested on a Raspberry Pi 4 (aarch64), and how to clear an old
  `known_hosts` entry that conflicts with the add-on's host key.

### Fixed
- "Missing required option 'Authorized_Keys'" configuration error: optional options no longer ship a
  null default.

## 0.1.0

- Initial release.
