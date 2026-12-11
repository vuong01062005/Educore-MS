#!/bin/bash
# Xoa ha tang cu/moi (may ao, cong, floating IP, DNAT) de dung lai tu dau, khong can stack lai.
# Giu nguyen: image, flavor, keypair, security group, mang.   Chay: bash teardown.sh
set -o pipefail
cd /opt/stack/devstack
unset $(env | grep ^OS_ | cut -d= -f1) 2>/dev/null || true
source openrc demo demo >/dev/null

echo "== Xoa may ao"
for s in lb lb2 web1 web2 db db-replica db1 db2 db3; do
  openstack server show $s >/dev/null 2>&1 && openstack server delete --wait $s
done
echo "== Xoa floating IP"
for f in $(openstack floating ip list -f value -c ID); do openstack floating ip delete $f; done
echo "== Xoa cong"
for p in vip-port lb-port lb2-port; do openstack port show $p >/dev/null 2>&1 && openstack port delete $p; done
echo "== Xoa luat DNAT cong 80"
sudo iptables -t nat -S PREROUTING | grep -- '--dport 80 ' | sed 's/^-A/-D/' | while read -r rule; do sudo iptables -t nat $rule; done
echo "Xong."
