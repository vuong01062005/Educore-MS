#!/bin/bash
# Dung ha tang v2 sau khi chay ./stack.sh:  bash setup-v2.sh   (user stack)
#   - 3 may MySQL 8.4 thanh InnoDB Cluster (tu dong failover)
#   - 2 may web chay MySQL Router + 4 microservice (auth, account, course, enrollment)
#   - 2 may lb chay HAProxy + Keepalived (VIP 10.0.0.30), dinh tuyen theo duong dan
# Chay trong thu muc chua file nay (can db/ va haproxy/ ben canh).
set -eo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
UD=$(mktemp -d)   # thu muc tam rieng cho user-data (tranh loi quyen voi file /tmp cu)
IMG=~/noble-server-cloudimg-amd64.img; KEY=~/mykey.pem; WIFI=wlp2s0

# --- Cau hinh (doi bang bien moi truong, vi du REGISTRY=tenban bash setup-v2.sh) ---
REGISTRY=${REGISTRY:-madlwavre}          # Docker Hub namespace, 4 repo educore-* phai o che do Public
TAG=${TAG:-2.0}
MYSQL_IMAGE=${MYSQL_IMAGE:-mysql:8.4}
ROUTER_IMAGE=${ROUTER_IMAGE:-container-registry.oracle.com/mysql/community-router:8.4}   # Docker Hub mysql/mysql-router khong co tag 8.4
DB_PASS=${DB_PASS:-rootpass}
SVC_PASS=$(openssl rand -hex 12)         # mat khau cac user account_svc, course_svc, enrollment_svc
JWT_SECRET=$(openssl rand -hex 32)
INTERNAL_KEY=$(openssl rand -hex 16)

for f in db/init.sql db/create-cluster.sh haproxy/haproxy.cfg; do
  [ -f "$HERE/$f" ] || { echo "Thieu $HERE/$f. Chay script trong thu muc educore-ms day du."; exit 1; }
done
cd /opt/stack/devstack

echo "== 1. Mang tren host"
sudo sysctl -w net.ipv4.ip_forward=1 >/dev/null
sudo iptables -C FORWARD -s 172.24.4.0/24 -j ACCEPT 2>/dev/null || sudo iptables -I FORWARD -s 172.24.4.0/24 -j ACCEPT
sudo iptables -C FORWARD -d 172.24.4.0/24 -j ACCEPT 2>/dev/null || sudo iptables -I FORWARD -d 172.24.4.0/24 -j ACCEPT
sudo iptables -t nat -C POSTROUTING -s 172.24.4.0/24 -o $WIFI -j MASQUERADE 2>/dev/null || sudo iptables -t nat -A POSTROUTING -s 172.24.4.0/24 -o $WIFI -j MASQUERADE

echo "== 2. Image va flavor (admin)"
unset $(env | grep ^OS_ | cut -d= -f1) 2>/dev/null || true   # bo bien OS_* cu (vi du OS_AUTH_URL tro nham cong 5000)
source openrc admin admin >/dev/null
T=$(openstack network show public -f value -c provider:network_type)
[ "$T" = flat ] || { echo "Mang public la '$T', phai la flat: xoa dong Q_USE_PROVIDERNET_FOR_PUBLIC trong local.conf roi stack lai"; exit 1; }
openstack flavor show m1.web >/dev/null 2>&1 || openstack flavor create --ram 1024 --vcpus 1 --disk 10 m1.web >/dev/null
openstack flavor show m1.db  >/dev/null 2>&1 || openstack flavor create --ram 2048 --vcpus 1 --disk 10 m1.db  >/dev/null
openstack flavor show m1.svc >/dev/null 2>&1 || openstack flavor create --ram 2048 --vcpus 1 --disk 10 m1.svc >/dev/null
if ! openstack image show ubuntu-24.04 >/dev/null 2>&1; then
  [ -f $IMG ] || wget -O $IMG https://cloud-images.ubuntu.com/noble/current/noble-server-cloudimg-amd64.img
  openstack image create ubuntu-24.04 --file $IMG --disk-format qcow2 --container-format bare --public >/dev/null
