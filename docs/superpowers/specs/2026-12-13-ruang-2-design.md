# Ruang 2.0 · Menulis, berpindah layar, kembali ke prompt

**Rancangan produk · 13 Desember 2026 · Belum diimplementasikan**

[Daftar pekerjaan dan uji per fitur](../plans/2026-12-13-ruang-2.md) · [Panduan versi 76](../../ruang.md)

## Janji yang harus terasa di iPad

Dari posisi layar penuh, ketuk kolom pada PC dan langsung menulis. Kalau perlu melihat hasil di layar lain, cubit, pilih, lalu kembali ke titik kerja tanpa menata ulang zoom. Sepanjang alur, aplikasi harus jelas menunjukkan ke mana ketikan berikutnya akan masuk.

**Satu perjalanan utama.** Di iPad Pro 11″, buka Ruang ke Windows dan klik prompt Codex di bagian bawah layar. Ketik dua baris, simpan sebagai draf lokal jika memakai editor draf, lalu buka pratinjau di monitor tegak. Ambil potongan hasil, kembali ke jendela asal, periksa tujuan dan sisipkan atas perintah pengguna. Ulangi dengan Claude, Gemini dan sebuah form biasa. Akhiri sesi dan pastikan tidak ada jendela tertinggal di layar sementara.

## Keputusan desain yang diusulkan

1. **Layar penuh menjadi tampilan awal** setelah gambar pertama. Satu pegangan kecil di sisi kanan dapat dipindah dan meredup. Ketuk untuk pintasan, tahan untuk keyboard manual. Tidak ada area layar yang dicadangkan. Kontrol lengkap, putus sesi dan kembali ke tampilan 76 tetap mudah ditemukan.
2. **Opsi C untuk navigasi.** Cubit sampai gambar pas, lanjut sedikit untuk peta monitor, angkat jari. Cubit lagi di peta untuk daftar jendela. Satu rangkaian sentuhan maksimal berpindah satu tingkat. Tersedia tombol Monitor dan Aplikasi bagi pengguna yang tidak memakai gestur.
3. **Pilihan aplikasi berlaku untuk jendela Windows.** Jika tiga agen ada dalam satu jendela Chrome, tampilkan satu kartu Chrome. Beri petunjuk untuk membuka agen di jendela terpisah jika ingin kartu terpisah. Jangan menjanjikan deteksi tab atau status pekerjaan agen.
4. **Versi awal memakai satu siaran aktif.** Peta menampilkan diagram layar dan, bila tersedia, gambar terakhir dengan usia yang terlihat. Dua gambar bergerak serentak, monitor virtual, serta bantuan membidik merupakan eksperimen tersendiri. Tidak perlu menunggu eksperimen untuk memakai keyboard, dock dan peta.
5. **Ketik langsung sebagai standar.** Editor prompt lokal bersifat opsional. Menyalin, menyisipkan, menekan Enter dan mengirim prompt adalah tindakan berbeda. Ruang tidak menekan Enter otomatis saat menyisipkan.
6. **Saat ragu, tetap berikan kendali.** Jika deteksi teks gagal, tahan pegangan. Jika izin tidak ada, sembunyikan atau nonaktifkan kemampuan terkait beserta alasannya. Pengaturan manual mengalahkan penyesuaian otomatis.

Keputusan 1 dan 2 merupakan usulan awal yang dapat diubah setelah uji kenyamanan. Konfigurasi Mac, pemasangan driver, pengiriman data, build dan publikasi tidak termasuk tahap perencanaan.

## Kondisi saat ini

