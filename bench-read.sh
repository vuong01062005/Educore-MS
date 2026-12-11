#!/bin/bash
# dùng: bash bench-read.sh <nhãn>   (đo GET /api/courses 3 lần)
VIP=${VIP:-http://172.24.4.181}
echo "== $1: máy đang trả lời:"
for i in $(seq 1 30); do curl -s -D - -o /dev/null $VIP/api/courses | grep -i x-served-by; done | sort | uniq -c
for r in 1 2 3; do
  ab -n 10000 -c 50 $VIP/api/courses | grep -E "Requests per second|Non-2xx" | tr '\n' ' '
  echo
done