fi

echo "== 3. Keypair, security group theo vai tro, DNS (demo)"
unset $(env | grep ^OS_ | cut -d= -f1) 2>/dev/null || true
source openrc demo demo >/dev/null
EXISTING=$(openstack server list -f value -c Name)
if echo "$EXISTING" | grep -qxE 'lb|lb2|web1|web2|db|db-replica|db1|db2|db3'; then
  echo "Con may ao cua ban cu. Chay: bash $HERE/teardown.sh roi chay lai script nay."; exit 1
fi
openstack keypair show mykey >/dev/null 2>&1 || { rm -f $KEY; openstack keypair create --private-key $KEY mykey >/dev/null; chmod 400 $KEY; }

mksg() { openstack security group show $1 >/dev/null 2>&1 || openstack security group create --description "$2" $1 >/dev/null; }
mksg sg-lb  "LB tier: public 80/443 + SSH quan tri + VRRP + 8080 noi bo"
mksg sg-web "App tier: nhan 3001-3004 tu lb, SSH tu mang noi bo"
mksg sg-db  "DB tier: chi nhan 3306 tu web va giua cac may db"

sgrule() { openstack security group rule create "$@" >/dev/null 2>&1 || true; }
sgrule --proto tcp --dst-port 22  --remote-ip 0.0.0.0/0  sg-lb
sgrule --proto tcp --dst-port 80  --remote-ip 0.0.0.0/0  sg-lb
sgrule --proto tcp --dst-port 443 --remote-ip 0.0.0.0/0  sg-lb
sgrule --proto icmp --remote-ip 0.0.0.0/0                sg-lb
sgrule --proto 112 --remote-ip 10.0.0.0/26               sg-lb
sgrule --proto tcp --dst-port 8080 --remote-group sg-web sg-lb      # service goi service qua HAProxy noi bo
sgrule --proto tcp --dst-port 3001:3004 --remote-group sg-lb sg-web
sgrule --proto tcp --dst-port 22   --remote-ip 10.0.0.0/26 sg-web
sgrule --proto icmp --remote-ip 10.0.0.0/26               sg-web
sgrule --proto tcp --dst-port 3306 --remote-group sg-web  sg-db     # MySQL Router tren web
sgrule --proto tcp --dst-port 3306 --remote-group sg-db   sg-db     # giua cac thanh vien cluster
sgrule --proto tcp --dst-port 22   --remote-ip 10.0.0.0/26 sg-db
sgrule --proto icmp --remote-ip 10.0.0.0/26               sg-db

openstack subnet set --no-dns-nameservers --dns-nameserver 8.8.8.8 --dns-nameserver 1.1.1.1 private-subnet

echo "== 4. Tao user-data (cloud-init)"
indent() { sed 's/^/      /'; }
hdr() { cat <<EOF
#cloud-config
manage_etc_hosts: true
bootcmd:
  - systemctl disable --now systemd-resolved
  - rm -f /etc/resolv.conf
  - printf 'nameserver 8.8.8.8\nnameserver 1.1.1.1\n' > /etc/resolv.conf
EOF
}

