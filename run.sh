#!/usr/bin/with-contenv bashio
# shellcheck shell=bash
set -e

#### Stop SSH Server ####
bashio::log.info "Stopping SSH Server"
service ssh stop

#### Persist SSH host keys in /data (so the host key survives reinstall/rebuild) ####
bashio::log.info "Persisting SSH host keys in /data/ssh"
mkdir -p /data/ssh
if ! ls /data/ssh/ssh_host_* >/dev/null 2>&1; then
  if ! ls /etc/ssh/ssh_host_* >/dev/null 2>&1; then
    ssh-keygen -A
  fi
  cp -a /etc/ssh/ssh_host_* /data/ssh/
fi
for f in /data/ssh/ssh_host_*; do
  rm -f "/etc/ssh/$(basename "$f")"
  ln -s "$f" "/etc/ssh/$(basename "$f")"
done
chown root:root /data/ssh/ssh_host_*
chmod 600 /data/ssh/ssh_host_*_key
chmod 644 /data/ssh/ssh_host_*.pub

#### Get Initial Setup status from configuration page ####
INITIAL_SETUP=$(bashio::config 'Initial_Setup')

#### Create SSH Config File ####
bashio::log.info "Creating 'sshd_config' File"
bashio::log.info "SSH Port: $(bashio::config 'SSH_Port')"
echo "Port $(bashio::config 'SSH_Port')" > /etc/ssh/sshd_config
echo "AuthorizedKeysFile .ssh/authorized_keys" >> /etc/ssh/sshd_config
if [ "$INITIAL_SETUP" == true ]; then
  bashio::log.warning "Initial Setup is ENABLED. Please DISABLE Initial Setup if your QDevice has already been added to the cluster."
  bashio::log.warning "Initial Setup: Root login is allowed via SSH!"
  if bashio::config.has_value 'Env_root_Password'; then
    echo "PermitRootLogin yes" >> /etc/ssh/sshd_config
  else
    # No password configured: root may only log in with a public key
    echo "PermitRootLogin prohibit-password" >> /etc/ssh/sshd_config
  fi
else
  echo "PermitRootLogin no" >> /etc/ssh/sshd_config
fi
echo "StrictModes yes" >> /etc/ssh/sshd_config
echo "PubkeyAuthentication yes" >> /etc/ssh/sshd_config
echo "PasswordAuthentication no" >> /etc/ssh/sshd_config
echo "UsePAM yes" >> /etc/ssh/sshd_config
echo "Subsystem sftp internal-sftp" >> /etc/ssh/sshd_config

#### Install root authorized keys (alternative to the root password) ####
# The option may contain several keys, one per line (blank lines and '#' comments are ignored).
# Optional, and only used while Initial_Setup is ON (root SSH login is disabled otherwise).
# When used, it is the source of truth: /root/.ssh/authorized_keys is rewritten on every start.
if [ "$INITIAL_SETUP" != true ]; then
  if bashio::config.has_value 'Authorized_Keys'; then
    bashio::log.info "Initial Setup is disabled: Authorized_Keys is ignored"
  fi
elif bashio::config.has_value 'Authorized_Keys'; then
  AUTH_TMP="$(mktemp)"
  KEY_COUNT=0
  LINE_NO=0
  while IFS= read -r line || [ -n "$line" ]; do
    LINE_NO=$((LINE_NO + 1))
    line="$(printf '%s' "$line" | tr -d '\r' | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
    case "$line" in
      ''|'#'*) continue ;;
    esac
    if printf '%s\n' "$line" | ssh-keygen -l -f /dev/stdin >/dev/null 2>&1; then
      printf '%s\n' "$line" >> "$AUTH_TMP"
      KEY_COUNT=$((KEY_COUNT + 1))
    else
      bashio::log.warning "Authorized_Keys line ${LINE_NO} is not a valid public key and was skipped"
    fi
  done <<< "$(bashio::config 'Authorized_Keys')"
  if [ "$KEY_COUNT" -gt 0 ]; then
    install -d -m 700 -o root -g root /root/.ssh
    install -m 600 -o root -g root "$AUTH_TMP" /root/.ssh/authorized_keys
    bashio::log.info "Installed ${KEY_COUNT} authorized key(s) for root"
  else
    bashio::log.warning "Authorized_Keys is set but contains no valid keys; /root/.ssh/authorized_keys was not changed"
  fi
  rm -f "$AUTH_TMP"
fi

#### Start SSH Server (Required for Setup) ####
bashio::log.info "Starting SSH Server"
service ssh start

#### Set Environment 'root' Password ####
if bashio::config.has_value 'Env_root_Password'; then
  bashio::log.info "Setting 'root' password"
  ROOT_PWD="$(bashio::config 'Env_root_Password')"
  echo "root:${ROOT_PWD}" | chpasswd
else
  # Lock the password in case one was set by an earlier run; key login still works
  bashio::log.info "No 'root' password configured; password login is locked"
  passwd -l root >/dev/null
  if [ "$INITIAL_SETUP" == true ] && ! bashio::config.has_value 'Authorized_Keys'; then
    bashio::log.warning "Initial Setup is enabled but neither Env_root_Password nor Authorized_Keys is set: nobody can log in as root"
  fi
fi

#### Start corosync-qnetd in foreground mode + options ####
bashio::log.info "Run corosync-qnetd in foreground:"
bashio::log.info "  using -p $(bashio::config 'Corosync_Port')"
bashio::log.info "  using -s $(bashio::config 'Server_TLS')"
bashio::log.info "  using -c $(bashio::config 'Client_TLS')"
DEBUG=$(bashio::config 'Debug')
bashio::log.info "  using -d ${DEBUG}"
#Stop Daemon(background) Service
service corosync-qnetd stop

#Persist qnetd certificates/database in /data
if [ ! -d /data/qnetd ]; then
  if [ -d /etc/corosync/qnetd ]; then
    cp -a /etc/corosync/qnetd /data/qnetd
  else
    mkdir -p /data/qnetd
  fi
fi
rm -rf /etc/corosync/qnetd
ln -s /data/qnetd /etc/corosync/qnetd
chown -R coroqnetd:coroqnetd /data/qnetd

#Start in foreground mode [-f] (required for add-on to run in HA) plus other options
corosync-qnetd -f "$([ "${DEBUG}" = "true" ] && echo "-d")" -p "$(bashio::config 'Corosync_Port')" -s "$(bashio::config 'Server_TLS')" -c "$(bashio::config 'Client_TLS')"

