#!/bin/bash
# Kiem thu failover: ghi lien tuc vao DB qua VIP, tat primary, do thoi gian gian doan.
#   LB_FIP=<floating IP cua lb> DB_PASS=rootpass bash tests/failover-test.sh http://<VIP>
BASE=${1:?can URL, vi du http://172.24.4.xx}
: "${LB_FIP:?can LB_FIP (floating IP cua lb de nhay SSH vao DB)}"
KEY=${KEY:-$HOME/mykey.pem}; DB_PASS=${DB_PASS:-rootpass}
SSH_OPTS=(-i "$KEY" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR
          -o "ProxyCommand=ssh -i $KEY -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -W %h:%p ubuntu@$LB_FIP")
dbssh() { ssh "${SSH_OPTS[@]}" ubuntu@"$1" "${@:2}"; }
members() { dbssh "$1" "sudo docker exec mysql mysql -uroot -p$DB_PASS -N -e \"SELECT MEMBER_HOST, MEMBER_ROLE, MEMBER_STATE FROM performance_schema.replication_group_members ORDER BY MEMBER_HOST\" 2>/dev/null"; }

echo "== Cluster truoc khi tat"
for ip in 10.0.0.11 10.0.0.12 10.0.0.13; do OUT=$(members $ip) && break; done
echo "$OUT"
PRIMARY=$(echo "$OUT" | awk '$2=="PRIMARY"{print $1}')
OTHER=$(echo "$OUT" | awk '$2=="SECONDARY"{print $1; exit}')
[ -n "$PRIMARY" ] && [ -n "$OTHER" ] || { echo "Khong xac dinh duoc PRIMARY/SECONDARY, cluster chua san sang?"; exit 1; }
echo "PRIMARY hien tai: $PRIMARY"

LOG=$(mktemp); RUN=$(date +%s)
( i=0; while true; do i=$((i+1)); T=$(date +%s.%N)
    C=$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 -X POST -H content-type:application/json \
        -d "{\"email\":\"f$RUN-$i@example.com\",\"fullName\":\"Failover\",\"password\":\"secret123\"}" "$BASE/accounts")
    echo "$T $C" >> "$LOG"; sleep 0.3; done ) &
WRITER=$!
trap 'kill $WRITER 2>/dev/null' EXIT
sleep 5

echo "== Tat MySQL tren PRIMARY ($PRIMARY)"
T_STOP=$(date +%s.%N)
dbssh "$PRIMARY" "sudo docker stop mysql" >/dev/null
sleep 45
kill $WRITER 2>/dev/null

echo "== Cluster sau khi tat (hoi qua $OTHER)"
members "$OTHER"

awk -v stop="$T_STOP" '
  { total++; ok = ($2 == 201) }
  $1 >= stop && !ok && !first { first = $1 }
  first && ok && !rec { rec = $1 }
  !ok { fail++ }
  END {
    printf "Tong yeu cau: %d, thanh cong: %d, loi: %d\n", total, total - fail, fail
    if (first && rec) printf "Gian doan ghi: khoang %.1f giay (tu luc loi dau tien den luc ghi duoc tro lai)\n", rec - first
    else if (!first) print "Khong co yeu cau nao loi."
    else print "Chua ghi duoc tro lai trong 45 giay: kiem tra cluster va log service."
  }' "$LOG"

echo "== Bat lai may cu, no se tu gia nhap lai cluster"
dbssh "$PRIMARY" "sudo docker start mysql" >/dev/null
sleep 30
members "$OTHER"
rm -f "$LOG"
