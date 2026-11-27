# Changelog

All notable changes to this add-on are documented here.  The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and commit messages follow
[Conventional Commits](https://www.conventionalcommits.org/).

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
