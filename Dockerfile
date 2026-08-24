# One image built once and used by EVERY node — production principle:
# every machine in the cluster runs an identical configuration.
FROM eclipse-temurin:8-jdk-jammy

ARG HADOOP_VERSION=3.3.6
ENV HADOOP_HOME=/opt/hadoop \
    HADOOP_CONF_DIR=/etc/hadoop \
    HADOOP_HEAPSIZE_MAX=512 \
    PATH=/opt/hadoop/bin:/opt/hadoop/sbin:$PATH

# Hadoop 3 refuses to start daemons as root without these variables
ENV HDFS_NAMENODE_USER=root \
    HDFS_DATANODE_USER=root \
    HDFS_SECONDARYNAMENODE_USER=root \
    YARN_RESOURCEMANAGER_USER=root \
    YARN_NODEMANAGER_USER=root \
    MAPRED_HISTORYSERVER_USER=root

RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      openssh-server rsync procps curl krb5-user krb5-kdc krb5-admin-server && \
    rm -rf /var/lib/apt/lists/*

# Passwordless SSH between nodes (shared baked-in key — lab only)
RUN mkdir -p /var/run/sshd /root/.ssh && \
    ssh-keygen -A && \
    ssh-keygen -t rsa -b 4096 -f /root/.ssh/id_rsa -N "" && \
    cat /root/.ssh/id_rsa.pub >> /root/.ssh/authorized_keys && \
    chmod 700 /root/.ssh && chmod 600 /root/.ssh/authorized_keys && \
    printf "Host *\n  StrictHostKeyChecking no\n  UserKnownHostsFile /dev/null\n" > /root/.ssh/config && \
    sed -i 's/#PermitRootLogin prohibit-password/PermitRootLogin yes/' /etc/ssh/sshd_config

# dlcdn.apache.org is the official Apache CDN — much faster than archive.apache.org,
# especially from Asia. Falls back automatically to nearest mirror.
RUN curl -fSL "https://dlcdn.apache.org/hadoop/common/hadoop-${HADOOP_VERSION}/hadoop-${HADOOP_VERSION}.tar.gz" \
      -o /tmp/hadoop.tar.gz && \
    tar -xzf /tmp/hadoop.tar.gz -C /opt && \
    mv /opt/hadoop-${HADOOP_VERSION} /opt/hadoop && \
    rm /tmp/hadoop.tar.gz && \
    cp -r /opt/hadoop/etc/hadoop /etc/hadoop

# Our files OVERLAY the defaults — exactly how a real cluster is configured
COPY config/ /etc/hadoop/
COPY krb5.conf /etc/krb5.conf
COPY kdc-provision.sh /kdc-provision.sh
COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh /kdc-provision.sh && mkdir -p /data/hdfs/namenode /data/hdfs/datanode /data/tmp

ENTRYPOINT ["/entrypoint.sh"]
