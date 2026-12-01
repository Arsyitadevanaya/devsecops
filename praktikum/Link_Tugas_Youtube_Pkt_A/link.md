# Demo Praktikum DevSecOps — Paket A
**Bab 6, Bab 7, & Studi Kasus PMB (Soal 1, 5, 13, 21)**

| Keterangan | Detail |
| :--- | :--- |
| **Nama** | Arsyita Devanaya Arianto |
| **NRP** | 3126640046 |
| **Kelas** | D4 LJ IT B |
| **Link Video YouTube** | [https://youtu.be/fSOj45yAlYU](https://youtu.be/fSOj45yAlYU) |

## Navigasi Timestamp Video

| Timestamp | Bagian | Soal |
| :--- | :--- | :--- |
| [00:15](https://youtu.be/fSOj45yAlYU?t=15) | Bab 6 — Centralized Logging | Soal 1 |
| [05:00](https://youtu.be/fSOj45yAlYU?t=300) | Bab 6 — Centralized Logging | Soal 5 |
| [07:09](https://youtu.be/fSOj45yAlYU?t=429) | Bab 7 — Resource Monitoring | Soal 13 |
| [09:43](https://youtu.be/fSOj45yAlYU?t=583) | Studi Kasus PMB | Soal 21 |

---

## 1. [00:15] Bab 6 | Soal 1

> **Soal:**  
> Jalankan `docker compose ps --all`, jelaskan perjalanan 1 baris log dari generator ke PostgreSQL.  
> **Lanjutan:** Apa yang terjadi jika `fluentd-address` diganti menjadi `fluent-bit:24224`?

### Jawaban

- **Status Container:**
  - `postgres-db`: `Up (healthy)`
  - `fluent-bit`: `Up` (port `24224` & `2020` terikat ke `127.0.0.1`)
  - `generator` (`auth`, `api`, `worker`): `Exited (0)` setelah selesai mengirim masing-masing 20 baris log.

- **Perjalanan 1 Baris Log:**
  1. **Aplikasi ke `stdout`:** Generator mencetak JSON ke `stdout` tiap 1 detik. Docker Engine menangkapnya melalui logging driver `fluentd` dan meneruskannya ke `127.0.0.1:24224`.
  2. **Fluent Bit:** Menerima log di port `24224` beserta metadata Docker (`container_id`, `container_name`, `source: stdout`, dan payload pada field `log`).
  3. **Buffering:** Log disimpan sementara di `/var/log/flb-storage` (`forward.0`) agar tidak hilang apabila database lambat atau mati.
  4. **PostgreSQL:** Tersimpan di tabel `logs.fluentbit` lengkap dengan `tag` (misalnya `docker.bab-6-generator-auth-1`), kolom `time`, serta payload JSON pada kolom `data`.

- **Jawaban Lanjutan:**  
  Docker Daemon langsung menolak dengan error *DNS lookup* sebelum container berjalan. Hal ini terjadi karena logging driver dijalankan oleh Docker Daemon di sisi **host**, bukan di dalam network Compose (`logging-net`), sehingga host tidak mengenali DNS internal `fluent-bit` dan alamat harus diarahkan ke `127.0.0.1:24224`.

---

## 2. [05:00] Bab 6 | Soal 5

> **Soal:**  
> Jalankan `./scripts/test-buffering.sh` dan tunjukkan `docker compose logs --tail 200 fluent-bit` saat PostgreSQL berhenti. Jelaskan buffer yang bekerja.  
> **Lanjutan:** Mengapa kriteria `PASS` bukan *"tidak ada pesan galat"*?

### Jawaban

- **Hasil Pengujian:**
  - Record awal berjumlah **60 baris**, kemudian `postgres-db` dihentikan selama **25 detik** saat generator berjalan.
  - Setelah database pulih: **`PASS`** — total record menjadi **120 baris** (bertambah 60 baris).
  - Log Fluent Bit mencatat: `flush chunk succeeded at retry 1` (`input=forward.0` ke `output=pgsql.0`).

- **Buffer yang Bekerja:**  
  Filesystem buffer Fluent Bit di `/var/log/flb-storage` (volume `flb-storage`, batas `256M`), dibantu buffer terbatas milik logging driver `fluentd` pada Docker (`fluentd-async: "true"`).

- **Jawaban Lanjutan:**  
  Pesan error koneksi dan *retry* justru **wajib muncul** saat database mati sebagai bukti bahwa Fluent Bit mendeteksi gangguan dan menahan log di dalam buffer. Jika log bersih tanpa error saat database berhenti, hal tersebut justru mencurigakan. Kriteria `PASS` yang benar adalah Fluent Bit tetap hidup, mekanisme *retry* berjalan, dan seluruh 60 log berhasil masuk ke PostgreSQL setelah database pulih.

---

## 3. [07:09] Bab 7 | Soal 13

> **Soal:**  
> Tunjukkan Targets atau `curl -fsS http://127.0.0.1:9090/api/v1/targets`, lalu jalankan `./scripts/verify-stack.sh`. Jelaskan arti `up = 1`.  
> **Lanjutan:** Kondisi apa yang membuat semua target `UP` tetapi pengguna tetap terdampak, dan apa metrik penunjuknya?

### Jawaban

- **Arti `up = 1`:**  
  `up` adalah metrik bawaan Prometheus yang dicatat setiap selesai melakukan *scrape*. Nilai `1` berarti endpoint `/metrics` pada target (`cadvisor`, `prometheus`, `node-exporter`) merespons sukses sebelum batas *timeout* (10 detik). Nilai ini hanya membuktikan konektivitas exporter, **bukan** jaminan bahwa sistem bebas masalah.

- **Jawaban Lanjutan:**  
  Saat terjadi saturasi CPU atau memori penuh (misalnya akibat lonjakan beban atau *infinite looping*), seluruh target masih dapat berstatus `up = 1` karena endpoint `/metrics` masih sempat merespons, namun aplikasi sebenarnya sudah lambat atau *hang* bagi pengguna.  
  **Metrik penunjuknya:**
  - `node_cpu_seconds_total`
  - `node_memory_MemAvailable_bytes`
  - `container_cpu_usage_seconds_total`

---

## 4. [09:43] Studi Kasus PMB | Soal 21

> **Soal:**  
> Pada mode `none`, kirim 1 pendaftaran. Catat `request_id`, tampilkan kronologi dari centralized log, dan buktikan status `VERIFIED` di DB transaksi.  
> **Lanjutan:** Jelaskan perbedaan *event time*, *collector time*, dan *DB insert time*, serta waktu mana yang dipakai untuk kronologi!

### Jawaban

- **Hasil Pengujian (Mode `none`):**
  - **`request_id`:** `REQ-e5793cde287e4cabb9c75cc659bbca5d`
  - **`app-db` (`registrations`):** `status = VERIFIED` (`attempt = 1`)
  - **Kronologi di `log-db` (`logs.fluentbit`):**

    | Waktu | Event | Keterangan |
    | :--- | :--- | :--- |
    | `00:50:59` | `registration_submitted` | Pendaftaran diterima |
    | `00:50:59` | `http_request` | Request HTTP tercatat |
    | `00:51:01` | `verification_started` | Proses verifikasi dimulai |
    | `00:51:02` | `verification_completed` | Selesai diverifikasi (`attempt = 1`) |

- **Jawaban Lanjutan:**
  - **Event time:** Waktu saat aplikasi membuat log (field `timestamp` di dalam payload JSON).
  - **Collector time:** Waktu saat Fluent Bit menerima log (kolom `time`).
  - **DB insert time:** Waktu saat baris log benar-benar masuk ke PostgreSQL (dapat tertunda apabila terjadi *buffering*/*retry*).
  - **Acuan kronologi insiden:** Gunakan **event time**, karena mencerminkan urutan kejadian sebenarnya di aplikasi tanpa terpengaruh jeda pengiriman atau *buffering*.
