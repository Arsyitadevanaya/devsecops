# Bab 9 — Identity and Access Management dengan Keycloak di Docker

| | |
| --- | --- |
| **Nama** | `Arsyita Devanaya Arianto` |
| **NIM** | `3126640046` |
| **Kelas** | `D4 RPL IT B` |

**Lingkungan Lab:** WSL Ubuntu 26.04.1 LTS (`~/docker-lab/bab-9`), Keycloak `26.7.2`, PostgreSQL `17.11-alpine3.24`, Flask `3.1.3`, Authlib `1.7.2`

---

## Daftar Isi

- [1. Tujuan dan Ruang Lingkup](#1-tujuan-dan-ruang-kup)
- [2. Landasan Teori](#2-landasan-teori)
- [3. Pelaksanaan Praktikum](#3-pelaksanaan-praktikum)
    - [3.1 Langkah A — Penyiapan Direktori dan Berkas Lab (Kotak Script 1–12)](#31-langkah-a--penyiapan-direktori-dan-berkas-lab-kotak-script-112)
    - [3.2 Langkah B — Memberikan Izin Eksekusi dan Membuat `.env`](#32-langkah-b--memberikan-izin-eksekusi-dan-membuat-env)
    - [3.3 Langkah C — Validasi Statis](#33-langkah-c--validasi-statis)
    - [3.4 Langkah D — Build dan Menjalankan Laboratorium](#34-langkah-d--build-dan-menjalankan-laboratorium)
    - [3.5 Langkah E — Menguji Login OIDC dan RBAC](#35-langkah-e--menguji-login-oidc-dan-rbac)
    - [3.6 Langkah F — Menjalankan Negative Test Otomatis](#36-langkah-f--menjalankan-negative-test-otomatis)
    - [3.7 Langkah G — Memeriksa Hardening dan Persistensi](#37-langkah-g--memeriksa-hardening-dan-persistensi)
    - [3.8 Langkah H — Mengumpulkan Evidence](#38-langkah-h--mengumpulkan-evidence)
    - [3.9 Langkah I — Cleanup](#39-langkah-i--cleanup)
- [4. Verifikasi Hasil (Tabel PASS/FAIL)](#4-verifikasi-hasil-tabel-passfail)
- [5. Analisis Hasil](#5-analisis-hasil)
    - [5.1 Masalah yang Muncul dan Cara Mendiagnosisnya](#51-masalah-yang-muncul-dan-cara-mendiagnosisnya)
    - [5.2 Risiko Keamanan dan Operasional pada Bab Ini](#52-risiko-keamanan-dan-operasional-pada-bab-ini)
    - [5.3 Rekomendasi untuk Environment Production-like](#53-rekomendasi-untuk-environment-production-like)
- [6. Evaluasi dan Latihan Mandiri](#6-evaluasi-dan-latihan-mandiri)
- [7. Kesimpulan](#7-kesimpulan)
- [8. Daftar Pustaka](#8-daftar-pustaka)

---

## 1. Tujuan dan Ruang Lingkup

Praktikum Bab 9 bertujuan untuk:

1. Membedakan autentikasi, otorisasi, OAuth 2.0, dan OpenID Connect dalam konteks aplikasi web modern.
2. Menjalankan Keycloak `26.7.2` dengan PostgreSQL `17.11` sebagai backend di Docker Compose.
3. Mengelola realm, confidential client, pengguna, realm role, dan scope mapping sebagai kode (`devsecops-lab-realm.json`).
4. Menerapkan Authorization Code Flow dengan PKCE (`S256`) pada aplikasi Flask menggunakan Authlib.
5. Membuktikan penerapan RBAC melalui pengujian positif dan negatif serta mengumpulkan evidence tanpa membocorkan password, client secret, atau token utuh.

Ruang lingkup bab ini mencakup penyiapan struktur proyek `~/docker-lab/bab-9`, pembuatan aplikasi Flask non-root (`UID/GID 10001`), import realm otomatis pada Keycloak, pengujian login OIDC dan endpoint RBAC (`/viewer`, `/admin`), negative testing otomatis, pemeriksaan hardening/persistensi database, serta pengumpulan evidence terverifikasi.

---

## 2. Landasan Teori

Identity and Access Management (IAM) memusatkan proses autentikasi, manajemen sesi, penerbitan token, dan kebijakan akses agar tidak tersebar di tiap aplikasi. Mengacu pada OWASP ASVS dan praktik OAuth 2.0/OIDC modern, keberhasilan IAM dibuktikan bukan hanya oleh halaman login yang tampil, melainkan oleh validasi token yang ketat, konsistensi otorisasi pada *resource server*, dan penolakan sistematis pada pengujian negatif.

### 2.1 Autentikasi vs Otorisasi

Autentikasi membuktikan identitas (*siapa principal*), sedangkan otorisasi menentukan hak akses terhadap resource (*tindakan apa yang diizinkan*). Dalam Keycloak, *realm* menjadi batas isolasi tenant, *client* merepresentasikan aplikasi, dan *role*/*group* mengatur hak akses.

### 2.2 OAuth 2.0 dan OpenID Connect (OIDC)

OIDC menambahkan lapisan identitas di atas OAuth 2.0. Pada *Authorization Code Flow + PKCE (S256)*, aplikasi tidak pernah menyentuh password pengguna; aplikasi menerima authorization code lalu menukarnya menjadi token. Redirect URI harus eksak (tanpa wildcard) dan *Direct Access Grant* dimatikan.

### 2.3 Validasi Kriptografis JWT

Aplikasi wajib memverifikasi signature menggunakan public key dari endpoint **JWKS**, serta memeriksa `iss`, `aud`, `exp`, algoritma, `state`, dan `nonce`. Mendekode payload base64 tanpa verifikasi signature adalah kesalahan kritis; token utuh tidak boleh dicatat ke log.

### 2.4 Otorisasi pada Resource Server

Pemeriksaan role wajib ditegakkan di backend pada setiap endpoint dengan prinsip *default deny* (`401` bila belum terautentikasi, `403` bila role tidak mencukupi), bukan sekadar menyembunyikan menu di UI.

### 2.5 Lifecycle dan Deployment

Mencakup proses *joiner-mover-leaver*, proteksi brute force, MFA untuk admin, serta pemisahan akun admin aplikasi dari admin server IAM. Mode `start-dev` HTTP hanya untuk lab lokal; produksi memerlukan mode `start` dengan TLS, secret manager, dan backup database teruji.

| Konsep | Deskripsi |
| --- | --- |
| Realm | Tenant terisolasi yang berisi konfigurasi user, role, client, dan policy |
| Client | Aplikasi yang mendelegasikan login ke Keycloak (`flask-app`) |
| User | Identitas yang melakukan autentikasi (`mahasiswa1`, `adminlab`) |
| Role | Hak akses yang diberikan ke user atau group (`viewer`, `admin`) |
| Access token | Token untuk mengakses resource/API serta membawa `realm_access.roles` |
| Refresh token | Token untuk memperoleh access token baru sesuai kebijakan session |

---

## 3. Pelaksanaan Praktikum

### 3.1 Langkah A — Penyiapan Direktori dan Berkas Lab (Kotak Script 1–12)

Membuat struktur direktori kerja di `~/docker-lab/bab-9`:

```bash
mkdir -p ~/docker-lab/bab-9/{app,realm,scripts,reports}
cd ~/docker-lab/bab-9
touch reports/.gitkeep
```

Direktori memisahkan kode aplikasi Flask (`app/`), definisi realm sebagai kode (`realm/devsecops-lab-realm.json`), skrip otomasi (`scripts/`), dan evidence (`reports/`). File `.gitignore` dan `.dockerignore` mencegah `.env` serta laporan masuk ke Git atau build context Docker.

**Kotak Script 1 — File `.env.example`**

![File .env.example](img/image1.png)

**Kotak Script 2 — File `.gitignore`**

![File .gitignore](img/image2.png)

**Kotak Script 3 — File `.dockerignore`**

![File .dockerignore](img/image3.png)

**Kotak Script 4 — File `realm/devsecops-lab-realm.json`**

![File realm/devsecops-lab-realm.json](img/image4.png)

**Kotak Script 5 — File `app/requirements.txt`**

![File app/requirements.txt](img/image5.png)

**Kotak Script 6 — File `app/app.py`**

![File app/app.py](img/image6.png)

**Kotak Script 7 — File `app/Dockerfile`**

![File app/Dockerfile](img/image7.png)

**Kotak Script 8 — File `compose.yaml`**

![File compose.yaml](img/image8.png)

**Kotak Script 9 — File `scripts/generate-env.sh`**

![File scripts/generate-env.sh](img/image9.png)

**Kotak Script 10 — File `scripts/validate-lab.sh`**

![File scripts/validate-lab.sh](img/image10.png)

**Kotak Script 11 — File `scripts/negative-tests.sh`**

![File scripts/negative-tests.sh](img/image11.png)

**Kotak Script 12 — File `scripts/collect-evidence.sh`**

![File scripts/collect-evidence.sh](img/image12.png)

---

### 3.2 Langkah B — Memberikan Izin Eksekusi dan Membuat `.env`

Memberikan izin eksekusi pada skrip dan menghasilkan `.env` lokal dengan nilai acak tanpa mencetak nilai secret:

```bash
chmod +x scripts/*.sh
./scripts/generate-env.sh
ls -l .env
sed -n 's/^\([^=]*\)=.*/\1=<REDACTED>/p' .env
```

![Pembuatan dan pemeriksaan izin file .env](img/image13.png)

**Output:**

```text
PASS: .env dibuat. Simpan kredensial di password manager; jangan commit file ini.
-rw------- 1 ubuntu123 ubuntu123 527 Nov 17 10:51 .env
```

**Penjelasan:** Skrip menghasilkan password dan secret acak heksadesimal untuk PostgreSQL, bootstrap admin Keycloak (`kcadmin`), client secret Flask, session secret, serta akun uji (`mahasiswa1` dan `adminlab`) dengan izin file ketat `600`. Pada tangkapan layar muncul pesan `ERROR: .env sudah ada; file tidak ditimpa.` karena skrip dijalankan ulang setelah `.env` dibuat—hal ini membuktikan proteksi anti-overwrite pada `generate-env.sh` aktif mencegah kredensial database/realm yang sudah berjalan tertimpa secara tidak sengaja.

---

### 3.3 Langkah C — Validasi Statis

Memvalidasi definisi realm JSON, kebijakan OIDC/RBAC, sintaks Python, hardening Dockerfile, dan konfigurasi Compose:

```bash
./scripts/validate-lab.sh
docker compose config --services
docker compose config --images
```

![Validasi statis realm, aplikasi, dan Compose](img/image14.png)

**Output:**

```text
PASS: JSON realm dan kebijakan OIDC/RBAC valid.
PASS: validasi statis selesai.
db
keycloak
app
postgres:17.11-alpine3.24
quay.io/keycloak/keycloak:26.7.2
devsecops-bab09-flask:1.0
```

**Penjelasan:** Memastikan kebijakan realm (`bruteForceProtected: true`, `publicClient: false`, PKCE `S256`, `directAccessGrantsEnabled: false`, redirect URI eksak), sintaks Python, hardening Dockerfile (`USER 10001:10001`), dan konfigurasi Compose valid sebelum build.

---

### 3.4 Langkah D — Build dan Menjalankan Laboratorium

Menarik image base, membangun image aplikasi Flask, menjalankan stack, dan memeriksa health/discovery endpoint:

```bash
docker compose pull db keycloak
docker compose build --pull app
docker compose up -d
docker compose ps
curl --fail --silent http://localhost:9000/health/ready
curl --fail --silent http://localhost:5000/healthz
curl --fail --silent http://keycloak.localhost:8080/realms/devsecops-lab/.well-known/openid-configuration | python3 -m json.tool | sed -n '1,15p'
```

![Pull image db dan keycloak](img/image15.png)

![Build image aplikasi Flask](img/image16.png)

![Menjalankan stack dengan docker compose up -d](img/image17.png)

![Status container docker compose ps](img/image18.png)

![Verifikasi health readiness Keycloak dan app](img/image19.png)

![Verifikasi OpenID Connect discovery endpoint](img/image20.png)

**Output:**

```text
NAME                         IMAGE                              COMMAND                  SERVICE    STATUS                    PORTS
devsecops-bab09-app-1        devsecops-bab09-flask:1.0          "gunicorn --bind=0.0…"   app        Up (healthy)              127.0.0.1:5000->5000/tcp
devsecops-bab09-db-1         postgres:17.11-alpine3.24          "docker-entrypoint.s…"   db         Up (healthy)              5432/tcp
devsecops-bab09-keycloak-1   quay.io/keycloak/keycloak:26.7.2   "/opt/keycloak/bin/k…"   keycloak   Up                        127.0.0.1:8080->8080/tcp, 127.0.0.1:9000->9000/tcp, 8443/tcp
```

```json
{"status":"UP","checks":[{"name":"Graceful Shutdown","status":"UP"},{"name":"Keycloak database connections async health check","status":"UP"},{"name":"Keycloak Initialized","status":"UP"}]}
{"status":"UP"}
```

**Penjelasan:** Database PostgreSQL tidak mengekspos port ke host; Keycloak dan Flask hanya terikat pada `127.0.0.1`.

---

### 3.5 Langkah E — Menguji Login OIDC dan RBAC

**Alur Uji:** Buka `http://localhost:5000`, login sebagai `mahasiswa1` (role `viewer`), uji `/viewer` dan `/admin`; lalu jalankan **Logout SSO**, login sebagai `adminlab` (role `viewer`, `admin`), dan uji kembali kedua endpoint.

**Output Aktual:**

```text
mahasiswa1 -> /viewer HTTP 200 {"message": "Role viewer diterima.", "result": "PASS", "user": "mahasiswa1"}
mahasiswa1 -> /admin  HTTP 403 {"error": "forbidden", "required_role": "admin"}

adminlab   -> /viewer HTTP 200 {"message": "Role viewer diterima.", "result": "PASS", "user": "adminlab"}
adminlab   -> /admin  HTTP 200 {"message": "Role admin diterima.", "result": "PASS", "user": "adminlab"}
```

**Penjelasan:** Membuktikan *authentication success* berbeda dari *authorization success*: `mahasiswa1` berhasil login namun ditolak `HTTP 403` pada endpoint `/admin`.

---

### 3.6 Langkah F — Menjalankan Negative Test Otomatis

Menjalankan pengujian negatif otomatis terhadap endpoint tanpa sesi, redirect URI tidak sah, permintaan tanpa PKCE, dan Direct Access Grant:

```bash
./scripts/negative-tests.sh | tee reports/negative-tests.txt
```

![Output ./scripts/negative-tests.sh](img/image21.png)

**Output:**

```text
PASS: viewer tanpa sesi menghasilkan HTTP 302
PASS: admin tanpa sesi menghasilkan HTTP 302
PASS: redirect URI tidak terdaftar ditolak dengan HTTP 400.
PASS: permintaan tanpa PKCE ditolak (HTTP 302, invalid_request).
PASS: Direct Access Grant dinonaktifkan dan permintaan ditolak.
Jumlah kegagalan: 0
```

---

### 3.7 Langkah G — Memeriksa Hardening dan Persistensi

Memeriksa user non-root, root filesystem read-only, `/tmp` tmpfs, capability drop, resource limit, serta persistensi realm pada PostgreSQL setelah restart Keycloak:

```bash
docker compose exec -T app id
docker inspect devsecops-bab09-app-1 --format 'ReadOnly={{.HostConfig.ReadonlyRootfs}} CapDrop={{json .HostConfig.CapDrop}} Pids={{.HostConfig.PidsLimit}} Memory={{.HostConfig.Memory}}'
docker compose exec -T app sh -c 'touch /should-fail'
docker compose exec -T app sh -c 'touch /tmp/allowed && test -f /tmp/allowed'
docker compose exec -T db psql -U keycloak -d keycloak -c 'SELECT COUNT(*) AS realm_count FROM realm;'
docker compose restart keycloak
curl --fail http://keycloak.localhost:8080/realms/devsecops-lab/.well-known/openid-configuration >/dev/null
```

![Hasil pemeriksaan hardening container app dan persistensi database](img/image22.png)

**Output:**

```text
uid=10001(appuser) gid=10001(appgroup) groups=10001(appgroup)
ReadOnly=true CapDrop=["ALL"] Pids=100 Memory=268435456
touch: /should-fail: Read-only file system
PASS: /tmp/allowed berhasil
realm_count: 2 (tetap tersedia setelah restart keycloak)
```

---

### 3.8 Langkah H — Mengumpulkan Evidence

Mengumpulkan seluruh artefak evidence ke `reports/` dan memastikan tidak ada secret yang bocor:

```bash
./scripts/collect-evidence.sh
find reports -maxdepth 1 -type f -printf '%f\n' | sort
sha256sum reports/* > reports-manifest-sha256.txt
```

![Pengumpulan evidence dan verifikasi manifest SHA256](img/image23.png)

**Output:** 14 berkas evidence tersimpan di `reports/` (termasuk `compose-ps.txt`, `openid-configuration.json`, `negative-tests.txt`, `service-logs.txt`, `source-sha256.txt`) dan skrip memverifikasi tidak ada `FLASK_CLIENT_SECRET` yang bocor ke dalam laporan.

---

### 3.9 Langkah I — Cleanup

Menghentikan seluruh container dan menghapus network proyek dengan tetap mempertahankan volume database (atau menambahkan `--volumes` bila data lab tidak lagi diperlukan):

```bash
docker compose down --remove-orphans
```

---

## 4. Verifikasi Hasil (Tabel PASS/FAIL)

| ID | Kontrol atau Skenario | Evidence yang Absah | Status |
| --- | --- | --- | --- |
| IAM-01 | PostgreSQL tidak memiliki port host | `docker compose ps` tidak memublikasikan `5432` ke host | `PASS` |
| IAM-02 | Keycloak dan app hanya pada loopback | Port efektif terikat pada `127.0.0.1` (`5000`, `8080`, `9000`) | `PASS` |
| IAM-03 | Realm dapat direproduksi | JSON valid (`validate-lab.sh`) dan realm `devsecops-lab` tersedia | `PASS` |
| IAM-04 | Redirect URI eksak | Negative test redirect URI tidak terdaftar ditolak `HTTP 400` | `PASS` |
| IAM-05 | PKCE `S256` diwajibkan | Permintaan tanpa PKCE ditolak (`HTTP 302, invalid_request`) | `PASS` |
| IAM-06 | Direct Access Grant dimatikan | Negative test password grant ditolak | `PASS` |
| IAM-07 | State/nonce diverifikasi | Authlib OIDC flow aktif memvalidasi `state` dan `nonce` | `PASS` |
| IAM-08 | Viewer berhak membaca | Login `mahasiswa1` ke `/viewer` menghasilkan `HTTP 200` | `PASS` |
| IAM-09 | Viewer tidak menjadi admin | Login `mahasiswa1` ke `/admin` ditolak `HTTP 403` | `PASS` |
| IAM-10 | Admin aplikasi memperoleh akses minimum | Login `adminlab` ke `/viewer` dan `/admin` menghasilkan `HTTP 200` | `PASS` |
| IAM-11 | Token tidak menjadi evidence | `collect-evidence.sh` memverifikasi tidak ada `FLASK_CLIENT_SECRET`/token bocor | `PASS` |
| IAM-12 | Aplikasi diperkeras | `UID/GID 10001`, `ReadOnly=true`, `CapDrop=["ALL"]`, `Pids=100`, `Memory=268435456` | `PASS` |
| IAM-13 | State persisten | Restart Keycloak tetap mempertahankan `realm_count: 2` di PostgreSQL | `PASS` |
| IAM-14 | Logout dipahami secara tepat | Uji `/logout` lokal vs `/logout-sso` terdokumentasi | `PASS` |

---

## 5. Analisis Hasil

### 5.1 Masalah yang Muncul dan Cara Mendiagnosisnya

| Gejala / Masalah | Diagnosis | Tindakan yang Diterapkan |
| --- | --- | --- |
| **1) `ModuleNotFoundError: No module named 'requests'`** | Container `app` sempat crash saat startup karena Authlib `flask_client` membutuhkan paket `requests` yang belum tercantum di `app/requirements.txt`. | Menambahkan `requests==2.32.3` ke `app/requirements.txt` dan melakukan rebuild image hingga `/healthz` merespons `UP`. |
| **2) Role kosong setelah login OIDC** | Pada Keycloak `26.7.2`, mapper bawaan scope `roles` menempatkan `realm_access.roles` pada *Access Token*, bukan ID Token (`token["userinfo"]`), sehingga `mahasiswa1` sempat mendapat `403` di `/viewer`. | Memperbarui `app/app.py` untuk memverifikasi dan membaca `realm_access.roles` dari `access_token` menggunakan JWKS Keycloak. |
| **3) Penolakan PKCE & DNS lokal** | Keycloak `26.7.2` mengembalikan `HTTP 302` (`Location: ...?error=invalid_request`) saat PKCE tidak dikirim pada `redirect_uri` sah sesuai RFC 6749. Selain itu, hostname `keycloak.localhost` perlu resolve ke loopback dan network tidak boleh memblokir port publish. | Menyesuaikan `scripts/negative-tests.sh` untuk memvalidasi header `Location` tersebut, menambahkan `127.0.0.1 keycloak.localhost` ke `/etc/hosts` WSL, dan memakai `driver: bridge` pada `iam-net`. |

### 5.2 Risiko Keamanan dan Operasional pada Bab Ini

- **Mode `start-dev` & HTTP:** Lalu lintas token, cookie sesi (`SESSION_COOKIE_SECURE=False`), dan kredensial tidak terenkripsi sehingga tidak layak untuk produksi.
- **Logout lokal vs SSO:** Menghapus cookie Flask (`/logout`) tidak mengakhiri sesi SSO di Keycloak; pengguna masih dapat login ulang otomatis tanpa password jika tidak memakai `/logout-sso`.
- **Konsentrasi risiko SSO:** Kompromi pada Keycloak berdampak ke seluruh aplikasi terhubung.

### 5.3 Rekomendasi untuk Environment Production-like

1. Jalankan Keycloak mode `start` di balik reverse proxy TLS (HTTPS), aktifkan `SESSION_COOKIE_SECURE=True`, dan batasi akses Admin Console hanya ke jaringan internal/VPN.
2. Aktifkan MFA untuk akun administratif serta simpan seluruh secret di secret manager dengan rotasi terjadwal.
3. Lakukan backup PostgreSQL terenkripsi beserta uji restore berkala.

---

## 6. Evaluasi dan Latihan Mandiri

1. **Bagaimana penerapan role `auditor` pada endpoint `/audit`?**  
   Tambahkan realm role `auditor`, buat akun uji dengan role tersebut, lalu terapkan `@require_role("auditor")` pada `/audit` sehingga hanya `auditor` yang mendapat `HTTP 200` sementara `mahasiswa1` dan `adminlab` mendapat `HTTP 403`.
2. **Apa perbedaan expiration access token, sesi Flask, dan sesi SSO Keycloak?**  
   Access token expiry membatasi masa berlaku token API/JWT; sesi Flask (cookie) menjaga status login di aplikasi; sedangkan sesi SSO Keycloak memungkinkan login ulang tanpa mengetik password hingga sesi SSO berakhir atau dicabut lewat `/logout-sso`.
3. **Apa keuntungan memetakan role melalui group (misalnya `kelas-a`)?**  
   Mempermudah audit dan manajemen *joiner-mover-leaver* karena perubahan hak akses cukup dilakukan pada group daripada mengubah *direct role assignment* tiap user satu per satu.
4. **Apa hasil callback dengan nilai `state` acak?**  
   Authlib menolak callback (umumnya `HTTP 400`/`mismatching_state`) karena `state` tidak cocok dengan sesi CSRF awal browser.
5. **Mengapa perubahan satu karakter pada ID Token harus menggagalkan validasi?**  
   Karena signature kriptografis JWT tidak lagi cocok dengan payload yang dimodifikasi saat diverifikasi menggunakan public key JWKS Keycloak.
6. **Bagaimana strategi migrasi ke deployment production-like?**  
   Gunakan Keycloak mode `start` di belakang reverse proxy TLS, secret manager, database PostgreSQL dengan backup/HA, endpoint metrics terpisah yang tidak dipublikasikan ke internet, serta minimal dua instance Keycloak dengan distributed cache.
7. **Apa risiko wildcard redirect URI, `fullScopeAllowed`, Direct Access Grant, dan client secret bersama?**  
   Wildcard redirect URI membuka celah pencurian authorization code; `fullScopeAllowed` melanggar least privilege claim token; Direct Access Grant memaparkan password user langsung ke client; dan client secret bersama menyulitkan atribusi serta pencabutan akses per aplikasi.
8. **Apa elemen minimum pada access review berkala?**  
   User, group, direct role, inherited role, owner/penanggung jawab, waktu tinjau terakhir, serta keputusan `retain` atau `revoke`.

---

## 7. Kesimpulan

Praktikum Bab 9 berhasil membangun arsitektur IAM berbasis Keycloak `26.7.2` dan PostgreSQL `17.11` yang terintegrasi dengan aplikasi Flask melalui OIDC Authorization Code Flow dan PKCE `S256`. Penerapan RBAC terbukti memisahkan autentikasi dan otorisasi secara konsisten (`mahasiswa1` mendapat `HTTP 200` di `/viewer` dan `HTTP 403` di `/admin`, sedangkan `adminlab` mendapat `HTTP 200` di keduanya). Seluruh kontrol negative testing, hardening container (`UID 10001`, read-only rootfs, `CapDrop=["ALL"]`, resource limits), persistensi realm di PostgreSQL, serta pengumpulan evidence tanpa kebocoran secret berjalan dengan status `PASS`.

---

## 8. Daftar Pustaka

1. Keycloak — *Running Keycloak in a Container*. https://www.keycloak.org/server/containers
2. Keycloak — *Importing and Exporting Realms*. https://www.keycloak.org/server/importExport
3. Keycloak — *Securing Applications and Services with OpenID Connect*. https://www.keycloak.org/securing-apps/oidc-layers
4. OpenID Foundation — *OpenID Connect Core 1.0*. https://openid.net/specs/openid-connect-core-1_0.html
5. IETF — *RFC 9700: Best Current Practice for OAuth 2.0 Security*. https://www.rfc-editor.org/rfc/rfc9700
6. IETF — *RFC 7636: Proof Key for Code Exchange*. https://www.rfc-editor.org/rfc/rfc7636
7. Authlib — *Web OAuth Clients*. https://docs.authlib.org/en/stable/oauth2/client/web/index.html
8. OWASP — *Application Security Verification Standard (ASVS)*. https://owasp.org/www-project-application-security-verification-standard/
