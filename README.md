# Hadoop Cluster Lab — 4 máy trên Docker

Hadoop 3.3.6 fully-distributed thu nhỏ: **master** (NameNode + ResourceManager + JobHistory) và **worker1-3** (DataNode + NodeManager). Mỗi container = 1 máy riêng có hostname, ổ đĩa (volume) và daemon tự khởi động như systemd — vận hành bằng đúng lệnh của cluster thật.

```
master ── fs.defaultFS / RM hostname (RPC, không phải SSH)
├── NameNode :9870        ├── ResourceManager :8088
└── JobHistory :19888
worker1-3 = DataNode :9864 + NodeManager — mỗi máy 1536MB/2 vcores cho YARN
```

## Khởi động

```bash
docker compose up -d --build        # lần đầu tải ~700MB, chờ vài phút
docker exec master jps              # đợi ~30s: NameNode, ResourceManager, JobHistoryServer
docker exec master hdfs dfsadmin -report | head -20   # Live datanodes: 3
```

Mọi thao tác hàng ngày làm **bên trong master** như một admin thật:

```bash
docker exec -it master bash
```

UI: `localhost:9870` (HDFS) · `localhost:8088` (YARN) · `localhost:19888` (JobHistory) · `localhost:9864-9866` (DataNode).
Mẹo: thêm `127.0.0.1 master worker1 worker2 worker3` vào `/etc/hosts` để các link liên node trong UI mở được từ browser.

## Thao tác cơ bản (chạy trong master)

```bash
hdfs dfs -mkdir -p /user/root
dd if=/dev/urandom of=/tmp/big.bin bs=1M count=200
hdfs dfs -put /tmp/big.bin /user/root/

hdfs fsck /user/root/big.bin -files -blocks -locations   # block nằm trên máy nào
hadoop jar $HADOOP_HOME/share/hadoop/mapreduce/hadoop-mapreduce-examples-*.jar pi 2 500
```

## Các tình huống thực tế để test

**1. Máy chết đột ngột** — dữ liệu phải sống, cluster tự chữa:
```bash
docker stop worker2
docker exec master hdfs dfsadmin -report | grep -E "Live|Dead"    # sau ~66s: Live 2, Dead 1
docker exec master hdfs fsck / | grep -i under                    # block được re-replicate
docker start worker2                                              # quay lại: Live 3
```

**2. Rút máy đúng chuẩn (decommission)** — sao dữ liệu đi trước khi tắt:
```bash
docker exec master bash -c 'echo worker3 > /etc/hadoop/exclude'
docker exec master hdfs dfsadmin -refreshNodes                   # worker3: Decommissioned
docker stop worker3
# phục hồi: docker start worker3 + xóa nội dung exclude + refreshNodes
```

**3. Restart cả cluster** — dữ liệu vẫn nguyên nhờ volumes:
```bash
docker compose down && docker compose up -d
```

**4. Xóa trắng như cluster mới lắp** (mất toàn bộ dữ liệu):
```bash
docker compose down -v && docker compose up -d
```

**5. Thêm máy mới** (mua máy gắn vào cụm): copy khối `worker3` trong `docker-compose.yml` thành `worker4` + volume `dn4`, thêm `worker4` vào `config/workers`, rồi `docker compose up -d --build`. Node mới tự đăng ký; cân bằng bằng `hdfs balancer`.

## Đổi cấu hình

Sửa file trong `config/` → `docker compose up -d --build` — tương đương đẩy cấu hình mới xuống mọi máy rồi restart dịch vụ trong production.

## Lỗi hay gặp

| Triệu chứng | Xử lý |
|---|---|
| `Live datanodes: 0` | Xem `docker logs worker1` — thường master chưa sẵn sàng, DataNode tự retry |
| Container bị OOM kill | Tăng RAM Docker Desktop (≥6GB) hoặc giảm `yarn.nodemanager.resource.memory-mb` |
| Port bận | Đổi port host trong `docker-compose.yml`, vd `"19870:9870"` |

## Bước tiếp theo gắn với production

NameNode HA (standby + JournalNodes + ZKFC) · rack awareness · Kerberos · Spark on YARN.
