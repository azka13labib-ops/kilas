# Kilas

Aplikasi Android perekam kilas balik audio (*instant audio replay* / *rolling buffer*) hemat baterai berbasis Flutter dan Kotlin native.

## Cara Kerja
- Menyimpan buffer audio mikrofon (PCM 16-bit mono) hanya di RAM lewat Android `ForegroundService` (`AudioRecord`).
- Tidak menulis ke penyimpanan internal dan tidak melakukan encoding selama mode siaga.
- Saat tombol simpan dipicu (dari dalam aplikasi atau tombol notifikasi), menyalin potongan detik terakhir dari ring buffer dan meng-encode ke `.m4a` (AAC-LC) di latar belakang menggunakan `MediaCodec` dan `MediaMuxer`.
- Mendukung pencadangan otomatis ke Discord Webhook khusus saat tersambung ke jaringan Wi-Fi (`WorkManager` unmetered).

## Struktur Utama
- `android/app/src/main/kotlin/id/sela/sela/audio/`: `PcmRingBuffer`, `AacClipEncoder`, `AudioCaptureService`, `SelaTileService` (Quick Settings Tile), dan `CaptureBridge`.
- `lib/`: UI Flutter 3 tab (`Rekam`, `Klip`, `Setelan`), SQLite lokal (`sqflite`) dengan import sidecar JSON atomik, pemutar klip (`just_audio`), auto-cleanup batas jumlah/MB, dan sync worker.

## Menjalankan & Build
```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```
Output APK release tersimpan di `build/app/outputs/flutter-apk/Kilas-v1.0.0.apk`.
