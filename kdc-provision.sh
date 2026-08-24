#!/usr/bin/env bash
# Runs on the KDC node: creates principals for every daemon and writes keytabs to /keytabs.
# Equivalent to an admin using kadmin to create service accounts and scp-ing keytabs
# to each machine.
set -e
REALM=LAB.LOCAL
KT=/keytabs

if [ -f $KT/.done ]; then
  echo "[kdc] keytabs already provisioned — skipping"
  exit 0
fi

echo "[kdc] Creating principals..."
# user running jobs (kinit with a keytab)
kadmin.local -q "addprinc -randkey root@${REALM}"
# daemons on master
kadmin.local -q "addprinc -randkey nn/master@${REALM}"
kadmin.local -q "addprinc -randkey rm/master@${REALM}"
kadmin.local -q "addprinc -randkey jhs/master@${REALM}"
# daemons on workers
for w in worker1 worker2 worker3; do
  kadmin.local -q "addprinc -randkey dn/$w@${REALM}"
  kadmin.local -q "addprinc -randkey nm/$w@${REALM}"
done
# HTTP/_HOST: SPNEGO principal for every node's Web UI
for h in master worker1 worker2 worker3; do
  kadmin.local -q "addprinc -randkey HTTP/$h@${REALM}"
done

echo "[kdc] Exporting keytabs..."
kadmin.local -q "ktadd -k $KT/root.keytab root@${REALM}"
kadmin.local -q "ktadd -k $KT/nn.keytab  nn/master@${REALM}"
kadmin.local -q "ktadd -k $KT/rm.keytab  rm/master@${REALM}"
kadmin.local -q "ktadd -k $KT/jhs.keytab jhs/master@${REALM}"
kadmin.local -q "ktadd -k $KT/dn.keytab dn/worker1@${REALM} dn/worker2@${REALM} dn/worker3@${REALM}"
kadmin.local -q "ktadd -k $KT/nm.keytab nm/worker1@${REALM} nm/worker2@${REALM} nm/worker3@${REALM}"
kadmin.local -q "ktadd -k $KT/http.keytab HTTP/master@${REALM} HTTP/worker1@${REALM} HTTP/worker2@${REALM} HTTP/worker3@${REALM}"

chmod 644 $KT/*.keytab
touch $KT/.done
echo "[kdc] Keytabs provisioned"
