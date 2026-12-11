#!/bin/bash
# dùng: bash bench.sh <nhãn>   (đo 3 lần login, in số máy đang trả lời)
VIP=${VIP:-http://172.24.4.181}
echo "== $1: máy đang trả lời:"
for i in $(seq 1 30); do curl -s -D - -o /dev/null $VIP/api/courses | grep -i x-served-by; done | sort | uniq -c
for r in 1 2 3; do
  ab -n 300 -c 10 -T application/json -p /tmp/login.json $VIP/login | grep -E "Requests per second|Time per request: .*\(mean\)$|Non-2xx" | tr '\n' ' '
  echo
done
