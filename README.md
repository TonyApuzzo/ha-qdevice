# Proxmox QDevice External Vote Support HomeAssistant Add-on

> ⚠️ This addon is experimental and is NOT recommended for production. Use at your own risk. Do not install this addon if your HA is running on a Proxmox cluster this QDevice is destined to join.  It is best practice for Proxmox nodes to have their own private network to communicate on.  If you are using this addon, that is probably not the case.  As an added security measure, please remember to toggle 'OFF' Initial_Setup on the configuration page to block SSH login as root.

> ⚠️ The upstream author runs HomeAssistant (HAOS) on an x86 device.  This addon has also been tested on a Raspberry Pi 4 (aarch64).  It has not been tested with any other architectures yet.

## About this fork
This is a fork of [naps1saps/HA-QDevice](https://github.com/naps1saps/HA-QDevice), maintained at [TonyApuzzo/ha-qdevice](https://github.com/TonyApuzzo/ha-qdevice).  It rebases the add-on on the Alpine-based Home Assistant add-on base image and adds key-based SSH setup among other changes; see [CHANGELOG.md](CHANGELOG.md).  Please report issues with this fork at [TonyApuzzo/ha-qdevice/issues](https://github.com/TonyApuzzo/ha-qdevice/issues) rather than upstream.

Credit for the original add-on goes to its upstream author, [naps1saps](https://github.com/naps1saps), who in turn thanks [Emptyless](https://github.com/Emptyless) for starting the project and providing the initial framework.  The upstream author accepts donations via [PayPal](https://www.paypal.com/donate/?hosted_button_id=9RWHJQLKB3T9L) if you find their work useful.

Licensed under the MIT License; see [LICENSE](LICENSE) for the original and fork copyright notices.

This QDevice addon is intended to provide extrnal vote support for small 2 node Proxmox clusters to keep quorum.  It is recommended to also use a QDevice with even numbered node count clusters.  It is not recommended to use a QDevice with odd numbered node count clusters.
* For more details about QDevice Setup, see [Corosync External Vote Support](https://pve.proxmox.com/pve-docs/chapter-pvecm.html#_corosync_external_vote_support)
* For more details about Corosync-qnetd, see [Debian.org Corosync-qnetd](https://manpages.debian.org/testing/corosync-qnetd)
* For more details about SSH-Server, see [How to Configure the OpenSSH Server](https://www.ssh.com/academy/ssh/sshd_config)

## Considerations Before Installation
I hope it is obvious that his addon should only be used with Home Assistant running on an external device that is in no way connected to your Proxmox cluster.

This addon contains an SSH server.  Proxmox needs SSH to do administrative tasks in addition to communicating with the corosync-qnetd service.  If you need to use a different port for SSH, theoretically this is possible but you will need to do the research and modifications on your own.  While using a different SSH port is available, changing it to something other than port 22 is out of the scope of this project.

The QDevice state (`/etc/corosync/qnetd`) and the SSH host keys are persisted in the add-on's `/data` volume, so they survive restarts and updates.

## Installing the addon in Home Assistant
1) Open your Home Assistant Dashboard
2) Go to SETTINGS > ADD-ONS > ADD-ON STORE
3) Click the "..." button in the top right > REPOSITORIES
4) Copy the github link below, paste it in the Repositories window, then click ADD
```
https://github.com/TonyApuzzo/ha-qdevice
```
5) Close the Repositories window
6) Click the "..." button in the top right > CHECK FOR UPDATES
7) Locate "HA-Q Device" and click the "Proxmox External Device Vote Support" addon
8) Click INSTALL

## Addon Setup
1) Go to the configuration tab and choose how your Proxmox nodes will log in as root for the initial setup.  Either option (or both) works:
    * **Authorized_Keys (recommended):** add the root public keys of your cluster nodes, one key per list entry.  No root password is needed and password login stays disabled.  See [Getting the node public keys](#getting-the-node-public-keys) below.
    * **Env_root_Password:** set a secure password.  The nodes will be prompted for it during the initial SSH connection and `pvecm qdevice setup`.
2) Go to the configuration tab and toggle 'ON' Initial_Setup.
3) Save the configuration and start/restart the addon

