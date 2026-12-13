# Ruang untuk Windows dan iPad

Ruang adalah modifikasi RustDesk untuk bekerja dengan satu atau dua jendela Windows di iPad. Windows mengubah ukuran jendela yang dipilih supaya aplikasinya menata ulang isi. Klien iPad dapat memusatkan tampilan pada area yang sama.

**Seluruh monitor masih dikirim lewat sesi RustDesk.** Jendela lain, notifikasi, dan layar PC bisa terlihat. Menutup atau menyembunyikan panel tidak memutus koneksi. Setiap orang yang diberi kontrol sesi tetap bisa berinteraksi dengan desktop. Pilih hanya perangkat milikmu, gunakan autentikasi RustDesk, dan tutup konten sensitif sebelum menghubungkan perangkat.

## Perbaikan di build 78

1. Pasang IPA 78 dengan signing pribadi. Di PC, buka **rustdesk.exe** dari hasil ekstraksi Windows 78 dalam mode biasa ketika ada akses langsung atau alternatif. Menyalin paket saja tidak memperbarui proses yang menerima sesi. Host 75 dan 76 tidak mengirim informasi fokus.
2. Saat desktop muncul, ketuk tombol keyboard di tepi untuk langsung mengetik. Tombol panah membuka pintasan dan bisa diseret. Tekan **⋯** untuk melihat apakah host mendukung deteksi kolom otomatis. Jika tertulis “Keyboard manual”, periksa proses Windows yang menerima sesi.
3. Ketuk satu kali kolom biasa di Windows. Saat Windows mengenali bidang yang dapat diedit, iPad meminta keyboard. Jika keyboard fisik terpasang, gunakan langsung. Kolom sandi, terminal, jendela administrator dan sebagian editor khusus tetap membutuhkan cara manual. Ruang tidak menebak dari bentuk kursor karena teks baca saja pun dapat menggunakan kursor teks.
4. Layar penuh memakai **Isi** sebagai batas zoom normal. Jika monitor lebih lebar daripada iPad, geser untuk mencapai tepi kiri dan kanan. Cubit melewati batas untuk membuka peta. **Pas** sengaja memperlihatkan semua isi dengan ruang kosong bila proporsi berbeda. Pilih **Isi** untuk kembali.

### Jalur yang berubah dan alasan pengujian

| Berkas | Perubahan dan risiko yang perlu diuji |
| --- | --- |
| `mobile/pages/remote_page.dart`, `mobile/pages/ruang_session.dart`, `mobile/widgets/ruang_keyboard_input.dart` | Klien teks iOS tetap terpasang dan meminta keyboard secara langsung. Uji penutupan lewat iPad, ketuk ulang, izin dicabut, keyboard fisik dan perpindahan fokus. Sesi selain iOS ke Windows tetap memakai jalur awal. |
| `mobile/widgets/ruang_edge.dart`, `mobile/widgets/ruang_link.dart` | Tombol satu ketukan dan status kemampuan PC. Jika kanal deteksi perangkat gagal, iPadOS menentukan metode input. Izin mengetik saja tidak memberi hak sisip draf. |
| `common/widgets/remote_input.dart`, `models/input_model.dart` | Pemicu pemeriksaan fokus juga harus menerima klik mouse dan trackpad yang benar-benar diteruskan. Uji drag, klik sekunder, klik ganda dan pembatalan. |
| `mobile/widgets/adaptive_display.dart`, `mobile/widgets/ruang_display_map.dart`, `mobile/widgets/ruang_navigation.dart`, `models/model.dart`, `models/tablet_viewport.dart` | Batas skala, tepi pan, ukuran keyboard dan pemilihan Pas atau Isi harus konsisten saat rotasi dan menyembunyikan kontrol. Penyesuaian lokal tidak memerlukan izin untuk mengubah resolusi PC. |
| `src/platform/windows/ruang_focus.rs`, `src/platform/windows/ruang_windows.rs` | Windows dapat memeriksa ulang fokus yang masih berpindah dan mengenali kolom pada dialog tanpa memberi token penataan. Uji perubahan jendela, izin, sandi, bidang hanya baca dan klik yang kedaluwarsa. |
| `.github/workflows/ruang-ios.yml` | Menjalankan uji geometri tambahan dan menandai paket 78. |

