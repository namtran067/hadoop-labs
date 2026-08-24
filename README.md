# Hadoop Cluster Lab — Kerberized, 5-node on Docker

Hadoop 3.3.6 fully-distributed **with security enabled (Kerberos)**: `kdc` (Kerberos KDC) + `master` (NameNode + ResourceManager + JobHistory) + `worker1-3` (DataNode + NodeManager). Each container is a standalone "machine": its own hostname, disk (volume), daemons auto-started like systemd — and now its own **Kerberos identity (principal + keytab)**, just like a production cluster.

```
kdc (Kerberos) — realm LAB.LOCAL, issues principals + keytabs to every node
master ── nn/, rm/, jhs/, HTTP/ principals
worker1-3 ── dn/, nm/, HTTP/ principals
Every RPC/Web connection now requires a Kerberos ticket: "Security is on"
```

## RAM requirements

4 nodes × 7GB + KDC ≈ **29GB** → allocate Docker Desktop ≥ 30GB (Settings → Resources → Memory). On smaller machines: lower `mem_limit` and `yarn.nodemanager.resource.memory-mb` (the total for 4 nodes + KDC must fit the memory allotted to Docker).

## Startup (full clean — switching security on requires a re-format)

```bash
docker compose down -v
docker compose up -d --build
# The KDC issues keytabs first; nodes wait for them before starting daemons (~1 minute)
docker ps --format '{{.Names}}: {{.Status}}'   # 5 containers: kdc, master, worker1-3 all Up
docker exec master jps                          # NameNode, ResourceManager, JobHistoryServer
```

## Working with the cluster — like an admin on a secured production cluster

```bash
docker exec -it master bash       # "log into" the master machine

kinit -kt /etc/security/keytabs/root.keytab root   # GET A TICKET — required before anything else
klist                                              # check the ticket is still valid
```

Now every command works as usual:

```bash
hdfs dfsadmin -report | head -5                   # must show "Security is on"
hdfs dfs -mkdir -p /user/root
hdfs dfs -put /etc/hosts .
hadoop jar $HADOOP_HOME/share/hadoop/mapreduce/hadoop-mapreduce-examples-*.jar pi 2 500
```

Try running **without** kinit (fresh `docker exec` shell): `hdfs dfs -ls /` fails with `GSSException`/`Failed on local exception` — that is Kerberos blocking you, something that never happened in anonymous mode.

Tickets expire (default 24h) or after `docker restart master` → run `kinit` again.

## Web UIs now require authentication (SPNEGO)

Your Mac has no ticket in the LAB.LOCAL realm, so several UI pages return 401 — **exactly how production behaves**. Inspect metrics with curl from inside a container (where a ticket exists):

```bash
docker exec master curl --negotiate -u : "http://master:9870/jmx?qry=Hadoop:service=NameNode,name=NameNodeInfo" | head -40
docker exec master curl --negotiate -u : "http://master:8088/ws/v1/cluster/info"
```

## Real-world scenarios to test

**1. Sudden node death** — data must survive, the cluster self-heals:
```bash
docker stop worker2
docker exec master hdfs dfsadmin -report | grep -E "Live|Dead"    # after ~66s: Live 2, Dead 1
docker start worker2                                              # back: Live 3
```

**2. Graceful node removal (decommission):**
```bash
docker exec master bash -c 'echo worker3 > /etc/hadoop/exclude'
docker exec master hdfs dfsadmin -refreshNodes
# worker3: Decommissioned → only then may you docker stop worker3
```

**3. Full cluster restart** — data survives thanks to volumes:
```bash
docker compose down && docker compose up -d
docker exec -it master bash -c 'kinit -kt /etc/security/keytabs/root.keytab root && hdfs dfs -ls /user/root'
```

**4. KDC dies** — a lesson in KDC dependency (production runs replicated KDCs):
```bash
docker stop kdc
# the cluster keeps running on existing tickets/tokens, but you cannot renew or kinit
docker start kdc
```

**5. Adding a new node** — now includes the Kerberos steps, like production: add a `worker4` service in compose (volume dn4 + keytabs ro + depends_on), add `worker4` to `config/workers`, **and** in `kdc-provision.sh` add principals `dn/worker4`, `nm/worker4`, `HTTP/worker4` and ktadd them into `dn.keytab`/`nm.keytab`/`http.keytab` — then delete the `keytabs` and `kdcdb` volumes to re-provision from scratch.

## Changing configuration

Edit files in `config/` → `docker compose up -d --build` (metadata persists; `-v` only needed when changing the realm/identities).

## Common issues

| Symptom | Fix |
|---|---|
| Node logs "keytabs NOT found from KDC" | `docker logs kdc` — KDC failed to provision; wait or restart the node |
| `GSSException ... No valid credentials` | No kinit yet, or the ticket expired → `kinit -kt /etc/security/keytabs/root.keytab root` |
| `Server not found in Kerberos database` | Missing principal (e.g. added worker4 but forgot to create its principal on the KDC) |
| `Clock skew too great` | Clock drift — Docker uses the host clock so this is rare; `docker restart` the node |
| `Live datanodes: 0` | `docker logs worker1`; usually kdc/master not ready yet — the DataNode retries on its own |
| Container OOM-killed | Raise Docker Desktop memory or lower `mem_limit` + `yarn.nodemanager.resource.memory-mb` |

## What's still simplified compared to real production

- **LinuxContainerExecutor**: production runs tasks as the submitting user's real identity (cgroups, secured); this lab uses DefaultContainerExecutor for simplicity
- **Per-service keytabs distributed via scp/Ansible**: the lab shares a single volume
- **SSL/TLS** (rpc.protection=privacy, HTTPS UIs): the lab only does authentication
- **Replicated KDC + kprop**: the lab runs a single KDC
- NameNode HA · rack awareness · multiple disks per DataNode
