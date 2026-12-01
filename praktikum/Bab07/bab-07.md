# Bab 7 — Monitoring Resource dengan Prometheus, cAdvisor, Node Exporter, dan Grafana

| | |
| --- | --- |
| **Nama** | `Arsyita Devanaya Arianto` |
| **NRP / NIM** | `3126640046` |
| **Kelas** | `D4 LJ IT B` |

**Lingkungan Lab:** WSL 2 Linux (`ubuntu123@DESKTOP-7A8ST0O:~/docker-lab/bab-7`), Prometheus `v3.14.0`, Grafana `13.1.4`, Node Exporter `v1.12.1`, cAdvisor `v0.60.5`

---

## Daftar Isi

- [1. Tujuan dan Ruang Lingkup](#1-tujuan-dan-ruang-lingkup)
- [2. Landasan Teori](#2-landasan-teori)
- [3. Pelaksanaan Praktikum](#3-pelaksanaan-praktikum)
    - [3.1 Langkah A — Penyiapan Direktori dan Berkas Lab (Kotak Script 1–12)](#31-langkah-a--penyiapan-direktori-dan-berkas-lab-kotak-script-112)
    - [3.2 Langkah B — Izin Eksekusi, Validasi Statis, dan Unit Test Rule](#32-langkah-b--izin-eksekusi-validasi-statis-dan-unit-test-rule)
    - [3.3 Langkah C — Menjalankan dan Memverifikasi Stack Monitoring](#33-langkah-c--menjalankan-dan-memverifikasi-stack-monitoring)
    - [3.4 Langkah D — Pengujian Query PromQL Dasar](#34-langkah-d--pengujian-query-promql-dasar)
    - [3.5 Langkah E — Pengujian Beban Container (`load-generator`)](#35-langkah-e--pengujian-beban-container-load-generator)
    - [3.6 Langkah F — Negative Test `TargetDown` dan Pemulihan](#36-langkah-f--negative-test-targetdown-dan-pemulihan)
    - [3.7 Langkah G — Integrasi Read-Only Log PostgreSQL Bab 6](#37-langkah-g--integrasi-read-only-log-postgresql-bab-6)
    - [3.8 Langkah H — Cleanup](#38-langkah-h--cleanup)
- [4. Verifikasi Hasil (Tabel PASS/FAIL)](#4-verifikasi-hasil-tabel-passfail)
- [5. Analisis Hasil](#5-analisis-hasil)
    - [5.1 Masalah yang Muncul dan Cara Mendiagnosisnya](#51-masalah-yang-muncul-dan-cara-mendiagnosisnya)
    - [5.2 Batas Interpretasi WSL 2 serta Risiko Keamanan dan Operasional](#52-batas-interpretasi-wsl-2-serta-risiko-keamanan-dan-operasional)
    - [5.3 Rekomendasi untuk Environment Production-like](#53-rekomendasi-untuk-environment-production-like)
- [6. Evaluasi dan Latihan Mandiri](#6-evaluasi-dan-latihan-mandiri)
- [7. Kesimpulan](#7-kesimpulan)
- [8. Daftar Pustaka](#8-daftar-pustaka)

---

## 1. Tujuan dan Ruang Lingkup

Praktikum Bab 7 bertujuan untuk:

1. Membedakan peran *monitoring metrics* (mendeteksi gejala kuantitatif sistem) dan *centralized logging* (menelusuri penyebab kejadian).
2. Menjalankan **Prometheus** sebagai *scraper* dan *time-series database* (TSDB) beserta *recording rules*, *alerting rules*, dan *unit test* menggunakan `promtool`.
3. Mengumpulkan metrik level host menggunakan **Node Exporter** dan metrik level container menggunakan **cAdvisor**.
4. Memprovisikan *data source* dan dashboard **Grafana** secara deklaratif (*configuration-as-code*).
5. Mengintegrasikan database log **PostgreSQL Bab 6** ke Grafana melalui jaringan lintas-stack dan akun *read-only* (`grafana_reader`).

Ruang lingkup praktikum mencakup pembangunan stack di `~/docker-lab/bab-7`, validasi aturan PromQL dengan `promtool`, pengujian beban CPU terkontrol (`0.50` core), *negative test* penghentian target untuk memicu alert `TargetDown`, serta integrasi kueri log JSONB dari Bab 6.

---

## 2. Landasan Teori

### 2.1 Monitoring vs Logging dalam Observability

*Monitoring* menjawab pertanyaan **"apa yang sedang terjadi"** melalui data numerik *time-series* berdimensi rendah yang efisien untuk agregasi tren dan *alerting*. Sebaliknya, *logging* menjawab **"mengapa hal itu terjadi"** melalui rekaman kejadian (*event*) berdimensi tinggi seperti `request_id` atau pesan galat. Menggabungkan keduanya mencegah respons insiden berhenti hanya pada gejala resource.

### 2.2 Arsitektur Pull Prometheus dan Tipe Metrik

Prometheus bekerja dengan model *pull* (*scraping* berkala ke endpoint `/metrics` melalui jaringan internal `bab7-monitoring-net` setiap `15s` dengan `scrape_timeout: 10s`). Dua tipe metrik utama yang digunakan pada praktikum ini:

- **Counter** (misalnya `node_cpu_seconds_total`, `container_cpu_usage_seconds_total`): nilainya monoton naik hingga proses *restart*, sehingga wajib dianalisis menggunakan fungsi laju seperti `rate(...[5m])` dan bukan dibaca nilai mentahnya.
- **Gauge** (misalnya `up`, `node_memory_MemAvailable_bytes`, `container_memory_working_set_bytes`): nilainya dapat naik dan turun sesuai kondisi sesaat.

### 2.3 Recording Rules, Alerting Rules, dan Makna `up = 1`

*Recording rules* menghitung lebih awal ekspresi PromQL yang sering dipakai dashboard agar beban kueri lebih ringan dan penamaannya konsisten (`level:metric:operations`). *Alerting rules* menambahkan kondisi ambang batas dan klausa `for` untuk menahan lonjakan sesaat (*flapping*) sebelum berstatus `firing`. Metrik `up = 1` hanya membuktikan endpoint exporter berhasil di-*scrape* sebelum *timeout*, bukan jaminan layanan bebas saturasi atau bug bisnis.

| Komponen | Peran Utama | Akses Jaringan pada Lab |
| --- | --- | --- |
| **Prometheus** (`v3.14.0`) | Scrape `/metrics`, evaluasi rule, dan TSDB | `127.0.0.1:9090` + internal `monitoring-net` |
| **Node Exporter** (`v1.12.1`) | Mengekspos metrik host/VM (CPU, RAM, filesystem, net) | Hanya internal `monitoring-net:9100` |
| **cAdvisor** (`v0.60.5`) | Mengekspos metrik cgroup container Docker | Hanya internal `monitoring-net:8080` |
| **Grafana** (`13.1.4`) | Visualisasi PromQL dan eksplorasi SQL log Bab 6 | `127.0.0.1:3000` + internal `monitoring-net` |
| **PostgreSQL Bab 6** (`16-alpine`) | Penyimpanan log `logs.fluentbit` dari Fluent Bit | Terhubung ke `bab7-monitoring-net` (`grafana_reader`) |

---

## 3. Pelaksanaan Praktikum

### 3.1 Langkah A — Penyiapan Direktori dan Berkas Lab (Kotak Script 1–12)

Membuat struktur direktori kerja `~/docker-lab/bab-7` untuk memisahkan konfigurasi Prometheus, provisioning Grafana, skrip verifikasi, dan laporan:

```bash
mkdir -p ~/docker-lab/bab-7/{prometheus/rules,prometheus/tests,grafana/provisioning/datasources,grafana/provisioning/dashboards,grafana/dashboards,scripts,reports}
cd ~/docker-lab/bab-7
tree
```

![Pembuatan struktur direktori kerja Bab 7](img/image1.png)

Selanjutnya seluruh 12 berkas konfigurasi dibuat sesuai rancangan laboratorium:

**Kotak Script 1 — File `.env.example` dan `.env` (`chmod 600 .env`)**

Menyimpan kredensial admin lokal Grafana serta akun baca khusus `grafana_reader` untuk integrasi database `labdb` Bab 6:

![Pembuatan .env.example, penyalinan ke .env, dan pembatasan izin 600](img/image0.png)

**Kotak Script 2 — File `.gitignore`**

Mencegah `.env`, isi `reports/*`, dan berkas `*.log` ikut terlacak ke dalam Git:

![Konfigurasi file .gitignore](img/image2.png)

**Kotak Script 3 — File `compose.yaml`**

Mendefinisikan service `prometheus`, `grafana`, `node-exporter`, `cadvisor`, serta `load-generator` (profil `load`, dibatasi `cpus: 0.50` dan `mem_limit: 64m`). Port antarmuka hanya diikat ke loopback (`127.0.0.1:9090` dan `127.0.0.1:3000`), sedangkan exporter tetap tertutup di jaringan internal `bab7-monitoring-net`:

![Konfigurasi compose.yaml untuk stack monitoring Bab 7](img/image3.png)

**Kotak Script 4 — File `prometheus/prometheus.yml`**

Mengatur `scrape_interval: 15s`, `scrape_timeout: 10s`, `evaluation_interval: 15s`, pemuatan file rule, serta tiga target statis (`prometheus:9090`, `node-exporter:9100`, `cadvisor:8080`):

![Konfigurasi scrape dan rule pada prometheus/prometheus.yml](img/image4.png)

**Kotak Script 5 — File `prometheus/rules/recording-rules.yml`**

Mendefinisikan 5 *recording rules* untuk rasio utilisasi CPU host, rasio memori host, ketersediaan filesystem non-ephemeral, pemakaian CPU container per core (`rate1m`), dan *working set* memori container:

![Definisi lima recording rules pada recording-rules.yml](img/image5.png)

**Kotak Script 6 — File `prometheus/rules/alert-rules.yml`**

Mendefinisikan 5 *alerting rules*: `TargetDown` (`up == 0` selama `1m`), `HostHighCPU`, `HostLowAvailableMemory`, `ContainerHighCPU` (`> 0.30` core selama `1m`), dan `PrometheusRuleEvaluationFailure`:

![Definisi alerting rules pada alert-rules.yml](img/image6.png)

**Kotak Script 7 — File `prometheus/tests/rules.test.yml`**

Menyediakan *unit test* deterministik untuk memverifikasi bahwa deret input `up` bernilai `'1 0 0 0'` memicu alert `TargetDown` pada `eval_time: 2m` lengkap dengan label dan anotasi yang diharapkan:

![Definisi unit test alert TargetDown pada rules.test.yml](img/image7.png)

**Kotak Script 8 — File `grafana/provisioning/datasources/datasources.yml`**

Memprovisikan dua *data source* otomatis (`editable: false`): `Prometheus Bab 7` (`uid: prometheus-bab7`, default) dan `PostgreSQL Logs Bab 6` (`uid: postgres-logs-bab6`):

![Provisioning datasource Prometheus dan PostgreSQL pada datasources.yml](img/image8.png)

**Kotak Script 9 — File `grafana/provisioning/dashboards/provider.yml`**

Mengarahkan Grafana memuat berkas JSON dashboard dari `/var/lib/grafana/dashboards` ke folder **DevSecOps Lab** dengan `allowUiUpdates: false`:

![Provisioning provider dashboard pada provider.yml](img/image9.png)

**Kotak Script 10 — File `grafana/dashboards/bab-7-overview.json`**

Mendefinisikan dashboard **Bab 7 — Resource Monitoring** yang berisi 5 panel: *Jumlah Target Up*, *Utilisasi CPU Host*, *Utilisasi Memori Host*, *Top 5 CPU Container*, dan *Top 5 Memori Container*:

![Definisi JSON dashboard bab-7-overview.json](img/image10.png)

**Kotak Script 11 — File `scripts/verify-stack.sh`**

Skrip verifikasi otomatis kesiapan endpoint HTTP Prometheus & Grafana, jumlah target `UP`, validitas 4 kueri PromQL, serta pemeriksaan `promtool`:

![Skrip otomasi verifikasi scripts/verify-stack.sh](img/image11.png)

**Kotak Script 12 — File `scripts/connect-bab6.sh`**

Skrip integrasi lintas-stack yang menyambungkan container `postgres-db` Bab 6 ke `bab7-monitoring-net` dan membuat akun khusus `grafana_reader` berhak `SELECT` saja pada skema `logs`:

![Skrip integrasi read-only scripts/connect-bab6.sh](img/image12.png)

---

### 3.2 Langkah B — Izin Eksekusi, Validasi Statis, dan Unit Test Rule

Memberikan izin eksekusi skrip dan memvalidasi sintaks Bash, skema `compose.yaml`, serta format JSON dashboard sebelum menyalakan container:

```bash
chmod +x scripts/verify-stack.sh scripts/connect-bab6.sh
bash -n scripts/verify-stack.sh
bash -n scripts/connect-bab6.sh
docker compose config --quiet
python3 -m json.tool grafana/dashboards/bab-7-overview.json >/dev/null
```

![Validasi statis skrip Bash, Compose, dan JSON dashboard](img/image13.png)

Selanjutnya dijalankan validasi konfigurasi dan *unit test* rule menggunakan `promtool` di dalam image `prom/prometheus:v3.14.0`:

```bash
docker compose run --rm --no-deps --entrypoint /bin/promtool \
  prometheus check config /etc/prometheus/prometheus.yml

docker compose run --rm --no-deps --entrypoint /bin/promtool \
  prometheus test rules /etc/prometheus/tests/rules.test.yml
```

![Inisialisasi image prom/prometheus:v3.14.0 saat menjalankan promtool check config](img/image14.png)

![Hasil unit test promtool test rules mengembalikan SUCCESS](img/image15.png)

**Penjelasan:** Seluruh validasi sintaks statis keluar dengan kode `0` tanpa galat, dan pengujian `promtool test rules` menghasilkan `SUCCESS`, membuktikan logika ekspresi serta anotasi `TargetDown` valid sebelum stack dijalankan.

---

### 3.3 Langkah C — Menjalankan dan Memverifikasi Stack Monitoring

Mengunduh seluruh image yang telah di-*pin* versinya lalu menyalakan stack monitoring:

```bash
docker compose pull
docker compose up -d
```

![Unduhan image cadvisor, grafana, node-exporter, dan prometheus](img/image16.png)

Saat `docker compose up -d` pertama kali dieksekusi di lingkungan WSL 2, container `bab-7-node-exporter-1` gagal berjalan karena galat *mount propagation*:
`Error response from daemon: path / is mounted on / but it is not a shared or slave mount`.
Setelah konfigurasi volume `node-exporter` pada `compose.yaml` disesuaikan dari `/:/host:ro,rslave` menjadi `/:/host:ro`, keempat service berhasil menyala penuh (`[+] up 4/4`):

![Diagnosis galat mount rslave di WSL 2, perbaikan compose.yaml, dan keberhasilan startup 4 container](img/image17.png)

Memeriksa status container dan menjalankan `./scripts/verify-stack.sh`:

```bash
docker compose ps
./scripts/verify-stack.sh
```

![Status keempat container berjalan pada docker compose ps](img/image18.png)

![Output lengkap ./scripts/verify-stack.sh dengan seluruh pemeriksaan PASS](img/image19.png)

**Output utama verifikasi:**

```text
[PASS] Prometheus siap: http://127.0.0.1:9090/-/ready
[PASS] Grafana siap: http://127.0.0.1:3000/api/health
[PASS] Sedikitnya tiga target berstatus up.
[PASS] PromQL valid: up
[PASS] PromQL valid: instance:node_cpu_utilisation:ratio_rate5m
[PASS] PromQL valid: instance:node_memory_utilisation:ratio
[PASS] PromQL valid: container_memory_working_set_bytes
SUCCESS: /etc/prometheus/prometheus.yml is valid prometheus config file syntax
SUCCESS: 5 rules found (recording-rules.yml & alert-rules.yml)
[PASS] Verifikasi dasar stack selesai.
```

Antarmuka web Grafana (`http://127.0.0.1:3000`) dan Prometheus (`http://127.0.0.1:9090`) juga telah dapat diakses secara lokal dengan status provisioning *data source* dan *dashboard* selesai (`COMPLETE`):

![Halaman utama Grafana dengan status datasource dan dashboard terprovisi](img/image20.png)

![Antarmuka web query Prometheus siap digunakan](img/image21.png)

---

### 3.4 Langkah D — Pengujian Query PromQL Dasar

Mengeksekusi kueri PromQL dasar pada antarmuka Prometheus untuk memastikan metrik host dan container benar-benar terisi nilai (*result vector* tidak kosong):

1. `up` — ketiga target (`node-exporter:9100`, `prometheus:9090`, `cadvisor:8080`) bernilai `1`.
2. `instance:node_cpu_utilisation:ratio_rate5m * 100` — utilisasi CPU VM host terukur `1.098%`.
3. `instance:node_memory_utilisation:ratio * 100` — utilisasi memori VM host terukur `11.324%`.
4. `topk(5, container:cpu_usage_cores:rate1m)` — menampilkan 5 container dengan pemakaian CPU tertinggi pada kondisi normal (`bab-7-cadvisor-1` `0.029` core, `bab-7-grafana-1` `0.014` core, `bab-6-postgres-db-1` `0.009` core, `bab-7-prometheus-1` `0.0078` core, dan `bab-7-node-exporter-1` `0.0014` core).

![Hasil eksekusi empat query PromQL dasar pada Prometheus Web UI](img/image22.png)

---

### 3.5 Langkah E — Pengujian Beban Container (`load-generator`)

Menjalankan container generator beban dengan batas `cpus: 0.50` selama lebih dari dua menit untuk menguji pembatasan cgroup sekaligus evaluasi alert saturasi container:

```bash
docker compose --profile load up -d load-generator
```

Hasil pengamatan PromQL pada Prometheus:
- `container:cpu_usage_cores:rate1m{name=~".*load-generator.*"}` menunjukkan nilai **`0.500012`** core — membuktikan kuota `cpus: 0.50` bekerja menahan loop tak hingga tepat di setengah core CPU.
- `ALERTS{alertname="ContainerHighCPU"}` berubah menjadi **`alertstate="firing"`** (`1`) untuk `name="bab-7-load-generator-1"` karena pemakaian `0.50` core melampaui ambang `> 0.30` core selama lebih dari `for: 1m`.

![Pembuktian pemakaian 0.50 core oleh load-generator dan aktifnya alert ContainerHighCPU](img/image23.png)

Setelah bukti diperoleh, generator beban dihentikan dan dihapus agar tidak terus membebani CPU:

```bash
docker compose --profile load stop load-generator
docker compose --profile load rm -f load-generator
```

![Penghentian dan penghapusan container load-generator](img/image24.png)

---

### 3.6 Langkah F — Negative Test `TargetDown` dan Pemulihan

Menguji deteksi kegagalan target dengan menghentikan `node-exporter` secara sengaja:

```bash
docker compose stop node-exporter
```

1. **Fase Transisi (< 1 menit):** Segera setelah `node-exporter` dihentikan, kueri `up{job="node-exporter"}` langsung turun menjadi **`0`**, tetapi kueri `ALERTS{alertname="TargetDown",alertstate="firing"}` masih mengembalikan *Empty query result* karena durasi tahan `for: 1m` belum terpenuhi (status alert masih *pending*).

![Kondisi sesaat setelah node-exporter berhenti: up bernilai 0 sementara alert belum firing](img/image27.png)

2. **Fase Firing (> 75 detik):** Setelah melewati jendela evaluasi `for: 1m`, kueri `ALERTS{alertname="TargetDown",alertstate="firing"}` menghasilkan nilai **`1`** dengan label `instance="node-exporter:9100"`, `job="node-exporter"`, dan `severity="warning"`.

![Alert TargetDown berstatus firing setelah node-exporter mati melampaui 1 menit](img/image26.png)

Target kemudian dipulihkan kembali menggunakan `docker compose start node-exporter` sehingga `up{job="node-exporter"}` kembali bernilai `1` dan alert kembali nonaktif.

---

### 3.7 Langkah G — Integrasi Read-Only Log PostgreSQL Bab 6

Menghubungkan stack monitoring Bab 7 dengan database log terpusat Bab 6 tanpa membuka port `5432` ke host dan tanpa memberikan akun administrator database kepada Grafana:

```bash
./scripts/connect-bab6.sh
```

![Eksekusi ./scripts/connect-bab6.sh membuat role read-only dan me-restart Grafana](img/image28.png)

**Output:** Skrip berhasil melampirkan `bab-6-postgres-db-1` ke jaringan `bab7-monitoring-net` dengan alias `postgres-db`, mengeksekusi `CREATE ROLE`, `ALTER ROLE`, `GRANT`, serta `ALTER DEFAULT PRIVILEGES` untuk akun *read-only* `grafana_reader`, me-*restart* container `bab-7-grafana-1`, dan mencetak `[PASS] PostgreSQL Bab 6 terhubung dengan role read-only.`

Selanjutnya pada menu **Grafana → Explore** dengan *data source* **PostgreSQL Logs Bab 6**, dijalankan kueri SQL terhadap tabel `logs.fluentbit`:

```sql
SELECT
  time AS "time",
  tag,
  replace(data ->> 'container_name', '/', '') AS container_name,
  data ->> 'source' AS source,
  data ->> 'log' AS log_message
FROM logs.fluentbit
ORDER BY time DESC
LIMIT 200;
```

*(Catatan: pada pengujian korelasi waktu aktif digunakan klausa `WHERE $__timeFilter(time)`, sedangkan pada tangkapan layar berikut klausa filter waktu dilepas sementara agar rekaman historis generator Bab 6 dari pukul `13:22:54–13:22:55` langsung terlihat utuh).*

![Hasil eksplorasi tabel logs.fluentbit Bab 6 langsung dari antarmuka Grafana Explore](img/image29.png)

Data log JSONB dari ketiga service (`bab-6-generator-api-1`, `bab-6-generator-auth-1`, dan `bab-6-generator-worker-1`) tampil lengkap di Grafana menggunakan hak akses baca terbatas.

---

### 3.8 Langkah H — Cleanup

Menghentikan seluruh container Bab 7 setelah seluruh bukti terkumpul:

```bash
docker compose --profile load down --remove-orphans
docker compose --profile load down --volumes --remove-orphans
```

![Proses cleanup container dan volume stack Bab 7](img/image30.png)

*(Catatan pada output cleanup: peringatan `! Network bab7-monitoring-net Resource is still in use` muncul secara wajar karena container `bab-6-postgres-db-1` dari stack Bab 6 masih terlampir ke jaringan `bab7-monitoring-net` hasil langkah integrasi `connect-bab6.sh`; jaringan tersebut otomatis terhapus setelah stack Bab 6 dihentikan atau diputus dari network).*

---

## 4. Verifikasi Hasil (Tabel PASS/FAIL)

| No. | Skenario | Evidence yang Sahih | Status |
| ---: | --- | --- | --- |
| 1 | Validasi Compose & JSON | `docker compose config --quiet` dan `python3 -m json.tool` keluar dengan kode `0` | `PASS` |
| 2 | Unit test rule | `promtool test rules` mengembalikan `SUCCESS` | `PASS` |
| 3 | Kesiapan Prometheus | `http://127.0.0.1:9090/-/ready` merespons siap (`[PASS]`) | `PASS` |
| 4 | Kesiapan Grafana | `http://127.0.0.1:3000/api/health` merespons siap (`[PASS]`) | `PASS` |
| 5 | Target scrape | Ketiga target (`prometheus`, `node-exporter`, `cadvisor`) berstatus `up = 1` | `PASS` |
| 6 | Host metrics | Rasio CPU (`1.098%`) dan memori (`11.324%`) mengembalikan nilai valid | `PASS` |
| 7 | Container metrics | `topk(5, container:cpu_usage_cores:rate1m)` menampilkan nama dan pemakaian container | `PASS` |
| 8 | Provisioning Grafana | Data source dan dashboard **Bab 7 — Resource Monitoring** terprovisi otomatis | `PASS` |
| 9 | Load test & alert CPU | `load-generator` terukur `0.500` core dan memicu `ContainerHighCPU` (`firing`) | `PASS` |
| 10 | Negative test `TargetDown` | Saat `node-exporter` dihentikan: `up=0` (pending <1m) lalu `TargetDown` `firing` (>1m) | `PASS` |
| 11 | Recovery target | `docker compose start node-exporter` mengembalikan target ke status sehat | `PASS` |
| 12 | Integrasi log Bab 6 | `connect-bab6.sh` `[PASS]` dan Grafana Explore menampilkan log `logs.fluentbit` | `PASS` |

---

## 5. Analisis Hasil

### 5.1 Masalah yang Muncul dan Cara Mendiagnosisnya

| Gejala / Masalah | Diagnosis | Tindakan Korektif |
| --- | --- | --- |
| **1) `node-exporter` gagal start (`not a shared or slave mount`)** | Saat `docker compose up -d` dijalankan di WSL 2, Docker menolak opsi propagasi `/:/host:ro,rslave` karena root mount `/` pada VM Linux WSL 2 tidak dipasang sebagai *shared* atau *slave mount*. | Mengubah definisi volume `node-exporter` di `compose.yaml` menjadi `/:/host:ro`, lalu menjalankan ulang `docker compose up -d` hingga keempat service berstatus `Running`. Dampak: mount dinamis baru di host setelah container hidup tidak otomatis terpropagasi, namun seluruh metrik utama CPU, RAM, dan filesystem tetap terbaca normal. |
| **2) Network `bab7-monitoring-net` berstatus `Resource is still in use` saat cleanup** | Pemeriksaan integrasi menunjukkan skrip `connect-bab6.sh` menyambungkan container aktif `bab-6-postgres-db-1` ke `bab7-monitoring-net`, sehingga Docker mencegah penghapusan jembatan jaringan selama endpoint container Bab 6 masih melekat. | Memutuskan koneksi dengan `docker network disconnect bab7-monitoring-net bab-6-postgres-db-1` atau menghentikan stack Bab 6 sebelum menghapus jaringan Bab 7. |

### 5.2 Batas Interpretasi WSL 2 serta Risiko Keamanan dan Operasional

- **Batas Interpretasi WSL 2:** Pada lingkungan Windows dengan WSL 2, Node Exporter dan cAdvisor mengamati kernel serta alokasi resource *utility VM* Linux tempat Docker berjalan, bukan keseluruhan pemakaian CPU/RAM native sistem operasi Windows. Selain itu, pemakaian `0.50` core oleh `load-generator` terlihat signifikan pada level container, tetapi tampak kecil pada persentase CPU host secara keseluruhan karena dibagi terhadap jumlah vCPU VM.
- **Hak Istimewa `privileged: true` pada cAdvisor:** Memberi visibilitas luas ke perangkat dan runtime host; apabila container cAdvisor berhasil dieksploitasi, penyerang berpotensi menembus isolasi container.
- **Kebocoran Informasi Endpoint Metrik & Tanpa TLS Internal:** Endpoint `/metrics` memuat nama container, versi komponen, path filesystem, dan pola beban. Koneksi Grafana ke PostgreSQL Bab 6 juga masih menggunakan `sslmode: disable` di jaringan bridge lokal.
- **Ilusi Ketersediaan (`up = 1`):** Status `up = 1` hanya membuktikan exporter merespons scrape HTTP; aplikasi bisa saja mengalami saturasi CPU, *deadlock*, atau kegagalan database meskipun semua target berstatus `UP`.

### 5.3 Rekomendasi untuk Environment Production-like

1. **Pengurangan Privilege & Isolasi Jaringan:** Ganti `privileged: true` pada cAdvisor dengan kapabilitas/mount minimum sesuai platform (misalnya metrik bawaan kubelet/cgroups v2), pertahankan exporter hanya di jaringan internal, dan aktifkan TLS (`sslmode: verify-full`) untuk koneksi PostgreSQL maupun reverse proxy Grafana/Prometheus.
2. **Manajemen Kredensial & RBAC:** Kelola password admin Grafana dan akun database melalui *secret manager* (bukan file `.env` statis), integrasikan login Grafana dengan SSO/OIDC (seperti Keycloak), serta pertahankan prinsip *least privilege* (`SELECT`-only untuk pembaca log).
3. **Pengendalian Cardinality & Alerting Berbasis SLO:** Hindari memasukkan label berdimensi tinggi (`user_id`, `request_id`) ke dalam metrik Prometheus; simpan atribut tersebut di log PostgreSQL/Loki, dan hubungkan alert ke Alertmanager dengan *runbook* serta indikator dampak pengguna (SLI/SLO).

---

## 6. Evaluasi dan Latihan Mandiri

1. **Mengapa Prometheus menggunakan *scrape (pull) model* dan bukan hanya *push model*?**  
   Dengan model *pull*, Prometheus memegang kendali penuh atas kapan dan seberapa sering target diambil datanya sehingga collector tidak mudah kebanjiran trafik (*thundering herd*) dari ribuan service yang mengirim metrik bersamaan, serta Prometheus dapat langsung mendeteksi ketiadaan target melalui metrik bawaan `up == 0`.

2. **Apa dampak `scrape_interval` terlalu kecil terhadap storage dan network?**  
   Interval yang terlalu rapat (misalnya 1–5 detik untuk seluruh target) melipatgandakan trafik HTTP scrape, konsumsi CPU saat evaluasi kompresi blok TSDB, serta pertumbuhan pemakaian disk karena jumlah sampel per *time series* meningkat berbanding lurus dengan frekuensi scrape.

3. **Mengapa `rate()` diperlukan untuk counter seperti `node_cpu_seconds_total`?**  
   `node_cpu_seconds_total` adalah *counter* akumulatif sejak sistem menyala dan nilainya akan ter-reset ke `0` saat host/container *restart*. Fungsi `rate()` menghitung rata-rata laju kenaikan per detik dalam jendela waktu tertentu (serta menangani *counter reset* secara otomatis), sehingga menghasilkan persentase utilisasi aktual yang bermakna.

4. **Apa indikator awal container mengalami *memory pressure*?**  
   Nilai `container_memory_working_set_bytes` yang terus mendekati batas `mem_limit` (`container_spec_memory_limit_bytes`), meningkatnya aktivitas *page fault* mayor (`container_memory_failures_total{type="pgmajfault"}`), pemakaian swap, hingga kejadian `OOMKilled` dan kenaikan jumlah *restart* container.

5. **Bagaimana menghubungkan alert metrics dengan pencarian log?**  
   Catat rentang waktu (*timestamp* mulai–selesai) dan label identitas (`container_name` / `service`) dari alert atau grafik *spike* di Prometheus/Grafana, lalu buka *data source* log (`PostgreSQL Logs Bab 6`) di Grafana Explore dengan rentang waktu yang sama menggunakan filter `$__timeFilter(time)` dan nama container terkait untuk membaca event error atau aktivitas penyebabnya.

---

## 7. Kesimpulan

Praktikum Bab 7 berhasil membangun sistem *resource monitoring* dan *observability* terpadu menggunakan Prometheus (`v3.14.0`), Node Exporter (`v1.12.1`), cAdvisor (`v0.60.5`), dan Grafana (`13.1.4`) yang terintegrasi secara aman dengan penyimpanan log PostgreSQL Bab 6. Seluruh konfigurasi telah tervalidasi secara statis maupun melalui *unit test* `promtool` (`SUCCESS`). Pengujian beban membuktikan limit `0.50` core pada `load-generator` terukur akurat di Prometheus dan memicu alert `ContainerHighCPU`, sedangkan *negative test* penghentian `node-exporter` membuktikan transisi state `up = 0` dari *pending* ke `TargetDown` (`firing`) setelah durasi `for: 1m`. Integrasi lintas-stack melalui `connect-bab6.sh` dengan role *read-only* `grafana_reader` juga memungkinkan korelasi langsung antara lonjakan metrik resource dan detail log JSONB dalam satu antarmuka Grafana tanpa mengekspos port database ke host.

---

## 8. Daftar Pustaka

1. Prometheus Documentation — *Configuration*. https://prometheus.io/docs/prometheus/latest/configuration/configuration/
2. Prometheus Documentation — *Query Functions*. https://prometheus.io/docs/prometheus/latest/querying/functions/
3. Prometheus Documentation — *Recording Rules*. https://prometheus.io/docs/prometheus/latest/configuration/recording_rules/
4. Prometheus Documentation — *Alerting Rules & Unit Testing Rules*. https://prometheus.io/docs/prometheus/latest/configuration/alerting_rules/
5. Grafana Documentation — *Provisioning Data Sources and Dashboards*. https://grafana.com/docs/grafana/latest/administration/provisioning/
6. Prometheus — *Node Exporter Documentation*. https://github.com/prometheus/node_exporter
7. Google — *cAdvisor (Container Advisor)*. https://github.com/google/cadvisor