Jalur Dart pada tabel dihitung dari `flutter/lib/`. Uji otomatis terkait ada di `ruang_controls_test.dart`, `ruang_typing_test.dart`, `ruang_trackpad_test.dart`, `ruang_navigation_test.dart` dan `ruang_canvas78_test.dart`. Pengujian iPad fisik tetap terpisah dari build macOS.

## Build 77 di iPad dan Windows

Gunakan **Ruang 77 pada kedua perangkat** untuk keyboard otomatis, kartu aplikasi, sisip teks terverifikasi dan pengaturan jendela dari iPad. ZIP Windows berisi aplikasi portabel. Ekstrak dulu, lalu jalankan dari PC saat ada akses lokal. Pastikan sesi baru benar-benar ditangani proses 77. Layanan RustDesk lama yang masih menerima sesi tidak memperoleh fitur ini hanya dengan menyalin ZIP. Jangan hentikan satu-satunya koneksi jarak jauh untuk berpindah versi. IPA arm64 perlu ditandatangani sebelum dipasang.

1. Masuk ke PC, gunakan mode Mouse. Ketuk pegangan tepi untuk pintasan, tahan untuk keyboard manual, seret untuk memindahkannya. Ikon pin menjaga pintasan terbuka. Menu tiga titik memberi akses ke alat lain, toolbar lama dan pilihan enam favorit.
2. Ketuk satu kali di input. Setelah klik kiri selesai Windows memeriksa elemen aktif dengan UI Automation. Kolom yang terverifikasi dapat memunculkan keyboard iPad tanpa membuka toolbar. Keyboard fisik, klik ganda, kontrol sandi, terminal dan editor khusus bisa memerlukan cara manual. Posisi kolom atau kursor dipakai agar area ketik tetap terlihat. Kembali ke input meminta Windows mengaktifkan jendela sebelumnya dan mengecek ulang fokus. Ketuk ulang bila penanda sudah usang.
3. Ketuk dua jari untuk klik kanan. Geser dua jari untuk gulir, cubit untuk zoom. Momentum gulir dan perlambatan kursor dapat dinyalakan terpisah. Cubit melewati batas Pas, lepas untuk peta, cubit lagi untuk daftar jendela. Ketuk monitor untuk pindah. Intip memakai cuplikan sesi terakhir bila tersedia. Layar kedua belum menerima video simultan. Pilihan jeda cuplikan saat lambat membatasi pekerjaan iPad dan mempertahankan pengaturan kualitas video RustDesk.
4. Untuk menata satu atau dua jendela, aktifkan **Izinkan tata letak dari iPad** di panel Ruang Windows. Pulihkan tata letak lokal yang sudah aktif lebih dulu. Pada iPad pilih **Atur jendela** dan aplikasi di monitor yang sama. Geser pembagi, pilih tampil berdua atau perbesar salah satu. Ikuti rotasi bersifat opsional. Pulihkan sebelum mengganti kelompok. Satu kelompok aktif di PC, identitas jendela sementara, tanpa pemasangan driver.
5. Buka draf atau tempel dari iPad, periksa pratinjau lalu pilih Sisipkan. Host 77 memeriksa ulang kolom sebelum menyisipkan teks satu baris. Pada host lama periksa tujuan secara manual. Untuk beberapa baris, salin dan gunakan alur tempel manual. Tidak ada Enter otomatis. Jika koneksi terputus, sebagian teks bisa sudah masuk. Periksa sebelum mengirim lagi. Berkas dan potongan gambar dikirim atas tindakan pengguna dengan izin transfer tersendiri. Lampirkan sendiri hasilnya di aplikasi PC. Draf sementara hilang saat sesi diakhiri.