# Ba may DB giong nhau (server-id, IP khac nhau). Chi db1 (init=1) co init.sql va tao cluster.
dbdata() { # ten, server-id, ip, init(1|0)
{ hdr
  cat <<EOF
packages: [docker.io]
write_files:
  - path: /opt/cluster.cnf
    content: |
      [mysqld]
      server-id=$2
      report_host=$3
      gtid_mode=ON
      enforce_gtid_consistency=ON
EOF
  if [ "$4" = 1 ]; then
    echo "  - path: /opt/init.sql"; echo "    content: |"
    sed "s/__SVC_PASS__/$SVC_PASS/g" "$HERE/db/init.sql" | indent
    echo "  - path: /opt/create-cluster.sh"; echo "    permissions: '0700'"; echo "    content: |"
    sed "s/__DB_PASS__/$DB_PASS/g" "$HERE/db/create-cluster.sh" | indent
  fi
  INIT_MOUNT=""; [ "$4" = 1 ] && INIT_MOUNT="-v /opt/init.sql:/docker-entrypoint-initdb.d/init.sql"
  echo "runcmd:"
  echo "  - systemctl enable --now docker"
  echo "  - docker run -d --name mysql --network host --restart unless-stopped -e MYSQL_ROOT_PASSWORD=$DB_PASS -v dbdata:/var/lib/mysql -v /opt/cluster.cnf:/etc/mysql/conf.d/cluster.cnf $INIT_MOUNT $MYSQL_IMAGE"
  echo "  - until docker exec mysql mysqladmin ping -h127.0.0.1 --protocol=tcp -uroot -p$DB_PASS --silent 2>/dev/null; do sleep 2; done"
  if [ "$4" = 1 ]; then echo "  - 'nohup /opt/create-cluster.sh >>/var/log/create-cluster.log 2>&1 &'"; fi
} > $UD/ud-$1.yaml; }
dbdata db1 1 10.0.0.11 1
dbdata db2 2 10.0.0.12 0
dbdata db3 3 10.0.0.13 0

# May web: MySQL Router + 4 microservice, tat ca network_mode host (Router o 127.0.0.1:6446)
{ hdr; cat <<EOF
packages: [docker.io, docker-compose-v2]
write_files:
  - path: /opt/educore/docker-compose.yml
    permissions: '0600'
    content: |
      x-common: &common
        restart: unless-stopped
        network_mode: host
      x-env: &env
        DB_HOST: 127.0.0.1
        DB_PORT: "6446"
        JWT_SECRET: "$JWT_SECRET"
        INTERNAL_KEY: "$INTERNAL_KEY"
        INTERNAL_URL: http://10.0.0.30:8080
      services:
        router:
          <<: *common
          image: $ROUTER_IMAGE
          environment:
            MYSQL_HOST: 10.0.0.11
            MYSQL_PORT: "3306"
            MYSQL_USER: root
            MYSQL_PASSWORD: "$DB_PASS"
            MYSQL_INNODB_CLUSTER_MEMBERS: "3"
        auth:
          <<: *common
          image: $REGISTRY/educore-auth:$TAG
          environment:
            <<: *env
            PORT: "3001"
        account:
          <<: *common
          image: $REGISTRY/educore-account:$TAG
          environment:
            <<: *env
            PORT: "3002"
            DB_USER: account_svc
            DB_PASSWORD: "$SVC_PASS"
            DB_NAME: account_db
        course:
          <<: *common
          image: $REGISTRY/educore-course:$TAG
          environment:
            <<: *env
            PORT: "3003"
            DB_USER: course_svc
            DB_PASSWORD: "$SVC_PASS"
            DB_NAME: course_db
        enrollment:
          <<: *common
          image: $REGISTRY/educore-enrollment:$TAG
          environment:
            <<: *env
            PORT: "3004"
            DB_USER: enrollment_svc
            DB_PASSWORD: "$SVC_PASS"
            DB_NAME: enroll_db
runcmd:
  - systemctl enable --now docker
  - docker compose -f /opt/educore/docker-compose.yml up -d
EOF
} > $UD/ud-web.yaml

lbdata() { # ten, state, priority, ip minh, ip peer
{ hdr
  cat <<EOF
packages: [haproxy, keepalived]
write_files:
  - path: /etc/haproxy/haproxy.cfg
    defer: true
    content: |
EOF
  indent < "$HERE/haproxy/haproxy.cfg"
  cat <<EOF
  - path: /etc/keepalived/keepalived.conf
    defer: true
    content: |
      vrrp_script chk_haproxy {
          script "/usr/bin/pgrep -x haproxy"
          interval 2
          fall 2
          rise 2
      }
      vrrp_instance VI_1 {
          state $2
          interface ens3
          virtual_router_id 51
          priority $3
          advert_int 1
          unicast_src_ip $4
          unicast_peer {
              $5
          }
          virtual_ipaddress {
              10.0.0.30/26 dev ens3
          }
          track_script {
              chk_haproxy
          }
      }
runcmd:
  - systemctl restart haproxy
  - systemctl enable keepalived
  - systemctl restart keepalived
EOF
} > $UD/ud-$1.yaml; }
lbdata lb  MASTER 110 10.0.0.31 10.0.0.32
lbdata lb2 BACKUP 100 10.0.0.32 10.0.0.31

