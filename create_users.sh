#!/usr/bin/env bash
# create_users.sh
# Purpose: Read "username;group1,group2" lines and create/update users accordingly.
# Usage: run as root:  ./create_users.sh users.txt
# Requirements satisfied:
#  - skips blank lines and lines starting with #
#  - creates primary group = username
#  - creates supplementary groups
#  - creates home dir /home/username if missing, sets ownership and permissions
#  - generates 12-char random password, sets it, stores credentials in /var/secure/user_passwords.txt (600)
#  - logs to /var/log/user_management.log (600)
#  - handles existing users/groups gracefully
#  - prints clear messages
set -euo pipefail

INPUT_FILE="${1:-users.txt}"
LOGFILE="/var/log/user_management.log"
PW_DIR="/var/secure"
PWFILE="$PW_DIR/user_passwords.txt"

# Must run as root
if [[ $EUID -ne 0 ]]; then
  echo "ERROR: This script must be run as root. Use sudo." >&2
  exit 1
fi

# Ensure directories and files exist with secure permissions
mkdir -p "$PW_DIR"
touch "$PWFILE" "$LOGFILE"
chown root:root "$PW_DIR" "$PWFILE" "$LOGFILE" || true
chmod 700 "$PW_DIR"
chmod 600 "$PWFILE" "$LOGFILE"

log() {
  # log both to logfile and print a concise console line
  local message="$1"
  local ts
  ts="$(date '+%F %T')"
  echo "$ts - $message" >> "$LOGFILE"
  echo "$message"
}

# trim whitespace helper
trim() {
  local var="$*"
  # remove leading/trailing whitespace
  var="${var#"${var%%[![:space:]]*}"}"
  var="${var%"${var##*[![:space:]]}"}"
  printf "%s" "$var"
}

# password generator: 12 characters, alphanumeric
generate_password() {
  # use /dev/urandom; ensure only readable chars
  local pw
  pw="$(tr -dc 'A-Za-z0-9' </dev/urandom | head -c 12 || true)"
  # fallback if generator fails
  if [[ -z "$pw" ]]; then
    pw="$(date +%s%N | sha256sum | head -c 12)"
  fi
  printf "%s" "$pw"
}

if [[ ! -f "$INPUT_FILE" ]]; then
  echo "ERROR: Input file '$INPUT_FILE' not found." >&2
  exit 2
fi

log "Starting user creation from $INPUT_FILE"

# Read file line-by-line (preserve whitespace in read)
while IFS= read -r rawline || [[ -n "$rawline" ]]; do
  # Normalize CRLF and trim
  line="$(echo "$rawline" | tr -d '\r')"
  line="$(trim "$line")"

  # Skip blank lines and comments
  [[ -z "$line" ]] && continue
  case "$line" in
    \#*) log "Skipped comment line"; continue ;;
  esac

  # Parse: username;group1,group2
  IFS=';' read -r username grouplist <<< "$line"
  username="$(trim "$username")"
  grouplist="$(trim "$grouplist")"

  if [[ -z "$username" ]]; then
    log "Skipping malformed line (no username): $rawline"
    continue
  fi

  log "Processing user: $username"

  # Create primary group with same name if missing
  if ! getent group "$username" >/dev/null; then
    if groupadd "$username"; then
      log "Created primary group: $username"
    else
      log "ERROR: Failed to create group $username — skipping user $username"
      continue
    fi
  else
    log "Primary group $username already exists"
  fi

  # Prepare supplementary groups (clean whitespace around commas)
  extra_groups=""
  if [[ -n "$grouplist" ]]; then
    # remove spaces around commas and trailing/leading spaces
    grouplist_clean="$(echo "$grouplist" | sed 's/[[:space:]]*,[[:space:]]*/,/g' | sed 's/^,//;s/,$//')"
    IFS=',' read -ra GL <<< "$grouplist_clean"
    for g in "${GL[@]}"; do
      g="$(trim "$g")"
      [[ -z "$g" ]] && continue
      # skip if equals username (already primary)
      if [[ "$g" == "$username" ]]; then
        continue
      fi
      if ! getent group "$g" >/dev/null; then
        if groupadd "$g"; then
          log "Created group: $g"
        else
          log "ERROR: Failed to create group $g (for user $username)"
          # continue anyway to attempt user creation
        fi
      fi
      if [[ -z "$extra_groups" ]]; then
        extra_groups="$g"
      else
        extra_groups+=",${g}"
      fi
    done
  fi

  # If user exists, update groups and ensure home
  if id "$username" &>/dev/null; then
    log "User $username already exists — updating groups & home"

    # ensure primary group is username
    current_primary_group="$(id -gn "$username" 2>/dev/null || echo "")"
    if [[ "$current_primary_group" != "$username" ]]; then
      if usermod -g "$username" "$username"; then
        log "Set primary group of $username to $username"
      else
        log "ERROR: Failed to set primary group for $username"
      fi
    fi

    # Add to supplementary groups if any
    if [[ -n "$extra_groups" ]]; then
      # usermod -a -G takes comma-separated list
      if usermod -a -G "$extra_groups" "$username"; then
        log "Added $username to groups: $extra_groups"
      else
        log "ERROR: Failed to add $username to groups: $extra_groups"
      fi
    fi

    # Ensure home dir exists
    homedir="/home/$username"
    if [[ ! -d "$homedir" ]]; then
      if mkdir -p "$homedir"; then
        chown "$username:$username" "$homedir"
        chmod 750 "$homedir"
        log "Created home directory $homedir for existing user $username"
      else
        log "ERROR: Failed to create home directory $homedir for $username"
      fi
    fi

  else
    # Create new user
    homedir="/home/$username"
    # Build useradd command
    cmd=(useradd -m -d "$homedir" -s /bin/bash -g "$username")
    if [[ -n "$extra_groups" ]]; then
      cmd+=(-G "$extra_groups")
    fi
    cmd+=("$username")

    if "${cmd[@]}"; then
      log "Created user $username (home: $homedir)"
      # Ensure ownership and permissions
      chown "$username:$username" "$homedir" || true
      chmod 750 "$homedir" || true
      log "Set ownership and permissions for $homedir"
    else
      log "ERROR: Failed to create user $username"
      continue
    fi
  fi

  # Generate and set password
  password="$(generate_password)"
  if echo "$username:$password" | chpasswd; then
    log "Set password for $username"
    # Save to password file
    echo "$username:$password" >> "$PWFILE"
    chmod 600 "$PWFILE"
    log "Saved credentials for $username to $PWFILE"
  else
    log "ERROR: Failed to set password for $username"
  fi

done < "$INPUT_FILE"

log "Completed processing $INPUT_FILE"