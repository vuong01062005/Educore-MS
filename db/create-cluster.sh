#!/bin/bash
# Chay tren db1 (10.0.0.11) boi cloud-init: gop db1, db2, db3 thanh InnoDB Cluster.
# __DB_PASS__ duoc setup-v2.sh thay luc tao user-data. Nhat ky: /var/log/create-cluster.log
P='__DB_PASS__'
NODES="10.0.0.11 10.0.0.12 10.0.0.13"

sql() { docker exec mysql mysql -uroot -p"$P" -h"$1" --protocol=tcp -N -e "$2" 2>/dev/null; }
online() { sql 10.0.0.11 "SELECT COUNT(*) FROM performance_schema.replication_group_members WHERE MEMBER_STATE='ONLINE'" || echo 0; }

echo "$(date) cho 3 may MySQL san sang"
for ip in $NODES; do
  until docker exec mysql mysqladmin ping -h"$ip" --protocol=tcp -uroot -p"$P" --silent 2>/dev/null; do sleep 3; done
  echo "  $ip san sang"
done

# Clone co the lam may thanh vien khoi dong lai, nen thu lai toi da 8 lan
for try in 1 2 3 4 5 6 7 8; do
  if [ "$(online)" = 3 ]; then break; fi
  echo "$(date) tao/mo rong cluster (lan $try)"
  docker exec mysql mysqlsh --js --no-wizard -u root --password="$P" -h 10.0.0.11 -P 3306 -e "
    var c;
    try { c = dba.getCluster('educore'); }
    catch (e) { c = dba.createCluster('educore', {communicationStack: 'MYSQL'}); }
    ['10.0.0.12', '10.0.0.13'].forEach(function (h) {
      try { c.addInstance({host: h, port: 3306, user: 'root', password: '$P'}, {recoveryMethod: 'clone'}); }
      catch (e) { print('addInstance ' + h + ': ' + e.message + '\n'); }
    });
  "
  sleep 30
done

echo "$(date) ket qua: $(online) / 3 thanh vien ONLINE"
sql 10.0.0.11 "SELECT MEMBER_HOST, MEMBER_ROLE, MEMBER_STATE FROM performance_schema.replication_group_members"