### Getting the node public keys
Every node in a Proxmox cluster has its public key in the cluster-wide `authorized_keys` file, so an easy way to collect the current list is to run this on **any one node**.  It lists the keys belonging to the nodes that are currently members of the cluster:
```
egrep $(pvecm nodes | awk '($1+0 != 0) {printf "%s%s", n++?"|":"", $4} BEGIN {printf "root@("} END{print ")$"}') ~/.ssh/authorized_keys
```
Copy the output (one `ssh-rsa ... root@<nodename>` line per node) and add each line as a separate entry in the `Authorized_Keys` list (YAML mode: a `- ssh-rsa ...` item per key).  Notes:
* Review the output.  If a node name appears more than once, one of the keys is stale (for example from a reinstalled node).  Compare against `cat /root/.ssh/id_rsa.pub` on that node and keep only the current one.
* Do not paste your whole `authorized_keys` file or an admin workstation key.  Every key you add can log in as root on the QDevice while Initial_Setup is ON.
* Blank lines and lines starting with `#` are ignored.  Invalid lines are skipped and a warning is written to the add-on log.
* When `Authorized_Keys` is set it is the source of truth: `/root/.ssh/authorized_keys` in the add-on is rewritten from it every time the add-on starts.
* If `Env_root_Password` is left empty, root can only log in with a key and password login is locked.
* `Authorized_Keys` is optional.  It is only used while Initial_Setup is ON; when Initial_Setup is OFF (the normal state after setup) root login via SSH is disabled entirely, the option is ignored and it can be left empty.

## Registering the QDevice with your Proxmox cluster
1) Navigate to your Proxmox cluster dashboard
2) Go the terminal for each node
3) Install the `corosync-qdevice` package.  You may need to configure "no subscription" updates on your node if the update command fails.
```
apt update
apt install corosync-qdevice
```
4) On each node, ssh to your QDevice.  You will need to save the SSH key for the QDevice to the allowed hosts file.

> **Note:** If you have ever connected via SSH to a different SSH server on the same Home Assistant IP address (for example the "Terminal & SSH" add-on or the HAOS SSH access), SSH will report a host key mismatch ("REMOTE HOST IDENTIFICATION HAS CHANGED") because this add-on has its own host key.  Remove the old entry from `known_hosts` on every affected node before proceeding:
> ```
> ssh-keygen -f '/root/.ssh/known_hosts' -R '<IP of your HomeAssistant Device>'
> ```

```
ssh <IP of your HomeAssistant Device> uname -a
```
* If you configured `Env_root_Password`, you will be prompted for it.  If you configured `Authorized_Keys`, no password prompt appears.
```
    This key is not known by any other names.
    Are you sure you want to continue connecting (yes/no/[fingerprint])?
```
* Type "YES" and press enter
* Repeat for each node in the cluster
5) Register your QDevice with the cluster.  You only need to run this command once on any of the cluster nodes.
```
pvecm qdevice setup <IP of your HomeAssistant Device>
```
* If you configured `Env_root_Password`, you will be prompted for it.  With `Authorized_Keys` no password prompt is expected.
* Make sure there were no errors
7) Verify the quorum and that the Add-on is voting
```
pvecm status
```
<img width="359" height="131" alt="image" src="https://github.com/user-attachments/assets/c528420c-b9b6-4666-8881-346ce022c8cc" />

* We can see the QDevice has a vote.  If it was added but unsuccessful, the vote count would be 0.

8) **Go back to Home Assistant addon configuration page and toggle 'OFF' "Initial_Setup" then restart the addon.  The SSH server is not started while Initial_Setup is OFF.**  Turn Initial_Setup back ON (and restart) any time you need to run `pvecm qdevice setup` again, for example after adding a node.

## Useful Commands and Information
* Removing the QDevice from your Proxmox cluster
```
pvecm qdevice remove
```
* Removing an old SSH Key associated with your QDevice's IP.  SSH host keys are now persisted in `/data`, so this is only needed if the add-on's data is wiped (e.g. uninstall/reinstall).  This command will be given to you as part of the error message in Proxmox
```
ssh-keygen -f "/root/.ssh/known_hosts" -R "<HomeAssistant Device IP>"
```
