# Bab 8 — Docker Security: Hardening, Secrets, Trivy, dan Private Registry

| | |
| --- | --- |
| **Nama** | `Arsyita Devanaya Arianto` |
| **NIM** | `3126640046` |
| **Kelas** | `D4 RPL IT B` |

**Lingkungan Lab:** WSL Ubuntu 26.04.1 LTS (`~/docker-lab/bab-8`), Docker Engine 29.9.3, Docker Compose v5.7.0  
**Panduan Alur Interaktif:** [alur-praktikum-bab8.html](alur-praktikum-bab8.html) · [Live Preview](https://htmlpreview.github.io/?https://github.com/Arsyitadevanaya/devsecops/blob/main/Bab08/alur-praktikum-bab8.html)

---

## Daftar Isi

- [1. Tujuan dan Ruang Lingkup](#1-tujuan-dan-ruang-kup)
- [2. Landasan Teori](#2-landasan-teori)
- [3. Pelaksanaan Praktikum](#3-pelaksanaan-praktikum)
    - [3.1 Langkah A — Penyiapan Direktori dan Berkas Lab (Kotak Script 1–12)](#31-langkah-a--penyiapan-direktori-dan-berkas-lab-kotak-script-112)
    - [3.2 Langkah B — Izin Eksekusi dan Validasi Statis](#32-langkah-b--izin-eksekusi-dan-validasi-statis)
    - [3.3 Langkah C — Membuat Secret, Sertifikat TLS, dan Akun Registry](#33-langkah-c--membuat-secret-sertifikat-tls-dan-akun-registry)
    - [3.4 Langkah D — Memahami Batas Validasi TLS Docker Engine](#34-langkah-d--memahami-batas-validasi-tls-docker-engine)
    - [3.5 Langkah E — Build dan Menjalankan Runtime yang Diperkeras](#35-langkah-e--build-dan-menjalankan-runtime-yang-diperkeras)
    - [3.6 Langkah F — Menjalankan Negative Test Hardening](#36-langkah-f--menjalankan-negative-test-hardening)
    - [3.7 Langkah G — Trivy, SBOM, dan Security Gate](#37-langkah-g--trivy-sbom-dan-security-gate)
    - [3.8 Langkah H — Menguji dan Mengisi Private Registry](#38-langkah-h--menguji-dan-mengisi-private-registry)
    - [3.9 Langkah I — Membuktikan Secret Tidak Masuk Image](#39-langkah-i--membuktikan-secret-tidak-masuk-image)
    - [3.10 Langkah J — Cleanup](#310-langkah-j--cleanup)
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

Praktikum Bab 8 bertujuan untuk:

1. Mengidentifikasi attack surface umum Docker: root container, exposed socket, hardcoded secret, image rentan, dan resource abuse.
2. Menerapkan non-root user, read-only filesystem, drop capabilities, dan resource limits.
3. Memindai image dengan Trivy untuk menemukan CVE, misconfiguration, secret, serta menghasilkan SBOM dan security gate.
4. Membangun private registry berbasis TLS dan autentikasi `htpasswd` bcrypt untuk push/pull image internal.
5. Membuktikan kontrol keamanan melalui negative testing dan verifikasi bahwa secret tidak masuk ke dalam layer image.

Ruang lingkup bab ini mencakup penyiapan struktur proyek `~/docker-lab/bab-8`, pembuatan aplikasi Flask dengan multi-stage Dockerfile non-root, konfigurasi Compose hardening dan private registry TLS, pemindaian menggunakan Trivy (`aquasec/trivy:0.74.0`), serta pengujian negatif seluruh kontrol runtime.

---

## 2. Landasan Teori

Keamanan container harus diterapkan sebagai **defense in depth** di seluruh siklus hidup: build image, distribusi registry, konfigurasi runtime, hingga host. Mengacu pada NIST SP 800-190 dan OWASP Docker Security Cheat Sheet, hardening hanya pada Dockerfile tidak cukup bila runtime masih memberi hak `--privileged`, memasang Docker socket, atau menarik image dari registry tanpa pemindaian.

### 2.1 Model Ancaman Container

Container berbagi kernel host; isolasi namespace dan cgroup dapat dilewati oleh konfigurasi longgar seperti `--privileged`, host PID/network, atau mount `/var/run/docker.sock` (setara kendali administratif atas host Docker).

### 2.2 Least Privilege dan Hardening Runtime

Menjalankan proses sebagai `USER` non-root (`10001:10001`) mengurangi dampak eksploitasi, diperkuat dengan `cap_drop: ALL`, `no-new-privileges:true`, profil seccomp default, root filesystem `read_only: true` + `tmpfs` sempit (`noexec,nosuid`), serta pembatasan CPU, memori, swap, dan PID.

### 2.3 Keamanan Image dan Build

Multi-stage build memisahkan tool build dari runtime; `.dockerignore` mencegah secret masuk build context. Pemindaian dengan **Trivy** mendeteksi CVE OS/bahasa, secret, dan misconfiguration, namun hasil `HIGH`/`CRITICAL` tetap harus ditriase berdasarkan ketercapaian jalur dan ketersediaan patch. Tag bersifat mutable, sedangkan *digest* mengidentifikasi artefak secara eksak.

### 2.4 Secret dan Credential Lifecycle

Secret tidak boleh ditanam di Dockerfile, layer image, repository Git, atau log. Environment variable mudah terekspos lewat `docker inspect`/dump; pada lab Compose secret dipasang sebagai file runtime read-only di `/run/secrets/`.

### 2.5 Private Registry dan Kepercayaan Artefak

Registry tidak boleh dijalankan anonim via HTTP. Minimal diperlukan TLS, autentikasi (`htpasswd` bcrypt), dan *security gate* sebelum image dipromosikan (push/pull).

| Risiko | Mitigasi Utama |
| --- | --- |
| Container berjalan sebagai root | `USER 10001:10001`, least privilege |
| Secret di image atau env | Compose file secret (`/run/secrets/`), `.gitignore`, `.dockerignore` |
| Image rentan CVE | Trivy scan, multi-stage build, patch berkala, security gate |
| Docker socket exposed | Tidak me-mount `/var/run/docker.sock`; Trivy memindai arsip `.tar` |
| Resource exhaustion | Limit CPU, memory, swap, dan PID |
| Registry tidak aman | TLS self-signed/CA, `htpasswd` bcrypt, loopback binding |

---

## 3. Pelaksanaan Praktikum

### 3.1 Langkah A — Penyiapan Direktori dan Berkas Lab (Kotak Script 1–12)

Membuat struktur direktori kerja di `~/docker-lab/bab-8` dan mengaktifkan `.env` lokal:

```bash
mkdir -p ~/docker-lab/bab-8/{app,secrets,registry/certs,registry/auth,scripts,reports}
cd ~/docker-lab/bab-8
chmod 700 secrets registry registry/certs registry/auth
touch reports/.gitkeep
stat -c '%a' secrets registry
```

![Penyiapan direktori lab dan verifikasi permission 700](img/image0.png)

Struktur direktori memisahkan source aplikasi (`app/`), secret lokal (`secrets/`), aset TLS/auth registry (`registry/`), skrip otomasi (`scripts/`), dan bukti audit (`reports/`). File `.gitignore` dan `.dockerignore` memastikan `.env`, `secrets/*.txt`, private key, `htpasswd`, dan arsip `*.tar` tidak masuk ke Git maupun build context Docker.

**Kotak Script 1 — File `.env.example`**

![File .env.example (bagian 1)](img/image1.png)

![File .env.example (bagian 2)](img/image2.png)

**Kotak Script 2 — File `.gitignore`**

![File .gitignore](img/image3.png)

**Kotak Script 3 — File `.dockerignore`**

![File .dockerignore](img/image4.png)

**Kotak Script 4 — File `app/requirements.txt`**

![File app/requirements.txt](img/image5.png)

**Kotak Script 5 — File `app/app.py`**

![File app/app.py](img/image6.png)

**Kotak Script 6 — File `app/Dockerfile`**

![File app/Dockerfile](img/image7.png)

**Kotak Script 7 — File `secrets/app_secret.txt.example`**

![File secrets/app_secret.txt.example](img/image8.png)

**Kotak Script 8 — File `compose.yaml`**

![File compose.yaml](img/image9.png)

**Kotak Script 9 — File `scripts/generate-registry-assets.sh`**

![File scripts/generate-registry-assets.sh](img/image10.png)

**Kotak Script 10 — File `scripts/scan-image.sh`**

![File scripts/scan-image.sh](img/image11.png)

**Kotak Script 11 — File `scripts/push-registry.sh`**

![File scripts/push-registry.sh](img/image12.png)

**Kotak Script 12 — File `scripts/verify-hardening.sh`**

![File scripts/verify-hardening.sh](img/image13.png)

---

### 3.2 Langkah B — Izin Eksekusi dan Validasi Statis

Memberikan izin eksekusi pada skrip dan memvalidasi sintaks Bash, Python, serta skema `compose.yaml`:

```bash
chmod +x scripts/*.sh
bash -n scripts/generate-registry-assets.sh
bash -n scripts/scan-image.sh
bash -n scripts/push-registry.sh
bash -n scripts/verify-hardening.sh
python3 -m py_compile app/app.py
docker compose config --quiet
```

![Validasi statis skrip, Python, dan Compose](img/image14.png)

**Output:** Seluruh perintah keluar dengan kode `0` tanpa error sintaks.

**Penjelasan:** Validasi statis memverifikasi sintaks seluruh skrip Bash, kompilasi kode Flask (`app/app.py`), dan skema `compose.yaml` sebelum proses build atau eksekusi container dimulai.

---

### 3.3 Langkah C — Membuat Secret, Sertifikat TLS, dan Akun Registry

Membuat secret lokal aplikasi serta menghasilkan sertifikat TLS dan file `htpasswd`:

```bash
openssl rand -hex 32 > secrets/app_secret.txt
chmod 644 secrets/app_secret.txt
./scripts/generate-registry-assets.sh
openssl x509 -in registry/certs/domain.crt -noout -subject -issuer -dates -ext subjectAltName
```

![Pembuatan secret, sertifikat TLS, dan htpasswd](img/image15.png)

**Output:**

```text
[PASS] Sertifikat dan htpasswd berhasil dibuat.
[INFO] Sertifikat berlaku 365 hari untuk localhost.
subject=CN=localhost, O=DevSecOps Lab
issuer=CN=localhost, O=DevSecOps Lab
notBefore=Nov 17 03:49:38 2026 GMT
notAfter=Nov 17 03:49:38 2027 GMT
X509v3 Subject Alternative Name:
    DNS:localhost, IP Address:127.0.0.1
```

**Penjelasan:** Secret acak 32-byte dibuat lokal untuk aplikasi. Skrip `generate-registry-assets.sh` membuat sertifikat self-signed RSA 3072-bit (SAN `DNS:localhost`, `IP:127.0.0.1`) dan akun `labpublisher` berformat bcrypt menggunakan container `httpd:2.4-alpine`. Pada tangkapan layar terlihat pesan `[FAIL] Aset registry sudah ada; rotasi harus dilakukan secara sadar.` karena perintah dijalankan ulang setelah aset terbentuk—hal ini membuktikan mekanisme *guard* anti-overwrite pada skrip bekerja mencegah kunci privat dan `htpasswd` tertimpa secara tidak sengaja, sementara output `stat` dan `openssl x509` mengonfirmasi sertifikat serta berkas autentikasi telah tersedia dengan benar.

---

### 3.4 Langkah D — Memahami Batas Validasi TLS Docker Engine

Memeriksa konfigurasi `InsecureRegistryCIDRs` pada Docker Engine:

```bash
docker info --format '{{json .RegistryConfig.InsecureRegistryCIDRs}}'
```

![Output docker info --format '{{json .RegistryConfig.InsecureRegistryCIDRs}}'](img/image16.png)

**Output:** `["127.0.0.0/8","::1/128"]`

**Penjelasan:** Docker Engine memasukkan `127.0.0.0/8` ke dalam `InsecureRegistryCIDRs` sehingga koneksi ke `localhost:5000` tidak menggagalkan push/pull pada galat sertifikat; pembuktian validasi sertifikat TLS yang sesungguhnya dilakukan melalui `curl --cacert` pada Langkah F dan H.

---

### 3.5 Langkah E — Build dan Menjalankan Runtime yang Diperkeras

Membangun image `pens-web:1.0`, menjalankan service `app` dan `registry`, serta memverifikasi endpoint aplikasi:

```bash
docker compose build --pull app
docker compose up -d app registry
docker compose ps
curl --fail --silent --show-error http://127.0.0.1:8088/ | python3 -m json.tool
```

![Build image app](img/image17.png)

![Menjalankan container app dan registry](img/image18.png)

![Hasil docker compose ps](img/image19.png)

![Hasil curl endpoint aplikasi http://127.0.0.1:8088/](img/image19b.png)

**Output:**

```text
NAME               IMAGE            COMMAND                  SERVICE    CREATED         STATUS                   PORTS
bab-8-app-1        pens-web:1.0     "gunicorn --bind=0.0…"   app        7 seconds ago   Up 5 seconds (healthy)   127.0.0.1:8088->8080/tcp
bab-8-registry-1   registry:3.1.1   "/entrypoint.sh /etc…"   registry   7 seconds ago   Up 6 seconds             127.0.0.1:5000->5000/tcp
```

```json
{
    "gid": 10001,
    "secret_mounted": true,
    "service": "pens-web",
    "status": "running",
    "uid": 10001
}
```

**Penjelasan:** Aplikasi Flask dijalankan melalui Gunicorn di dalam image multi-stage `python:3.11.16-slim` sebagai user `10001:10001`. Endpoint `/` membuktikan UID/GID non-root serta secret terpasang di `/run/secrets/app_secret` tanpa mengembalikan isi secret.

---

### 3.6 Langkah F — Menjalankan Negative Test Hardening

Menjalankan skrip verifikasi hardening dan menyimpan konfigurasi efektif container serta image ke `reports/`:

```bash
./scripts/verify-hardening.sh
docker inspect "$(docker compose ps -q app)" --format '{{json .HostConfig}}' > reports/app-hostconfig.json
docker image inspect pens-web:1.0 --format '{{json .Config}}' > reports/app-image-config.json
```

![Output ./scripts/verify-hardening.sh](img/image20.png)

![Menyimpan hasil docker inspect ke reports/](img/image21.png)

**Output:**

```text
[PASS] Proses aplikasi berjalan sebagai UID 10001.
[PASS] Penulisan ke filesystem root ditolak.
[PASS] tmpfs /tmp dapat digunakan aplikasi.
[PASS] Seluruh Linux capability efektif telah dihapus.
[PASS] NoNewPrivs aktif.
[PASS] Secret tersedia sebagai file read-only.
[PASS] Secret tidak diekspos sebagai APP_SECRET.
[PASS] Docker socket tidak tersedia di container aplikasi.
[PASS] Limit memory, CPU, PID, dan read-only rootfs aktif.
[PASS] Health endpoint aplikasi merespons sukses.
[PASS] Registry menolak akses anonim dengan HTTP 401.
[PASS] Total kontrol terverifikasi: 11
```

**Penjelasan:** Pengujian negatif memastikan seluruh kontrol benar-benar aktif pada runtime efektif: penulisan ke rootfs gagal, `/tmp` tmpfs berfungsi, `CapEff=0000000000000000`, `NoNewPrivs=1`, tidak ada `APP_SECRET` di env, dan tidak ada socket Docker.

---

### 3.7 Langkah G — Trivy, SBOM, dan Security Gate

Menjalankan pemindaian image, konfigurasi, secret, SBOM CycloneDX, serta verifikasi checksum laporan:

```bash
./scripts/scan-image.sh
cat reports/gate-status.txt
sha256sum --check reports/SHA256SUMS
```

![Eksekusi ./scripts/scan-image.sh (bagian 1)](img/image22.png)

![Eksekusi ./scripts/scan-image.sh (bagian 2)](img/image23.png)

![Verifikasi gate-status.txt dan sha256sum --check](img/image24.png)

**Output:**

```text
[PASS] Security gate lulus.
[PASS] Laporan, SBOM, dan checksum berhasil dibuat.
PASS
reports/trivy-image.json: OK
reports/pens-web-1.0.cdx.json: OK
reports/trivy-config.txt: OK
reports/trivy-secret.txt: OK
reports/trivy-gate.txt: OK
```

**Penjelasan:** Trivy (`aquasec/trivy:0.74.0`) memindai arsip `pens-web-1.0.tar` secara terisolasi (tanpa Docker socket) untuk menghasilkan laporan kerentanan, SBOM CycloneDX, scan konfigurasi Dockerfile/Compose, scan secret, serta mengevaluasi gate `HIGH,CRITICAL --ignore-unfixed`. *(Catatan pada gambar: pesan `No such file or directory` untuk `trivy-version.txt` dan `scanned-image-id.txt` muncul karena skrip `scan-image.sh` pada cheatsheet menyimpan metadata digest ke `local-image-digests.json`, sedangkan `gate-status.txt` bernilai `PASS` dan seluruh 5 artefak pada `SHA256SUMS` terverifikasi `OK`).*

---

### 3.8 Langkah H — Menguji dan Mengisi Private Registry

Menguji penolakan akses anonim ke registry lalu menjalankan push dan pull image terverifikasi:

```bash
curl --silent --output /dev/null --write-out 'HTTP %{http_code}\n' --cacert registry/certs/domain.crt https://localhost:5000/v2/
./scripts/push-registry.sh
```

![Uji penolakan akses anonim registry (HTTP 401)](img/image25.png)

![Output lengkap ./scripts/push-registry.sh](img/image25b.png)

**Output:**

```text
HTTP 401
Login Succeeded
1.0: digest: sha256:e36d55394db759e61121979a855b8438a14cbfda674b5728a3040cb36bb41cb2 size: 856
{"repositories":["pens-web"]}
{"name":"pens-web","tags":["1.0"]}
["pens-web@sha256:e36d55394db759e61121979a855b8438a14cbfda674b5728a3040cb36bb41cb2","localhost:5000/pens-web@sha256:e36d55394db759e61121979a855b8438a14cbfda674b5728a3040cb36bb41cb2"]
[PASS] Push, pull, katalog, tag, dan digest telah diverifikasi.
```

**Penjelasan:** Registry menolak akses anonim (`HTTP 401`). Skrip `push-registry.sh` memeriksa `reports/gate-status.txt == PASS` sebelum melakukan login, tag, push, pull ulang, serta verifikasi API `/v2/_catalog` dan `/v2/pens-web/tags/list`.

---

### 3.9 Langkah I — Membuktikan Secret Tidak Masuk Image

Memeriksa riwayat layer image dan memastikan `/run/secrets/app_secret` serta `/secrets` tidak ada di dalam image:

```bash
docker history --no-trunc pens-web:1.0 > reports/docker-history.txt
grep -qF -f secrets/app_secret.txt reports/docker-history.txt && echo FAIL || echo PASS
docker run --rm -i --network none --entrypoint sh pens-web:1.0 \
  -c 'read -r s; grep -rqsF -- "$s" /app /opt /etc /usr/local && echo FAIL || echo PASS' \
  < secrets/app_secret.txt
```

![Pemeriksaan docker history dan ketiadaan secret pada image](img/image26.png)

**Output:**
```text
[PASS] Nilai secret tidak ditemukan pada history image.
[PASS] Nilai secret tidak ditemukan pada filesystem image.
```

**Penjelasan:** Memastikan secret hanya disuntikkan saat runtime oleh Docker Compose dan tidak pernah terbawa ke dalam layer build image.

---

### 3.10 Langkah J — Cleanup

Menghentikan service dan membersihkan container serta network proyek setelah praktikum selesai:

```bash
docker compose --profile tools down --remove-orphans
```

*(Opsional untuk menghapus volume registry dan cache Trivy: `docker compose --profile tools down --volumes --remove-orphans`)*

![Cleanup container dan network Bab 8](img/image27.png)

---

## 4. Verifikasi Hasil (Tabel PASS/FAIL)

| No. | Kontrol | Evidence yang Sahih | Status |
| ---: | --- | --- | --- |
| 1 | User non-root | `id -u` dan response `/` menunjukkan `uid=10001`, `gid=10001` | `PASS` |
| 2 | Read-only rootfs | Negative test `touch /unauthorized-write` ditolak | `PASS` |
| 3 | Writable path terkontrol | File sementara pada `/tmp` berhasil dibuat dan dihapus | `PASS` |
| 4 | Capability | `CapEff` pada `/proc/1/status` bernilai `0000000000000000` | `PASS` |
| 5 | Privilege escalation | `NoNewPrivs` pada `/proc/1/status` bernilai `1` | `PASS` |
| 6 | Secret injection | `/run/secrets/app_secret` tersedia read-only; `APP_SECRET` tidak ada di env | `PASS` |
| 7 | Docker socket | `/var/run/docker.sock` tidak terpasang di container aplikasi | `PASS` |
| 8 | Resource limit | `docker inspect` mengonfirmasi limit memory, CPU, PID, dan `ReadonlyRootfs` aktif | `PASS` |
| 9 | Healthcheck | `docker compose ps` berstatus `healthy`, `/health` merespons HTTP 200 | `PASS` |
| 10 | Scan lengkap | Laporan JSON, config, secret, SBOM CycloneDX, dan `SHA256SUMS` valid (`OK`) | `PASS` |
| 11 | Security gate | `reports/gate-status.txt` bernilai `PASS` | `PASS` |
| 12 | TLS registry | `curl --cacert` dan `docker login` berhasil memvalidasi sertifikat | `PASS` |
| 13 | Authentication | Request `/v2/` anonim ditolak dengan `HTTP 401` | `PASS` |
| 14 | Distribusi | Push, pull, `/v2/_catalog`, `/v2/pens-web/tags/list`, dan digest terverifikasi | `PASS` |

---

## 5. Analisis Hasil

### 5.1 Masalah yang Muncul dan Cara Mendiagnosisnya

| Gejala / Masalah | Diagnosis | Tindakan yang Diterapkan |
| --- | --- | --- |
| **1) Gate Trivy `BLOCKED` & `tmpfs` penuh** | Awalnya Trivy gagal mengunduh database (133.71 MiB) karena `tmpfs /tmp` pada `compose.yaml` dibatasi `64m`. Setelah dinaikkan ke `512m`, gate mengembalikan `BLOCKED` akibat 7 CVE `HIGH` Debian 13.7 serta 2 CVE `HIGH` pada `setuptools` (`jaraco.context` CVE-2026-23949 & `wheel` CVE-2026-24049). | Menambahkan `apt-get upgrade -y` di stage runtime serta menghapus `setuptools`/`wheel` yang tidak dibutuhkan saat runtime pada `/opt/venv` dan sistem Python, sehingga gate lulus (`PASS`). |
| **2) Akses Port & Permission File** | Network `internal: true` memblokir port publish host pada Docker Engine 29. Selain itu, permission file `htpasswd`, `domain.key`, dan `app_secret.txt` perlu terbaca oleh container tanpa `CAP_DAC_OVERRIDE` dan dengan UID `10001`. | Menyesuaikan network ke `driver: bridge` dan mengatur permission file aset agar terbaca sesuai UID runtime container. |

### 5.2 Risiko Keamanan dan Operasional pada Bab Ini

- **Mount Docker socket:** Memberi akses ke daemon engine yang setara hak root pada host.
- **Hardcoded secret / ENV:** Dapat diekstrak melalui `docker inspect`, layer history, atau log aplikasi.
- **Drift & CVE baru:** Image yang bersih saat build dapat memiliki temuan baru ketika database advisori diperbarui.

### 5.3 Rekomendasi untuk Environment Production-like

1. Gunakan sertifikat dari CA internal/publik terpercaya dengan rotasi terjadwal.
2. Simpan secret pada secret manager (seperti HashiCorp Vault atau Kubernetes Secrets) dengan audit dan rotasi otomatis.
3. Terapkan penandatanganan artefak (Cosign), verifikasi digest pada deployment, dan pemindaian terjadwal di registry serta CI/CD.

---

## 6. Evaluasi dan Latihan Mandiri

1. **Apa dampak `pids_limit` terhadap pencegahan fork bomb?**  
   `pids_limit` membatasi jumlah maksimum proses/thread di dalam cgroup container sehingga skenario pembuatan proses massal (fork bomb) ditolak kernel pada batas container dan tidak menghabiskan tabel proses host.

2. **Apa perbedaan hasil Trivy dengan dan tanpa `--ignore-unfixed`?**  
   Dengan `--ignore-unfixed`, gate hanya gagal untuk CVE yang sudah memiliki patch resmi, sedangkan tanpa flag tersebut seluruh CVE `HIGH`/`CRITICAL` (termasuk yang belum ada perbaikannya) ikut dilaporkan dan memblokir gate. Risiko menerima temuan unfixed adalah tetap adanya celah terbuka jika tidak ada compensating control.

3. **Mengapa pinning versi dependency penting untuk reproduktibilitas build?**  
   Pinning versi (atau hash lock) memastikan setiap build menghasilkan paket identik, mencegah masuknya versi baru yang membawa regresi atau CVE secara diam-diam.

4. **Apa perbedaan jaminan tag dengan digest?**  
   Tag bersifat mutable (dapat ditimpa ke image berbeda), sedangkan digest (`sha256:...`) bersifat immutable dan menjamin artefak yang di-pull identik bit-per-bit dengan yang diuji.

5. **Bagaimana prosedur rotasi password registry dan sertifikat tanpa kehilangan image?**  
   Simpan data registry pada volume persisten, perbarui file `htpasswd` atau sertifikat TLS di bind mount, lalu restart container registry (`docker compose up -d --force-recreate registry`) tanpa menghapus volume.

6. **Mengapa autentikasi `htpasswd` bawaan registry belum cukup untuk skenario multi-tim?**  
   Basic auth `htpasswd` hanya memvalidasi autentikasi global (siapa yang boleh mengakses registry), tetapi tidak menyediakan otorisasi granular per repository (misalnya read-only vs push-only per tim).

7. **Apa cakupan Docker Bench for Security dibanding Trivy?**  
   Trivy memindai image, dependency, secret, dan konfigurasi statis; sedangkan Docker Bench for Security mengaudit konfigurasi host, daemon Docker, dan runtime container terhadap CIS Docker Benchmark.

8. **Elemen apa yang harus ada dalam dokumen exception/waiver untuk CVE unfixed?**  
   Owner yang bertanggung jawab, alasan bisnis/teknis, analisis ketercapaian jalur (reachability), compensating control/mitigasi sementara, tanggal kedaluwarsa waiver, serta bukti persetujuan.

---

## 7. Kesimpulan

Praktikum Bab 8 berhasil mengimplementasikan pendekatan *defense in depth* untuk keamanan container. Aplikasi Flask berjalan pada image multi-stage non-root (`UID/GID 10001`) dengan root filesystem read-only, tanpa Linux capabilities (`CapEff=0`), `NoNewPrivs=1`, resource limits aktif, serta injeksi secret melalui `/run/secrets/app_secret` yang terbukti tidak masuk ke layer image. Pemindaian Trivy menghasilkan laporan CVE, konfigurasi, secret, dan SBOM CycloneDX dengan status security gate `PASS` setelah remediasi paket Debian dan penghapusan `setuptools`/`wheel` pada runtime. Private registry berhasil diamankan menggunakan TLS dan autentikasi `htpasswd` bcrypt, menolak akses anonim (`HTTP 401`), serta memverifikasi siklus push/pull berdasarkan digest.

---

## 8. Daftar Pustaka

1. NIST SP 800-190 — *Application Container Security Guide*. https://csrc.nist.gov/pubs/sp/800/190/final
2. Docker — *Building best practices*. https://docs.docker.com/build/building/best-practices/
3. Docker — *Resource constraints*. https://docs.docker.com/engine/containers/resource_constraints/
4. Docker — *Seccomp profiles*. https://docs.docker.com/engine/security/seccomp/
5. Docker — *Manage secrets in Compose*. https://docs.docker.com/compose/how-tos/use-secrets/
6. Docker — *Verify registry certificates*. https://docs.docker.com/engine/security/certificates/
7. CNCF Distribution — *Deploy a registry*. https://distribution.github.io/distribution/about/deploying/
8. Trivy — *Container image scanning*. https://trivy.dev/docs/latest/guide/target/container_image/
9. OWASP *Docker Security Cheat Sheet*. https://cheatsheetseries.owasp.org/cheatsheets/Docker_Security_Cheat_Sheet.html
