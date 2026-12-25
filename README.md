# Vitro — Sıfır Casus Yazılım, WHOOP Tasarımlı Yerel iOS Uygulaması

VITRO ekransız akıllı bilekliğin (`G Band` / Veepoo BLE `F0080001` protokolü) için sıfırdan geliştirilmiş, **üçüncü taraf SDK içermeyen**, **internete hiç bağlanmayan**, **WHOOP 4.0/5.0 koyu arayüzüne sahip** yerel SwiftUI + CoreBluetooth iOS uygulamasıdır.

> **Neden?** Resmi Veepoo/G Band SDK'sı `0xA1` el sıkışması sırasında cihaz MAC adresini `vphband.com` sunucularına gönderir. **Vitro** uygulamasında hiçbir ağ çağrısı (`URLSession`, analitik, reklam, hesap) yoktur; tüm sağlık verileriniz yalnızca telefonunuzda JSON olarak saklanır.

---

## Proje Yapısı

- `docs/BLE_PROTOCOL.md` — Doğrulanmış temiz-oda VITRO (Veepoo) BLE komut/yanıt protokolü
- `tools/vitro_probe.ps1` — Windows'tan doğrudan Bluetooth LE ile bilekliği test etme aracı (ek kurulum gerektirmez)
- `project.yml` — XcodeGen proje tanımı (iOS 16+, Swift 5.9, sıfır harici kütüphane)
- `VitroApp/Sources/` — SwiftUI WHOOP arayüzü, `CoreBluetooth` yöneticisi, `WhoopMetricsEngine`, yerel depolama
- `VitroTests/` — Protokol ve WHOOP skor algoritmaları için XCTest birim testleri
- `.github/workflows/build-ios.yml` — Mac olmadan bulutta test + `.ipa` derleme hattı

---

## 1. Windows'ta Canlı BLE Testi (İsteğe Bağlı)

iPhone'da **G Band** ve **nRF Connect** uygulamasından **Disconnect** yapın, ardından PowerShell'de çalıştırın:

```powershell
# Temel bilgiler (el sıkışma, pil, saat, adım, ayarlar)
powershell -ExecutionPolicy Bypass -File tools\vitro_probe.ps1

# 20 saniye canlı nabız akışı
powershell -ExecutionPolicy Bypass -File tools\vitro_probe.ps1 -Mode live-hr -Seconds 20

# 20 saniye canlı SpO2 ölçümü
powershell -ExecutionPolicy Bypass -File tools\vitro_probe.ps1 -Mode live-spo2 -Seconds 20

# Bilekliği titret (Find Band)
powershell -ExecutionPolicy Bypass -File tools\vitro_probe.ps1 -Mode vibrate

# Uyku ve günlük 5 dakikalık veri okuma
powershell -ExecutionPolicy Bypass -File tools\vitro_probe.ps1 -Mode sync
```

---

## 2. Mac Olmadan iPhone'a Kurulum (GitHub Actions + SideStore / Sideloadly)

1. Bu klasörü GitHub'da **yeni bir repoya** (private olabilir) yükleyin.
2. GitHub'da **Actions** sekmesine girin → **"Build Vitro iOS IPA"** iş akışı otomatik çalışacaktır (elle başlatmak için *Run workflow*).
3. İş akışı:
   - XcodeGen ile `Vitro.xcodeproj` oluşturur,
   - iOS Simülatöründe `VitroTests` birim testlerini çalıştırır,
   - İmzasız `Vitro.ipa` dosyasını üretir.
4. İşlem bitince **Artifacts → `Vitro-unsigned-ipa`** bağlantısından `Vitro.ipa` dosyasını indirin ve ZIP'ten çıkarın.
5. **iPhone'a kurmak için:**
   - **Sideloadly (Windows'tan en hızlısı):** iPhone'u kablo ile bağlayın, `Vitro.ipa` dosyasını sürükleyip ücretsiz Apple ID'nizle kurun.
   - **SideStore (bilgisayarsız yenileme):** `Vitro.ipa` dosyasını SideStore ile yükleyin; ücretsiz Apple ID 7 günlük sertifikayı Wi-Fi üzerinden bilgisayarsız yeniler.
6. iPhone'da **Ayarlar → Genel → VPN ve Aygıt Yönetimi** altından kendi Apple ID profilinize **Güven** deyin.

---

## 3. İlk Kullanım

- Uygulama ilk açıldığında WHOOP tasarımını hemen görebilmeniz için **14 günlük önizleme (DEMO) verisi** ile açılır.
- **BAND** sekmesine (veya sağ üstteki **DEMO** hapına) dokunup **SCAN FOR VITRO** deyin.
- G Band / nRF Connect bağlantısını kestiğinizde **`VITRO`** listede görünür. Dokunup bağlandığınızda demo verisi otomatik kapanır ve bilekliğinizin gerçek verileri yerel olarak senkronize edilir.
- Alt kısımdaki **BLE Packet Inspector** ile gönderilen/alınan her ham hex paketini canlı görebilirsiniz.
