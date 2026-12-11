#!/bin/bash
# dùng: bash ft.sh web1   (đo gián đoạn khi tắt VM)
VM=$1; VIP=${VIP:-http://172.24.4.181}
( sleep 5; openstack server stop $VM ) &
ok=0; fail=0; first=""; last=""; end=$((SECONDS+45))
while [ $SECONDS -lt $end ]; do
  code=$(curl -s -o /dev/null -w "%{http_code}" -m 1 $VIP/health)
  if [ "$code" != 200 ]; then fail=$((fail+1)); now=$(date +%s.%N); [ -z "$first" ] && first=$now; last=$now; else ok=$((ok+1)); fi
  sleep 0.1
done
[ -z "$first" ] && gap=0 || gap=$(echo "$last - $first" | bc)
echo "$VM ok=$ok fail=$fail gian_doan=${gap}s"