### Perubahan jalur lama dan pemeriksaan regresi

| Jalur | Alasan perubahan dan pemeriksaan |
| --- | --- |
| `Cargo.toml`, `libs/base/protos/message.proto`, `src/client/io_loop.rs`, `src/flutter.rs`, `src/ui_session_interface.rs` | Mengirim pesan Ruang opsional ke sesi kontrol terautentikasi tanpa mengubah ABI bridge. Periksa host lama, sesi berkas, pesan salah tujuan dan putus sambung. |
| `src/server/connection.rs`, `src/server/input_service.rs`, `src/platform/windows/ruang*.rs` | Menempatkan pemeriksaan fokus setelah klik, menerapkan izin hidup dan memulihkan jendela milik sesi. Uji pencabutan izin, perpindahan fokus, batas waktu, aplikasi ditutup dan kegagalan pemulihan. |
| `flutter/lib/desktop/widgets/ruang_workspace.dart`, `flutter/ios/Runner/AppDelegate.swift` | Persetujuan lokal penataan serta deteksi keyboard dan berbagi PNG. Uji DLL lama, keyboard eksternal, pembatalan berbagi dan penolakan izin. |
| `flutter/lib/common/widgets/remote_input.dart`, `flutter/lib/mobile/pages/remote_page.dart`, `flutter/lib/mobile/widgets/ruang_trackpad.dart` | Menghubungkan gestur dan tombol ke sesi, memblokir input saat memilih layar. Uji klik tunggal dan ganda, perangkat lain, gestur batal, mode lihat saja dan toolbar klasik. |
| `flutter/lib/models/model.dart`, `flutter/lib/models/tablet_viewport.dart` | Menandai gambar tujuan yang sudah digambar, menahan batas dan menggeser area input seperlunya. Uji dua layar berukuran sama, asal negatif, rotasi, pergantian cepat dan pemulihan koneksi. |
| `.github/workflows/ruang-ios.yml` | Menambahkan uji kontrol, material, navigasi, pengetikan, kualitas dan izin Windows sebelum mengemas IPA. |

Rincian pengujian fisik ada di [rencana Ruang 2](superpowers/plans/2026-12-13-ruang-2.md). Peta, status koneksi dan verifikasi bidang perlu diuji dengan PC dan iPad asli. Belum ada mode dua video live, layar virtual yang dikelola per sesi atau pendeteksian target kecil otomatis.

## Mulai cepat dengan build 76

Untuk gestur dan layar penuh, cukup perbarui **Ruang di iPad**. Sambungkan ke Windows seperti biasa. Gunakan mode **Mouse** agar satu jari menggerakkan kursor.

| Gerakan | Hasil |
| --- | --- |
| Ketuk satu jari, atau ketuk dua kali | Klik kiri, atau klik ganda untuk membuka berkas |
| Ketuk dengan dua jari bersamaan | Klik kanan |
| Geser dua jari naik atau turun | Gulir di bawah kursor. Tiga jari juga bisa |
| Geser dua jari ke samping | Geser tampilan lokal saat diperbesar |
| Cubit atau renggangkan dua jari | Perkecil atau perbesar tampilan |
| Ketuk ⌄ lalu ⌃ | Isi layar, lalu tampilkan kembali bar |

Saat bar ditutup, gambar memenuhi layar tanpa diregangkan. Sebagian tepi desktop yang lebih lebar bisa berada di luar layar. Gerakkan kursor ke tepi atau geser dua jari ke samping untuk melihatnya. Panah kecil di pojok melayang di atas gambar.

