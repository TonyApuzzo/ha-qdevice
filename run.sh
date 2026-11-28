#!/usr/bin/with-contenv bashio
# shellcheck shell=bash
set -e

# Authorized_Keys is a list option (one key per entry).  Entries are read straight from the
# options file; an entry that itself contains several lines is also accepted.
authorized_keys_list() {
  jq -r '(.Authorized_Keys // []) | if type == "array" then .[] else . end' /data/options.json 2>/dev/null || true
}
has_authorized_keys() {
  [ -n "$(authorized_keys_list | tr -d '[:space:]')" ]
}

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
echo "LogLevel VERBOSE" >> /etc/ssh/sshd_config
echo "PubkeyAuthentication yes" >> /etc/ssh/sshd_config
# Alpine's sshd is built without PAM, so a password login needs PasswordAuthentication.
# Only allow it during the initial setup, and only when a root password is configured.
if [ "$INITIAL_SETUP" == true ] && bashio::config.has_value 'Env_root_Password'; then
  echo "PasswordAuthentication yes" >> /etc/ssh/sshd_config
else
  echo "PasswordAuthentication no" >> /etc/ssh/sshd_config
fi
echo "Subsystem sftp /usr/lib/ssh/sftp-server" >> /etc/ssh/sshd_config

#### Install root authorized keys (alternative to the root password) ####
# The option may contain several keys, one per line (blank lines and '#' comments are ignored).
# Optional, and only used while Initial_Setup is ON (root SSH login is disabled otherwise).
# When used, it is the source of truth: /root/.ssh/authorized_keys is rewritten on every start.
if [ "$INITIAL_SETUP" != true ]; then
  if has_authorized_keys; then
    bashio::log.info "Initial Setup is disabled: Authorized_Keys is ignored"
  fi
elif has_authorized_keys; then
  AUTH_TMP="$(mktemp)"
  KEY_COUNT=0
  LINE_NO=0
  while IFS= read -r line || [ -n "$line" ]; do
    LINE_NO=$((LINE_NO + 1))
    line="$(printf '%s' "$line" | tr -d '\r' | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
    case "$line" in
      ''|'#'*) continue ;;
    esac
    printf '%s\n' "$line" > "$AUTH_TMP.one"
    if FP="$(ssh-keygen -l -f "$AUTH_TMP.one" 2>/dev/null)"; then
      printf '%s\n' "$line" >> "$AUTH_TMP"
      KEY_COUNT=$((KEY_COUNT + 1))
      bashio::log.info "Authorized key: ${FP}"
    else
      bashio::log.warning "Authorized_Keys line ${LINE_NO} is not a valid public key and was skipped"
    fi
  done <<< "$(authorized_keys_list)"
  if [ "$KEY_COUNT" -gt 0 ]; then
    chown root:root /root && chmod 700 /root   # sshd StrictModes requires a private home
    install -d -m 700 -o root -g root /root/.ssh
    install -m 600 -o root -g root "$AUTH_TMP" /root/.ssh/authorized_keys
    bashio::log.info "Installed ${KEY_COUNT} authorized key(s) for root"
  else
    bashio::log.warning "Authorized_Keys is set but contains no valid keys; /root/.ssh/authorized_keys was not changed"
  fi
  rm -f "$AUTH_TMP" "$AUTH_TMP.one"
fi

#### Start SSH Server (Required for Setup) ####
# Root is the only account that is ever used over SSH and root login is disabled unless
# Initial_Setup is ON, so there is no reason to run sshd (attack surface) otherwise.
if [ "$INITIAL_SETUP" == true ]; then
  bashio::log.info "Starting SSH Server"
  mkdir -p /run/sshd
  # -e: log to stderr so authentication failures show up in the add-on log (no syslog here)
  /usr/sbin/sshd -e
else
  bashio::log.info "Initial Setup is disabled: SSH Server is not started"
fi

#### Set Environment 'root' Password ####
if bashio::config.has_value 'Env_root_Password'; then
  bashio::log.info "Setting 'root' password"
  ROOT_PWD="$(bashio::config 'Env_root_Password')"
  echo "root:${ROOT_PWD}" | chpasswd
else
  # Disable password login in case one was set by an earlier run; key login still works.
  # ('*' rather than '!': sshd without PAM refuses locked accounts even for key logins)
  bashio::log.info "No 'root' password configured; password login is disabled"
  echo 'root:*' | chpasswd -e
  if [ "$INITIAL_SETUP" == true ] && ! has_authorized_keys; then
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

#Persist qnetd certificates/database in /data (the image ships without a certificate database)
mkdir -p /data/qnetd /etc/corosync /run/corosync-qnetd
rm -rf /etc/corosync/qnetd
ln -s /data/qnetd /etc/corosync/qnetd
if [ ! -d /data/qnetd/nssdb ]; then
  bashio::log.info "Initializing the qnetd certificate database (first start; this can take a while)"
  corosync-qnetd-certutil -i
fi
chown -R coroqnetd:coroqnetd /data/qnetd /run/corosync-qnetd

#Start in foreground mode [-f] (required for add-on to run in HA) plus other options
corosync-qnetd -f "$([ "${DEBUG}" = "true" ] && echo "-d")" -p "$(bashio::config 'Corosync_Port')" -s "$(bashio::config 'Server_TLS')" -c "$(bashio::config 'Client_TLS')"