Titik acuan adalah fork [Ruang 76, 6f1224d60](https://github.com/patternalcreation-max/rustdesk/tree/6f1224d60ba2b627bba5b1dda5c5db43fd682e59). Mode Mouse mendukung klik dua jari, gulir, Glide dan layar penuh setelah bar ditutup. Keyboard dibuka manual. Menu Tampilan dapat memilih satu monitor. Untuk memulihkan kanvas sekarang gunakan **Lainnya → Reset canvas**.

| Bagian | Batas di versi 76 | Implikasi desain |
| --- | --- | --- |
| Keyboard | Ada jalur membuka keyboard dan bantuan tombol. Gambar kursor tidak membuktikan teks bisa diedit. | Periksa fokus sesudah klik Windows. Hindari dua bar atau dua penerima tombol. |
| Zoom | Skala minimum bisa turun ke sekitar ⅔ ukuran pas, sedangkan pan dapat melewati batas. | Pisahkan gerak di dalam layar dari permintaan membuka peta. |
| Monitor | iOS memakai satu gambar. Posisi semua layar bisa diketahui. | Peta dapat dibuat terlebih dahulu. Dua siaran perlu jalur video berbeda. |
| Profil 11″ / 13″ | Sinkronisasi otomatis versi 76 dibatasi satu monitor dan proses host yang sesuai. Windows di sini punya dua monitor. | Profil baru harus menyebut layar sasaran dan menghormati pilihan manual per layar. |
| Jendela | Panel Windows dapat menata satu atau dua jendela lokal. | Kartu dari iPad perlu daftar terbatas per sesi serta konfirmasi aktivasi Windows. |
| Tempel dan berkas | Pengiriman teks saat ini tidak memberikan bukti aplikasi tujuan menerimanya. Halaman berkas memakai sesi global. | Status jujur, tanpa kirim ulang otomatis. Pisahkan transfer dari sesi kendali. |

## Kontrak gestur dan ruang layar

| Aksi | Di mana | Hasil dan cara batal |
| --- | --- | --- |
| Ketuk, ketuk dua kali, seret setelah ketukan kedua | Desktop | Klik kiri, buka berkas, seret. Tahan lama tetap klik kanan. Glide berhenti begitu disentuh. |
| Ketuk dua jari serentak | Desktop | Satu klik kanan. Dua ketukan berurutan satu jari tetap klik ganda. |
| Dua jari vertikal | Desktop | Gulir Windows. Tiga jari lama tetap dapat menggulir. Pembatalan tidak menghasilkan klik. |
| Dua jari horizontal | Gambar diperbesar | Geser sampai batas gambar. Saat sudah di batas, tarikan baru ke arah layar tetangga menawarkan perpindahan. Lepas sebelum ambang membatalkan. |
| Cubit biasa | Desktop | Zoom mengacu ke titik tengah jari. Skala pas menampilkan monitor utuh, skala isi memenuhi iPad. Area sisa simetris saat rasio berbeda, tanpa ruang kosong yang bisa diseret tanpa batas. |
| Cubit melewati pas | Desktop → Monitor | Lepas setelah pratinjau peta tampak untuk masuk. Jika dilepas lebih awal kembali ke pas. Peta hanya menangkap input lokal. |
| Cubit berikutnya | Monitor → Aplikasi | Daftar jendela yang diizinkan. Bila host lama, tetap di peta dan tawarkan Alt+Tab bila izin tersedia. |
| Ketuk kartu, bentangkan atau Kembali | Peta atau aplikasi | Ketuk memilih. Bentangkan pada pilihan untuk fokus. Kembali mundur satu tingkat. Tidak ada klik tembus. |
| Ketuk atau tahan pegangan | Semua ukuran | Ketuk menampilkan pintasan tanpa menggeser desktop. Tahan membuka keyboard manual. Seret memindahkan pegangan, bukan kursor PC. |

**Prioritas sentuhan.** Dialog izin dan antarmuka lokal menang lebih dahulu, kemudian seret yang sudah dimulai, lalu gestur desktop. Cubit dan gulir tidak berganti peran di tengah gerakan. Saat konten keyboard sedang disusun, pindah fokus menunggu pengguna menyelesaikan atau membatalkan komposisi. Area lokal seperti peta, toolbar dan pratinjau menolak input ke host. Setelah navigasi dibatalkan, tunggu seluruh jari terangkat sebelum menerima klik berikutnya.

## Tata letak PC yang perlu direproduksi

| Layar | Posisi kiri atas Windows | Ukuran piksel | Contoh uji |
| --- | --- | --- | --- |
| Utama mendatar | (0, 0) | 2560 × 1440 | Pusat (1280, 720) |
| Kiri tegak | (−1440, −1121) | 1440 × 2560 | Pusat (−720, 159) |

Kotak keseluruhan 4000 × 2561. Susunan layar menyerupai huruf L. Ruang kanan atas memang tidak memiliki piksel Windows. Titik (100, −500) dan (−1, 1439) harus ditolak. Posisi (0, 0) adalah layar utama. Gunakan batas kanan dan bawah eksklusif. Susunan di atas adalah contoh uji dan dapat berubah. Aplikasi harus membaca ulang posisi, ukuran, orientasi dan skala dari sesi.

Peta memakai satu faktor skala dan translasi yang sama untuk kedua layar. Jangan menggeser layar kedua sejajar atas hanya agar rapi. Pada peta, koordinat hanya untuk memilih monitor. Pada desktop aktif, hitung koordinat terhadap gambar yang ditampilkan dan tambahkan asal layar tepat sekali melalui jalur input yang sudah diuji. Saat skala tampilan Windows berbeda, samakan satuan sebelum menghitung. Jangan memakai nomor urut layar sebagai identitas permanen.

## Tiga pilihan arsitektur

| Pilihan | Nilai | Batas dan keputusan |
| --- | --- | --- |
| Hanya memperbarui klien iPad | Mempercepat dock, penanganan zoom, peta dan keyboard manual | Dukungan host 76 tetap ada. Kursor I tidak cukup untuk membuka keyboard dengan andal. |
| **Klien + host Windows yang saling mengenali** | Mendeteksi fokus, memilih jendela, menyesuaikan profil, tanpa selalu menyiarkan dua layar | **Rekomendasi utama.** Hanya kemampuan yang diiklankan dan diizinkan oleh sesi yang boleh dipakai. |
| Dua siaran atau layar virtual | Dua layar hidup sekaligus atau ruang kerja dengan rasio iPad | Eksperimen terpisah dengan batas performa, pengembalian posisi dan opsi kembali ke satu layar. |

## Batas komunikasi dan data

- Pakai koneksi RustDesk yang sudah mendapat izin. Tidak membuka port, server baru atau login otomatis. Host lama tetap bisa dipakai melalui aksi manual. Tidak ada kontrol jendela saat hanya lihat. Izin teks, clipboard, gambar dan transfer diperiksa kembali sesuai tindakan.
- Permintaan fokus mengikuti klik kiri dari iPad yang sama sesudah Windows memproses klik. Jawaban berisi status dapat diedit, tidak dapat diedit, dilindungi atau tidak pasti, beserta batas kursor teks jika tersedia. Tidak membaca isi field. Jangan menampilkan draf, riwayat atau pratinjau teks pada kolom terlindungi.
- Jawaban lama, frame dari sesi lama, target yang berubah, izin dicabut dan batas waktu harus membatalkan aksi. Jangan menahan teks, klik atau shortcut untuk kemudian dikirim ulang saat tersambung.
- Daftar jendela hanya tersedia untuk sesi yang diizinkan. Gunakan ID sementara dan label aplikasi minimal. Jangan mengirim judul dokumen, URL, nama berkas, isi clipboard atau gambar latar sebagai metadata daftar.
- Foto layar dan draf hanya dibuat atas tindakan pengguna. Simpan draf dalam memori terpisah per PC selama aplikasi hidup, termasuk putus jaringan singkat. Hapus saat pengguna mengakhiri sesi atau memilih hapus. Tidak ada janji bertahan setelah aplikasi dihentikan. Isi draf dan gambar tidak masuk log.
- MacBook hanya diperlukan saat pengembangan dan pengujian iPad. Sesi produksi berjalan antara iPad dan PC. Tidak ada persyaratan Mac terus menyala untuk menggunakan aplikasi yang sudah terpasang.

## Definisi tuntas

Satu fitur dianggap siap setelah alur pengguna berakhir pada perubahan yang bisa diamati, kondisi gagal bisa dipulihkan, hak akses dihormati dan perilaku versi 76 yang relevan tetap lulus. Catat hasil terpisah untuk Windows uji, perangkat iPad fisik, versi host lama dan jaringan terputus. Status **dirancang** tidak boleh dipromosikan menjadi **lulus** hanya karena sebuah tombol, mock atau build berhasil.

Lihat [rencana teknis dan matriks pembuktian](../plans/2026-12-13-ruang-2.md) untuk urutan, fitur opsional dan bukti rilis.

## Rujukan keputusan

- [Microsoft UI Automation · elemen dengan fokus](https://learn.microsoft.com/en-us/windows/win32/api/uiautomationclient/nf-uiautomationclient-iuiautomation-getfocusedelement), [status edit dan sandi](https://learn.microsoft.com/en-us/windows/win32/winauto/uiauto-supporteditcontroltype), [posisi kursor teks](https://learn.microsoft.com/en-us/windows/win32/api/uiautomationclient/nf-uiautomationclient-iuiautomationtextpattern2-getcaretrange).
- [Apple · posisi keyboard](https://developer.apple.com/documentation/uikit/adjusting-your-layout-with-keyboard-layout-guide) dan [pemasangan iPad dengan Xcode](https://developer.apple.com/documentation/xcode/pairing-your-devices-with-your-mac).
- [Screens · toolbar melayang](https://help.edovia.com/en/screens-5/features/ios-toolbar) dan [Jump Desktop · layar virtual](https://docs.jumpdesktop.com/viewer/virtual-displays/mobile/) sebagai referensi interaksi.