**Untuk mengikuti tata letak PC**, gunakan juga Ruang Windows 76 portabel pada satu monitor. Pilih **iPad 11″** atau **iPad 13″** di Windows dan tekan **Terapkan**. iPad mengikuti ukuran dan arah yang dipilih di PC saat tersambung dan setelah perubahan. Untuk menyesuaikan setelah memutar iPad, ketuk **↻** di panel Windows. **Pulihkan posisi** atau **Monitor** menghentikan penyesuaian otomatis. Pilihan tampilan manual di iPad tetap bisa digunakan.

Ruang hanya mengirim angka ukuran dan orientasi melalui informasi layar yang sudah ada. Fitur ini memerlukan proses Windows yang sama untuk panel dan sesi masuk. Jika sesi dilayani RustDesk versi lama, layanan Windows terpisah, atau beberapa monitor, cocokkan area secara manual lewat **Ruang → Area kerja Ruang** di iPad.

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

Saat tombol tersembunyi, ketuk dua jari atau tekan lama untuk klik kanan. Ketuk dua kali lalu geser dengan satu jari untuk menyeret. Glide hanya berlaku pada gerakan kursor satu jari. Mouse fisik, gerakan seret, dan gestur zoom memakai perilaku yang sudah ada.

## Memasang build pribadi

