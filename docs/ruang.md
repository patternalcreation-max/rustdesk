# Ruang untuk Windows dan iPad

Ruang adalah modifikasi RustDesk untuk bekerja dengan satu atau dua jendela Windows di iPad. Windows mengubah ukuran jendela yang dipilih supaya aplikasinya menata ulang isi. Klien iPad dapat memusatkan tampilan pada area yang sama.

**Seluruh monitor masih dikirim lewat sesi RustDesk.** Jendela lain, notifikasi, dan layar PC bisa terlihat. Menutup atau menyembunyikan panel tidak memutus koneksi. Setiap orang yang diberi kontrol sesi tetap bisa berinteraksi dengan desktop. Pilih hanya perangkat milikmu, gunakan autentikasi RustDesk, dan tutup konten sensitif sebelum menghubungkan perangkat.

## Coba dari Windows

1. Jalankan `rustdesk.exe` dari folder build Windows lengkap. Jangan pindahkan EXE sendirian. Jika versi RustDesk lain sudah terbuka, sesi lama bisa muncul kembali. Akhiri sesi itu secara normal saat aman untuk beralih. Fork ini masih memakai pengaturan RustDesk.
2. Buka editor dan browser di monitor yang sama. Pilih tombol **Ruang** di bar atas RustDesk. Tekan muat ulang jika jendela baru belum terdaftar.
3. Jika tepat satu editor dan satu browser dikenali, **Editor + browser** memilih keduanya. Periksa pilihan atau gunakan **Tukar A/B**. Kamu juga bisa memilih editor sebagai A dan browser sebagai B secara manual. Untuk satu aplikasi, biarkan pilihan kedua kosong. Untuk awal, coba **iPad 11″** atau **iPad 13″** sesuai perangkat, **Landscape**, **Kiri kanan**, lalu **56% / 44%**. Klik **Terapkan**.
4. Dari iPad, sambungkan ke PC menggunakan ID dan persetujuan atau autentikasi RustDesk seperti biasa. Gunakan layar tempat kedua aplikasi berada. Untuk uji pertama, [RustDesk resmi di App Store](https://apps.apple.com/id/app/rustdesk-remote-desktop/id1581225015?platform=ipad) bisa dipakai dengan zoom manual. Panel cepat ditampilkan di Windows. Menu Ruang dan baris shortcut khusus iPad tersedia di build fork.
5. Ketuk nama aplikasi di panel cepat untuk memperbesar jendelanya. Nama yang tidak dikenali menjadi **App A** atau **App B**. Dua jendela aplikasi yang sama dibedakan dengan awalan A dan B. Jika fokus keyboard belum ikut berpindah, ketuk jendela sebelum mengetik. **A+B** mengembalikan keduanya. Ketuk rasio untuk beralih antara **60:40**, **50:50**, dan **40:60**. **↻** memutar tata letak antara landscape dan portrait. Panah memindahkan panel ke atas atau bawah. **−** melipat panel menjadi tombol **Ruang**. Ketuk tombol itu untuk membuka panel kembali. **×** menyembunyikan panel. Untuk menampilkannya kembali, buka RustDesk dari taskbar lalu nyalakan **Panel cepat**.
6. Selesai bekerja, tekan **⚙** di panel atau buka kembali RustDesk dari taskbar dan pilih **Pulihkan posisi**, lalu akhiri sesi. Pemulihan memerlukan jendela yang masih ada dan merespons. Jika aplikasi dipaksa berhenti, periksa posisi jendela secara manual.

## Menu klien iPad

Di iPad, layar awal menempatkan koneksi baru di sebelah daftar perangkat jika jendela cukup lebar. Untuk membuka pengaturan, ketuk roda gigi. Dalam jendela sempit, gulir ke bawah untuk melihat perangkat.

Dalam sesi Windows, ketuk **Ruang** di bar bawah. Geser bagian tengah bar ke samping bila jendela sempit. Pratinjau menggambarkan ukuran dan posisi area monitor yang akan ditampilkan. Ubah ukuran dan orientasi untuk membandingkannya. Pilih **Terapkan** untuk menggunakan pilihanmu atau **Batal** untuk kembali. Tombol memerlukan gambar sesi yang sudah siap, izin input, dan satu monitor aktif.

| Pilihan Windows | Pilihan iPad | Hasil |
| --- | --- | --- |
| iPad 11″ atau 13″ | Area kerja Ruang / Ruang workspace | Pilih ukuran yang sama. Resolusi fisik tetap. Orientasi otomatis mengikuti ukuran area iPad. Saat memutar iPad, sentuh ↻ di panel Windows untuk mencocokkan jendelanya. |
| Monitor | Resolusi adaptif / Adaptive resolution | Windows mengikuti area monitor. Saat ukuran aplikasi iPad berubah, klien meminta resolusi yang didukung monitor. 125% membuat sasaran teks lebih besar, 80% memberi ruang kerja lebih luas. |
| Apa saja | Tampilan biasa / Standard view | Kembali ke skala bawaan RustDesk. |

Resolusi adaptif bersifat opsional dan dapat memengaruhi pengguna di PC. Pilihan ini memerlukan daftar mode layar atau layar virtual RustDesk IDD yang sudah tersedia. Monitor fisik yang tidak mendukung orientasi tertentu akan tetap memakai mode saat ini. Sebelum memutus koneksi, pilih **Tampilan biasa** lalu tunggu resolusi pulih. Pemulihan otomatis hanya dicoba saat monitor masih sama dan resolusi terakhir masih aktif. RustDesk dapat mengingat pilihan resolusi setelah sesi terputus.

Ketuk **Kode / Code** atau ikon **<>** untuk melihat delapan pintasan. Panah kiri mengembalikan kontrol sesi. Tinggi tampilan desktop tetap sama saat berpindah. Di editor seperti VS Code, gunakan **Ctrl+Shift+P** untuk palet perintah, **Ctrl+P** untuk mencari file, **Ctrl+S** untuk menyimpan, dan **Ctrl+F** untuk mencari teks. Tersedia juga **Ctrl+Z**, **Ctrl+Y**, **Alt+Tab**, dan **Esc**. Perintah mengikuti aplikasi yang aktif. Baris ini memerlukan izin keyboard dan dinonaktifkan saat mode tukar tombol aktif. Sembunyikan toolbar untuk menambah ruang.

### Kursor dan tombol mouse di iPad

Dalam sesi Windows, ketuk **Mouse** atau **Sentuh** pada bar bawah, lalu pilih **Mouse**. **Glide** aktif secara default pada awal sesi. Geser cepat dengan satu jari dan angkat untuk meluncurkan kursor. Ketuk lagi untuk menghentikannya. Geser pelan atau berhenti sebentar sebelum mengangkat jari untuk memilih posisi dengan presisi. Matikan **Glide** di menu yang sama untuk menghentikan kursor saat jari terangkat.

Ketuk **⌄** untuk menyembunyikan bar bawah beserta tombol klik, roda gulir, dan joystick. Tombol **⌃** membuka bar dan menampilkan kembali kontrol yang sebelumnya diaktifkan. Saat bar ditutup, mode mouse relatif dinonaktifkan agar kursor biasa terlihat. Opsi **Mouse virtual / Virtual mouse** tetap mengikuti pilihanmu.

Saat tombol tersembunyi, tap satu jari untuk klik kiri, tekan lama untuk klik kanan, atau ketuk dua kali lalu geser untuk menyeret. Glide hanya berlaku pada gerakan kursor satu jari. Mouse fisik, gerakan seret, dan gestur zoom memakai perilaku yang sudah ada.

## Memasang build pribadi

Workflow [Ruang iPad](../.github/workflows/ruang-ios.yml) membangun IPA arm64 tanpa sertifikat atau profil Apple. File tersebut belum siap dipasang langsung. Untuk perangkat pribadi gunakan signing dengan akun milikmu dan bundle identifier unik agar tidak bentrok dengan aplikasi resmi. Gunakan [panduan Xcode dari Apple](https://developer.apple.com/documentation/Xcode/running-your-app-on-simulated-or-physical-devices) dan [panduan Developer Mode](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device) jika diminta. Untuk Windows, [AltStore Classic](https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows) adalah opsi pihak ketiga untuk sideload pribadi yang memerlukan [pembaruan berkala](https://faq.altstore.io/altstore-classic/your-altstore). Jangan mengirim kredensial Apple ke repositori, log, atau chat.

## Batas dan pemeriksaan teknis

- Mode dua aplikasi memerlukan dua jendela biasa yang bisa diubah ukurannya di monitor yang sama. Minimum lebar aplikasi bisa membatasi slider. Coba satu aplikasi jika ukuran ditolak. Perubahan ukuran terjadi di PC asli.
- Tampilan di klien dan tata letak di host memakai geometri yang sama. Pemilihan aplikasi berlangsung di Windows. Belum ada stream terpisah untuk setiap aplikasi atau sinkronisasi orientasi otomatis antarperangkat.
- Sesudah menyiapkan SDK dan berkas bridge yang sesuai dengan build RustDesk, jalankan `flutter test --no-pub test/adaptive_display_test.dart test/ruang_keys_test.dart test/ruang_workspace_test.dart test/ruang_glide_test.dart test/ruang_mouse_controls_test.dart` dari direktori `flutter`. Uji unit Windows untuk tata letak berada di `src/platform/windows/ruang*.rs`.
- Uji manual yang disarankan mencakup fokus A/B, split horizontal dan vertikal, buka/tutup keyboard layar, putar perangkat, ubah ukuran jendela iPad, sembunyikan panel, gunakan tampilan biasa, lalu pulihkan posisi. Bandingkan dengan sesi tanpa Ruang aktif.

### Jalur lama yang perlu diuji ulang

| Berkas lama | Alasan perubahan dan cakupan |
| --- | --- |
| `src/platform/windows.rs` | Memuat modul tata letak lokal khusus Windows agar Flutter bisa memilih dan mengembalikan posisi jendela. |
| `flutter/lib/desktop/pages/desktop_tab_page.dart` | Menempatkan tombol Ruang di samping pengaturan jendela utama pada Windows yang mendukung sesi masuk. |
| `flutter/lib/desktop/widgets/ruang_workspace.dart` dan `flutter/windows/runner/ruang_dock.h` | Menawarkan pasangan editor dan browser, menyediakan kontrol rasio, perpindahan fokus, serta akses ke pengaturan tanpa memutus sesi. Kedua komponen memakai format pesan lokal yang sama dan harus dipasang dalam satu paket. |
| `flutter/windows/runner/flutter_window.h` dan `flutter_window.cpp` | Mengikat panel cepat ke siklus hidup mesin Flutter agar tetap bisa disentuh saat jendela utama diminimalkan. Popup hanya muncul ketika dua aplikasi dan panel dipilih. |
| `flutter/lib/mobile/pages/remote_page.dart` | Mengukur area setelah safe area dan toolbar, membuka kontrol Ruang, mengikat kontrol mouse ke visibilitas bar di iPad, menghentikan Glide saat sesi nonaktif, serta mengirim shortcut melalui API sesi yang ada. |
| `flutter/lib/mobile/pages/home_page.dart` dan `connection_page.dart` | Memberi iOS layar koneksi dan akses pengaturan yang sesuai untuk iPad. Pencarian ID tetap memakai daftar dan alur koneksi yang sudah ada. |
| `flutter/lib/mobile/widgets/adaptive_display_options.dart` | Membuka pratinjau ukuran di iOS sebelum menerapkan pilihan yang sama melalui pengendali lama. |
| `flutter/lib/mobile/widgets/gesture_help.dart` | Mempertahankan panduan gestur lama. Di iOS, panel kursor menggantikannya dan mempertahankan opsi mouse serta Glide. |
| `.github/workflows/ruang-ios.yml` | Menguji komponen baru dan mengemas ikon Ruang untuk membedakan build pribadi dari RustDesk di iPad. |
| `flutter/lib/common/widgets/remote_input.dart` | Memberi tahu Glide saat gerakan lolos pemeriksaan gestur satu jari dan area yang memblokir input. Pemanggil lain tidak memasang callback. |
| `flutter/lib/mobile/widgets/floating_mouse.dart` dan `floating_mouse_widgets.dart` | Melepas tombol, membatalkan timer, dan membersihkan area penangkap sentuhan saat kontrol disembunyikan, termasuk saat jari masih menekan tombol. |
| `flutter/lib/models/model.dart` | Menjaga skala gambar dan koordinat input menggunakan transformasi yang sama. Membatasi pergeseran otomatis oleh mouse dan gestur satu jari saat area Ruang terpusat. Tanpa area aktif, perhitungan RustDesk lama tetap dipakai. |

Transport, protokol, autentikasi, serta izin koneksi RustDesk tetap menggunakan implementasi hulu. Lihat [lisensi proyek](../LICENCE) untuk ketentuan distribusi.