echo "== 5. Cong VIP va cong cua 2 load balancer"
openstack port create --network private --fixed-ip subnet=private-subnet,ip-address=10.0.0.30 --security-group sg-lb vip-port >/dev/null
openstack port create --network private --fixed-ip subnet=private-subnet,ip-address=10.0.0.31 --allowed-address ip-address=10.0.0.30 --security-group sg-lb lb-port >/dev/null
openstack port create --network private --fixed-ip subnet=private-subnet,ip-address=10.0.0.32 --allowed-address ip-address=10.0.0.30 --security-group sg-lb lb2-port >/dev/null

echo "== 6. Tao 7 may ao (db1, db2, db3, web1, web2, lb, lb2)"
NET=$(openstack network show private -f value -c id)
mk()   { openstack server create --image ubuntu-24.04 --flavor $5 --nic net-id=$NET,v4-fixed-ip=$2 --key-name mykey --security-group $4 --user-data $3 $1 >/dev/null; }
mklb() { openstack server create --image ubuntu-24.04 --flavor m1.web --nic port-id=$(openstack port show $1-port -f value -c id) --key-name mykey --user-data $UD/ud-$1.yaml $1 >/dev/null; }
mk db1  10.0.0.11 $UD/ud-db1.yaml sg-db  m1.db
mk db2  10.0.0.12 $UD/ud-db2.yaml sg-db  m1.db
mk db3  10.0.0.13 $UD/ud-db3.yaml sg-db  m1.db
mk web1 10.0.0.21 $UD/ud-web.yaml sg-web m1.svc
mk web2 10.0.0.22 $UD/ud-web.yaml sg-web m1.svc
mklb lb
mklb lb2

echo "== 7. Floating IP"
fip() { openstack floating ip create public --port $1 -f value -c floating_ip_address; }
VIP_FIP=$(fip vip-port); LB_FIP=$(fip lb-port); LB2_FIP=$(fip lb2-port)
sudo iptables -t nat -C PREROUTING -i $WIFI -p tcp --dport 80 -j DNAT --to-destination $VIP_FIP:80 2>/dev/null || \
  sudo iptables -t nat -A PREROUTING -i $WIFI -p tcp --dport 80 -j DNAT --to-destination $VIP_FIP:80

echo "== 8. Cho he thong san sang (khoang 10-15 phut: pull image, tao cluster, clone du lieu)"
for i in $(seq 1 90); do curl -sf --max-time 3 http://$VIP_FIP/health >/dev/null && { echo "Web da chay!"; break; }; sleep 10; done

cat <<EOF

Web (qua VIP):  http://$VIP_FIP
Tu may khac trong Wi-Fi: http://<IP Wi-Fi cua may>/
IP quan tri: lb=$LB_FIP  lb2=$LB2_FIP

Kiem thu chuc nang:  bash $HERE/tests/smoke-test.sh http://$VIP_FIP
Kiem thu failover DB: LB_FIP=$LB_FIP DB_PASS=$DB_PASS bash $HERE/tests/failover-test.sh http://$VIP_FIP

Xem cluster (ssh qua lb vao db1):
  ssh -i $KEY -o ProxyCommand="ssh -i $KEY -W %h:%p ubuntu@$LB_FIP" ubuntu@10.0.0.11 \\
    "sudo docker exec mysql mysql -uroot -p$DB_PASS -e 'SELECT MEMBER_HOST,MEMBER_ROLE,MEMBER_STATE FROM performance_schema.replication_group_members'"
Nhat ky tao cluster: /var/log/create-cluster.log tren db1.
Dien vao ~/.ssh/config (user malware): HostName cua "lb" la $LB_FIP, cua "lb2" la $LB2_FIP
Chep key cho user malware: sudo cp /opt/stack/mykey.pem ~malware/mykey.pem && sudo chown malware: ~malware/mykey.pem
EOF
