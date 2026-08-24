#!/usr/bin/env bash
# This script plays the role of systemd on a real machine: start the right
# services for this node based on its hostname.
set -e
NODE=$(hostname -s)
REALM=LAB.LOCAL
KEYTAB_DIR=/etc/security/keytabs

# ---------- KDC node: a standalone Kerberos server ----------
if [ "$NODE" = "kdc" ]; then
  # Create the realm database on first run (-s: stash master key, kept in the kdcdb volume)
  [ -f /var/kerberos/krb5kdc/principal ] || kdb5_util create -r $REALM -s -P labmasterkey
  krb5kdc -r $REALM
  /kdc-provision.sh
  echo "[kdc] KDC running — realm $REALM"
  tail -f /dev/null
fi

# ---------- Hadoop nodes ----------
/usr/sbin/sshd

# Wait for the KDC to hand out keytabs (each daemon reads its keytab at startup)
for i in $(seq 1 60); do
  [ -f $KEYTAB_DIR/.done ] && break
  sleep 2
done
[ -f $KEYTAB_DIR/.done ] || { echo "[$NODE] keytabs from KDC NOT found — check the kdc container"; exit 1; }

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
