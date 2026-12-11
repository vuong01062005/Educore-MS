#!/bin/bash
# Kiem thu chuc nang qua HAProxy.   Dung: bash tests/smoke-test.sh http://<VIP hoac IP Wi-Fi>
BASE=${1:-http://localhost}
PASS=0; FAIL=0
RUN=$(date +%s)
EMAIL="u$RUN@example.com"; PW="secret123"

# check "ten" ma_mong_doi lenh...   (lenh in ra: ma_http roi body)
check() {
  local name=$1 want=$2; shift 2
  local out code
  out=$("$@" -s -w '\n%{http_code}'); code=${out##*$'\n'}; BODY=${out%$'\n'*}
  if [ "$code" = "$want" ]; then PASS=$((PASS+1)); printf '  OK   %s (%s)\n' "$name" "$code"
  else FAIL=$((FAIL+1)); printf '  FAIL %s: muon %s, nhan %s  %s\n' "$name" "$want" "$code" "$BODY"; fi
}
J='-H content-type:application/json'

echo "== Tai khoan va dang nhap"
check "health"                         200 curl "$BASE/health"
check "dang ky"                        201 curl -X POST $J -d "{\"email\":\"$EMAIL\",\"fullName\":\"Test User\",\"password\":\"$PW\"}" "$BASE/accounts"
check "dang ky trung email"            409 curl -X POST $J -d "{\"email\":\"$EMAIL\",\"fullName\":\"Test User\",\"password\":\"$PW\"}" "$BASE/accounts"
check "dang ky thieu truong"           400 curl -X POST $J -d '{"email":"a@b.co"}' "$BASE/accounts"
check "dang nhap sai mat khau"         401 curl -X POST $J -d "{\"email\":\"$EMAIL\",\"password\":\"wrongpass\"}" "$BASE/login"
check "dang nhap (duong dan cu /login)" 200 curl -X POST $J -d "{\"email\":\"$EMAIL\",\"password\":\"$PW\"}" "$BASE/login"
TOKEN=$(printf '%s' "$BODY" | sed -n 's/.*"token":"\([^"]*\)".*/\1/p')
[ -n "$TOKEN" ] || { echo "Khong lay duoc token, dung."; exit 1; }
AUTH=(-H "authorization: Bearer $TOKEN")
check "dang nhap (/api/auth/login)"    200 curl -X POST $J -d "{\"email\":\"$EMAIL\",\"password\":\"$PW\"}" "$BASE/api/auth/login"
check "auth/me co token"               200 curl "${AUTH[@]}" "$BASE/api/auth/me"

echo "== Bao ve bang JWT"
check "GET /accounts khong token"      401 curl "$BASE/accounts"
check "GET /accounts token gia"        401 curl -H "authorization: Bearer abc.def.ghi" "$BASE/accounts"
check "GET /api/accounts co token"     200 curl "${AUTH[@]}" "$BASE/api/accounts"
check "POST /courses khong token"      401 curl -X POST $J -d '{"title":"x"}' "$BASE/api/courses"

echo "== Khoa hoc va ghi danh (enrollment goi course qua mang noi bo)"
check "tao khoa hoc"                   201 curl -X POST $J "${AUTH[@]}" -d '{"title":"Docker co ban","description":"Bai 1"}' "$BASE/api/courses"
CID=$(printf '%s' "$BODY" | sed -n 's/.*"id":\([0-9]*\).*/\1/p')
check "danh sach khoa hoc (cong khai)" 200 curl "$BASE/api/courses"
check "xem 1 khoa hoc"                 200 curl "$BASE/api/courses/$CID"
check "ghi danh"                       201 curl -X POST $J "${AUTH[@]}" -d "{\"courseId\":$CID}" "$BASE/api/enrollments"
check "ghi danh lai"                   409 curl -X POST $J "${AUTH[@]}" -d "{\"courseId\":$CID}" "$BASE/api/enrollments"
check "ghi danh khoa hoc khong co"     404 curl -X POST $J "${AUTH[@]}" -d '{"courseId":99999999}' "$BASE/api/enrollments"
check "khoa hoc cua toi"               200 curl "${AUTH[@]}" "$BASE/api/enrollments/me"

echo "== Khong lo duong noi bo ra ngoai"
check "/internal/accounts/1 tu ngoai"  404 curl "$BASE/internal/accounts/1"
check "/api/internal/courses/1"        404 curl "$BASE/api/internal/courses/1"

echo "== Cong bang tai"
SEEN=$(for i in 1 2 3 4 5 6; do curl -s -D - -o /dev/null "$BASE/api/courses" | tr -d '\r' | sed -n 's/^[Xx]-[Ss]erved-[Bb]y: //p'; done | sort -u | tr '\n' ' ')
echo "  May web da tra loi: $SEEN"

echo; echo "Ket qua: $PASS dat, $FAIL loi"
[ "$FAIL" -eq 0 ]
