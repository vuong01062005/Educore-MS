# EduCore v2: microservices + MySQL InnoDB Cluster

## Kien truc

```
Client -> (Wi-Fi :80, DNAT) -> VIP 10.0.0.30 (HAProxy + Keepalived tren lb, lb2)
                                   |  dinh tuyen theo duong dan
        /auth /login   -> auth        :3001  (khong co DB, cap JWT)
        /accounts      -> account     :3002  (account_db)
        /courses       -> course      :3003  (course_db)
        /enrollments   -> enrollment  :3004  (enroll_db)
        /api/xxx duoc viet lai thanh /xxx; /internal/* bi chan tu ben ngoai
                                   |
        web1, web2: moi may chay MySQL Router (127.0.0.1:6446) + 4 service (Docker Compose)
        Service goi service qua VIP:8080 (frontend noi bo cua HAProxy, kem X-Internal-Key)
                                   |
        db1 (10.0.0.11)  db2 (.12)  db3 (.13): InnoDB Cluster, single-primary
```

## Thu tu thuc hien

1. Build va push image (tren may host, can `docker login`):
   `REGISTRY=<namespace Docker Hub cua ban> bash build.sh push`
   Dat 4 repo `educore-auth|account|course|enrollment` o che do **Public**.
2. Neu con ha tang cu: `bash teardown.sh`
3. Dung ha tang moi: `REGISTRY=<namespace> bash setup-v2.sh`  (khoang 10-15 phut)
4. `bash tests/smoke-test.sh http://<VIP>`
5. `LB_FIP=<floating IP lb> bash tests/failover-test.sh http://<VIP>`

## API

| Phuong thuc | Duong dan | Xac thuc | Ghi chu |
|---|---|---|---|
| POST | /accounts | khong | dang ky, mat khau 6-72 ky tu |
| GET | /accounts | JWT | ban cu cho xem tu do |
| POST | /login hoac /api/auth/login | khong | tra ve them `token` |
| GET | /api/auth/me | JWT | claims trong token |
| GET | /api/courses, /api/courses/:id | khong | |
| POST/PUT/DELETE | /api/courses | JWT | chi giang vien tao ra moi sua/xoa duoc |
| POST | /api/enrollments | JWT | `{ "courseId": n }`, goi course-service de kiem tra |
| GET | /api/enrollments/me | JWT | |

## Da kiem tra / chua kiem tra

- Da chay thu: bien dich TypeScript, 21 kiem thu chuc nang qua HAProxy 2.8 voi MariaDB cuc bo, cu phap HAProxy, cloud-init YAML sinh ra tu `setup-v2.sh`.
- Chua chay thu tren OpenStack that: build image Docker, tao InnoDB Cluster bang `mysqlsh` trong container, MySQL Router, failover. Cac phan nay can chay `setup-v2.sh` va `failover-test.sh` de xac nhan.

## Gioi han

- Mat 2 trong 3 node DB cung luc thi cluster mat quorum va dung ghi.
- Ket noi dang mo se dut luc failover (vai giay); pool cua mysql2 tu tao ket noi moi.
- JWT ky HS256 bang bi mat dung chung, cac service tu xac minh.
- Mat khau root MySQL mac dinh `rootpass`, doi bang `DB_PASS=...` khi chay setup.