Workflow [Ruang iPad](../.github/workflows/ruang-ios.yml) membangun IPA arm64 tanpa sertifikat atau profil Apple. File tersebut belum siap dipasang langsung. Untuk perangkat pribadi gunakan signing dengan akun milikmu dan bundle identifier unik agar tidak bentrok dengan aplikasi resmi. Gunakan [panduan Xcode dari Apple](https://developer.apple.com/documentation/Xcode/running-your-app-on-simulated-or-physical-devices) dan [panduan Developer Mode](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device) jika diminta. Untuk Windows, [AltStore Classic](https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows) adalah opsi pihak ketiga untuk sideload pribadi yang memerlukan [pembaruan berkala](https://faq.altstore.io/altstore-classic/your-altstore). Jangan mengirim kredensial Apple ke repositori, log, atau chat.

## Batas dan pemeriksaan teknis

- Mode dua aplikasi memerlukan dua jendela biasa yang bisa diubah ukurannya di monitor yang sama. Minimum lebar aplikasi bisa membatasi slider. Coba satu aplikasi jika ukuran ditolak. Perubahan ukuran terjadi di PC asli.
- Tampilan di klien dan tata letak di host memakai geometri yang sama. Pemilihan aplikasi berlangsung di Windows. Satu aliran gambar tetap memuat seluruh monitor. Arah tampilan mengikuti pilihan di PC. Memutar iPad sendiri tidak mengubah jendela Windows.
- Sesudah menyiapkan SDK dan berkas bridge yang sesuai dengan build RustDesk, jalankan `flutter test --no-pub test/adaptive_display_test.dart test/ruang_keys_test.dart test/ruang_workspace_test.dart test/ruang_glide_test.dart test/ruang_mouse_controls_test.dart test/ruang_sync_test.dart test/ruang_trackpad_test.dart test/ruang_fullscreen_test.dart` dari direktori `flutter`. Uji unit Windows untuk tata letak berada di `src/platform/windows/ruang*.rs`.
- Uji manual yang disarankan mencakup fokus A/B, split horizontal dan vertikal, buka/tutup keyboard layar, putar perangkat, ubah ukuran jendela iPad, sembunyikan panel, gunakan tampilan biasa, lalu pulihkan posisi. Bandingkan dengan sesi tanpa Ruang aktif.

### Jalur lama yang perlu diuji ulang

| Berkas lama | Alasan perubahan dan cakupan |
| --- | --- |
| `src/platform/windows.rs` dan `src/platform/windows/ruang.rs` | Menyimpan profil setelah jendela berhasil ditata. Sesi Windows hanya bisa membaca profil aktif dari proses panel. Uji pemulihan, mode Monitor, dan kegagalan penataan. |
| `src/server/connection.rs` dan `src/server/display_service.rs` | Menambahkan angka opsional `ruang_layout` pada informasi layar awal dan pembaruan berikutnya untuk Windows Flutter. Uji klien lama, perubahan jumlah monitor, pemulihan dan layanan terpisah. |
| `flutter/lib/desktop/pages/desktop_tab_page.dart` | Menempatkan tombol Ruang di samping pengaturan jendela utama pada Windows yang mendukung sesi masuk. |
| `flutter/lib/desktop/widgets/ruang_workspace.dart` dan `flutter/windows/runner/ruang_dock.h` | Menawarkan pasangan editor dan browser, menyediakan kontrol rasio, perpindahan fokus, serta akses ke pengaturan tanpa memutus sesi. Kedua komponen memakai format pesan lokal yang sama dan harus dipasang dalam satu paket. |
| `flutter/windows/runner/flutter_window.h` dan `flutter_window.cpp` | Mengikat panel cepat ke siklus hidup mesin Flutter agar tetap bisa disentuh saat jendela utama diminimalkan. Popup hanya muncul ketika dua aplikasi dan panel dipilih. |
| `flutter/lib/mobile/pages/remote_page.dart` | Menghapus bar dari tata letak saat disembunyikan, mengukur ulang layar dan mengikuti profil PC setelah gambar pertama. Periksa pergantian orientasi, keyboard, kontrol mouse, Glide dan pintasan. |
| `flutter/lib/mobile/pages/home_page.dart` dan `connection_page.dart` | Memberi iOS layar koneksi dan akses pengaturan yang sesuai untuk iPad. Pencarian ID tetap memakai daftar dan alur koneksi yang sudah ada. |
| `flutter/lib/mobile/widgets/adaptive_display_options.dart` | Membuka pratinjau ukuran di iOS sebelum menerapkan pilihan yang sama melalui pengendali lama. |
| `flutter/lib/mobile/widgets/gesture_help.dart` | Mempertahankan panduan gestur untuk platform lain. Di iOS, panel kursor menggantikannya dan mempertahankan opsi mouse serta Glide. |
| `flutter/lib/mobile/widgets/ruang_pointer.dart` | Menjelaskan ketukan dan guliran baru hanya pada koneksi Windows dari iOS. |
| `flutter/lib/mobile/widgets/adaptive_display.dart` dan `flutter/lib/models/tablet_viewport.dart` | Memenuhi layar saat bar disembunyikan, lalu mengembalikan tampilan tanpa meminta resolusi fisik baru. Uji zoom, rotasi, keyboard dan posisi kursor di tepi. |
| `flutter/lib/models/input_model.dart` | Menghitung posisi mouse fisik tanpa mengurangi inset dua kali ketika gambar mencapai tepi layar. |
| `.github/workflows/ruang-ios.yml` | Menguji komponen baru dan mengemas ikon Ruang untuk membedakan build pribadi dari RustDesk di iPad. |
| `flutter/lib/common/widgets/remote_input.dart` | Mengaktifkan gestur dua jari hanya untuk iOS ke Windows. Uji klik ganda, Glide, seret, tombol virtual, cubit, gulir dan pembatalan. |
| `flutter/lib/mobile/widgets/floating_mouse.dart` dan `floating_mouse_widgets.dart` | Melepas tombol, membatalkan timer, dan membersihkan area penangkap sentuhan saat kontrol disembunyikan, termasuk saat jari masih menekan tombol. |
| `flutter/lib/models/model.dart` | Memperbarui profil Windows di iOS dan menjaga skala gambar serta koordinat input menggunakan transformasi yang sama. Membatasi pergeseran otomatis oleh mouse dan gestur satu jari saat area Ruang terpusat. Tanpa area aktif, perhitungan RustDesk lama tetap dipakai. |

Transport, format pesan, autentikasi dan izin koneksi RustDesk tetap menggunakan implementasi hulu. Lihat [lisensi proyek](../LICENCE) untuk ketentuan distribusi.
