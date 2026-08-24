#!/usr/bin/env bash
# This script plays the role of systemd on a real machine: start the right
# services for this node based on its hostname.
set -euo pipefail

NODE=$(hostname -s)
REALM=LAB.LOCAL
KEYTAB_DIR=/etc/security/keytabs

# ── KDC node: a standalone Kerberos server ────────────────────────────────────
if [ "$NODE" = "kdc" ]; then
  # Create the realm database on first run (-s: stash master key, kept in the kdcdb volume)
  [ -f /var/kerberos/krb5kdc/principal ] || kdb5_util create -r "$REALM" -s -P labmasterkey

  # BUG FIX: run krb5kdc in the background (&) so the shell continues.
  # Without the &, krb5kdc blocks and /kdc-provision.sh is never called,
  # so keytabs are never created and every Hadoop node times out and exits.
  krb5kdc -r "$REALM" -n &
  KDC_PID=$!

  # Wait until the KDC database is ready to accept kadmin.local commands
  echo "[kdc] Waiting for KDC to become ready..."
  for i in $(seq 1 30); do
    kadmin.local -r "$REALM" -q "listprincs" >/dev/null 2>&1 && break
    sleep 1
  done

  /kdc-provision.sh
  echo "[kdc] KDC running — realm $REALM"
  wait "$KDC_PID"
  exit $?
fi

# ── Hadoop nodes (master / worker*) ──────────────────────────────────────────
/usr/sbin/sshd

# Wait for the KDC to hand out keytabs (each daemon reads its keytab at startup)
echo "[$NODE] Waiting for keytabs from KDC..."
for i in $(seq 1 60); do
  [ -f "$KEYTAB_DIR/.done" ] && break
  sleep 2
done
[ -f "$KEYTAB_DIR/.done" ] || { echo "[$NODE] keytabs from KDC NOT found — check the kdc container"; exit 1; }

# Format the NameNode only on first run (kept in a volume). Formatting twice = broken clusterID
if [ "$NODE" = "master" ] && [ ! -d /data/hdfs/namenode/current ]; then
  hdfs namenode -format -force -nonInteractive
fi

case "$NODE" in
  master)
    hdfs   --daemon start namenode
    yarn   --daemon start resourcemanager
    mapred --daemon start historyserver
    ;;
  worker*)
    hdfs --daemon start datanode
    yarn --daemon start nodemanager
    ;;
  *) echo "Hostname '$NODE' is invalid (kdc | master | workerN)"; exit 1 ;;
esac

echo "[$NODE] daemons started — logs: /opt/hadoop/logs/"
tail -f /dev/null
