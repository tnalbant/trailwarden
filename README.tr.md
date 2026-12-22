<!-- SPDX-License-Identifier: Apache-2.0 -->

# Trailwarden

[![CI](https://github.com/tnalbant/trailwarden/actions/workflows/ci.yml/badge.svg)](https://github.com/tnalbant/trailwarden/actions/workflows/ci.yml) [![Release](https://img.shields.io/github/v/release/tnalbant/trailwarden)](https://github.com/tnalbant/trailwarden/releases/latest) ![macOS 14+](https://img.shields.io/badge/macOS-14%2B-blue) [![License: Apache-2.0](https://img.shields.io/badge/license-Apache--2.0-green)](LICENSE)

[English](README.md) · **Türkçe** · [Deutsch](README.de.md) · [Español](README.es.md) · [Italiano](README.it.md) · [Français](README.fr.md)

**Ajanlar geçmişini silebilir. Trailwarden saklar.**

**Kodlama ajanların için denetim kaydı.** Claude Code, Codex, Gemini CLI,
opencode, Cursor, GitHub Copilot ve Hermes Agent yaptıkları her şeyi zaten Mac'inde
bir yere yazıyor. Trailwarden bu transkriptleri okur, bir ajan riskli bir şey
çalıştırdığı anda sana haber verir, hangi ajanın hangi dosyaya dokunduğunu gösterir
ve bir aylık ajan işini tek sayfalık, okunabilir bir özete çevirir. İstersen bu
özeti maskelenmiş halde başkasına verebilirsin.

Ajanlarına dair hiçbir şey makineden çıkmaz: hesap yok, sunucu yok, telemetri yok. İnternete yalnızca üç şey için, üçünde de sen istersen çıkar ve yalnızca okur: güncelleme denetimi, herkese açık fiyat listesi ve bir servis için API anahtarı kaydettiysen oradaki kalan hakkın. Üçü de [Gizlilik](#gizlilik) bölümünde yazılı.

```bash
brew trust tnalbant/trailwarden    # once: Homebrew asks before a third-party tap
brew tap tnalbant/trailwarden      # once
brew install --cask trailwarden    # menü çubuğu uygulaması
brew install trailwarden-cli       # CLI + MCP sunucusu
```

[Sürümlerden DMG](https://github.com/tnalbant/trailwarden/releases/latest) · [tüm kurulum yöntemleri](docs/INSTALL.tr.md) · [farkı ne](#farkı-ne)

Ne yaptığına 101 saniyelik bakış:

https://github.com/user-attachments/assets/97c78d3a-de5b-4424-b828-09b1351423e5

> Durum: **v1.5.0** — bir ajanın kendi başına kurup açtığı programı ve kimse bakmazken işe devam ettiğini görür; uyarılar sade dille, altı türde, bir asistana sormak için kopyalanabilir; her mesajda arama ve ⌘K, turlar, korumaların denetimi, grafikli İçgörüler, kota ve maliyet, 36 kural.
> Arayüz İngilizce (ABD), Türkçe, Almanca, İspanyolca, İtalyanca ve Fransızca.

![İçgörüler](docs/screenshots/report-light.tr.png)

## Neden

Gece boyunca 400 komut çalıştıran bir ajan geride üç şey bırakır: ham `.jsonl`
dosyaları, uzun bir sohbet ve belirsiz bir tedirginlik. Trailwarden bu tedirginliğin
ardındaki soruları yanıtlar:

| Soru | Nerede |
|---|---|
| Bir ajan az önce benim durduracağım bir şey mi yaptı? | **Canlı bekçi** — birkaç saniye içinde bildirim |
| Bu dosyayı hangi ajan, ne zaman değiştirdi? | `trailwarden who <dosya>` · ayrıntı paneli · MCP |
| Ajanlarım bu ay ne yaptı? | **İçgörüler** |
| Bir ajan riskli bir şey yaptığında CI başarısız olabilir mi? | `trailwarden scan --fail-on critical` |
| Tam olarak ne çalıştı, o oturumu nasıl sürdürürüm? | **Oturumlar** + sürdürme komutu |


## Ne yapar

- **Canlı bekçi** — Bir ajan transkriptine satır eklediği anda FSEvents bunu
  Trailwarden'a bildirir. Yeni satırlar ayrıştırılır, kurallar çalışır ve kritik
  bir bulgu macOS bildirimine dönüşür. Bildirime tıklayınca Oturumlar o
  olayda açılır. Yoklama yok, arka plan servisi yok, hiçbir yere bir şey
  gönderilmez. Aynı akış terminalde de var: `trailwarden watch`.
- **38 risk kuralı** — yıkıcı silmeler, `curl … | sh`, gizli bilgi ve anahtarlık
  okumaları, komuta yapıştırılmış API anahtarları, `--dangerously-skip-permissions`,
  `git commit --no-verify`, launchd/cron ile kalıcılık, kabuk başlangıç dosyalarında
  ve ajan ayarlarında yapılan düzenlemeler, CI iş akışı düzenlemeleri, `DROP TABLE`,
  `terraform destroy`, disk silme, ters kabuklar (reverse shell), Gatekeeper/SIP'in
  kapatılması, bir ajanın kendi transkriptlerini silmesi, makinenin
  tamamına program kurulup açılması ve kimse bakmazken uygulamasının "devam et"
  demesiyle işe devam eden ajan. Tek komuta bakan her kural
  [`rules.json`](Sources/TrailwardenCore/Resources/rules.json) içinde veri olarak
  durur ve eşleşmesi gereken ve eşleşmemesi gereken komutların bir tablosu vardır.
- **Gelen kutusu** — henüz bakmadığın bulgular, en kötüsü başta. Birini Gözden geçirildi, Bu projede beklenen ya da Yanlış alarm diye işaretle; menü çubuğundaki rozet yalnızca gözden geçirilmemiş kritik bulguları sayar.
- **Ajan izi** — `trailwarden who src/App.swift`, bir dosyayı değiştiren, okuyan
  veya o dosya üzerinde komut çalıştıran her ajanı en yeniden başlayarak listeler.
  Dosyayı en son değiştiren oturumu sürdürme komutunu da verir. Klasörlerde de
  çalışır.
- **Arama** — Herhangi bir sekmede ⌘K, her oturumdaki mesajı bulur ve kelimelerin vurgulandığı pasajı gösterir. Filtreler: `agent:` `project:` `rule:` `since:` (`7d`, `2w`, `today`, `yesterday`, `2026-11-20`) ve "tırnaklı ifadeler". Komutu kopyala, oturumu sürdüren komutu kopyalar; Aç oturuma götürür.
- **İçgörüler** — Bir dönemin (7, 30, 90 gün ya da Tümü) ajan işi tek sayfada: komutlar, düzenlemeler, değişen dosyalar, işi kimin yaptığı, en çok değişen dosyalar ve bakmaya değer bulgular; "Özeti kopyala" yalnızca sayıları ve kural adlarını verir, yapıştırması güvenlidir. Ardından ajana göre yığılmış token grafiği, model bazında ayrılmış ajan dökümü ve oturum ile proje başına "API karşılığı" maliyet. Bu bir fatura değil, tahmindir: abonelikte aynı token başka bir tutara denk gelir. Fiyatlar uygulamayla gelir, elle güncellenebilir ve senin girdiğin (ya da ücretsiz işaretlediğin) fiyat her zaman önceliklidir. Kota da transkriptlerden gelir ve tahmin diye etiketlenir: Codex hız sınırı doluluğu ve sıfırlanma zamanı, Claude Code "kullanım sınırına ulaşıldı" olayları. Gösterecek bir şey yoksa gizlenir.
- **Korumanız işledi mi?** — Trailwarden koyduğun yasak listelerini okur (Claude Code `permissions.deny`, Gemini CLI araç dışlamaları) ve neyin ne zaman geçerli olduğunun maskelenmiş bir anlık görüntüsünü tutar. Bir ajan kendi yasak listenin durdurması gereken bir şeyi çalıştırdıysa "Korumanız işlemedi" (R30) kritik olur ve varsayılan olarak bildirim gönderir; bir izin bunu susturur, "Claude Code'a engelletebileceklerin" ise kopyalanacak metin olarak sunulur; her girdinin bir onay kutusu vardır ve gündelik komutlar asla önerilmez. Korumalar yalnızca okunur, asla yazılmaz. Codex'in yasak listesi yoktur, bu yüzden R30 de yoktur.
- **CI kapısı** — `trailwarden scan --since 1d --fail-on critical`, pencere içinde
  eşik düzeyinde veya üstünde bir bulgu varsa 1 koduyla çıkar.
- **Denetim dışa aktarımı** — `trailwarden export --md`, bir tarih aralığı için
  insanın okuyabileceği, maskelenmiş bir kayıt üretir (API anahtarları, jetonlar,
  özel anahtarlar ve uzun base64 blokları maskelenir; ev dizini yolları `~` olarak
  kısaltılır).

**Salt okunur bir gözlemcidir**: kanca yok, vekil sunucu yok, araya girme yok; ajanların dosyalarını değiştirmez.

Kalan on sekiz — izinler, başlıklar, arşiv, saklama, turlar, değişiklikler, diziler, oturum modları, sürdürme, erişilebilirlik, MCP sunucusunun tamamı — [`docs/FEATURES.tr.md`](docs/FEATURES.tr.md) dosyasında; her ajanın geçmişinin nasıl okunduğu da orada.

## Farkı ne

- **Açık kaynak, tamamı** — Apache-2.0, her dosyada SPDX başlığı, kurallar okunup değiştirilebilen veri.
- **Salt okunur gözlemci** — ajanların zaten yazdığı transkriptleri okur. Kanca yok, vekil sunucu yok, araya girme yok.
- **Senden habersiz internete çıkmaz, CI'de zorunlu** — izinli iki dosya dışında `Sources/` içinde bir ağ API'si derlemeyi düşürür.
- **Korumanı da denetler** — yasak listelerinin anlık görüntüsü tutulur ve R30, hangi komutu hangi listenin durdurması gerektiğini söyler.
- **Devredilebilir bir kayıt** — `trailwarden export --md`: maskelenmiş, okunur, tarih aralıklı.
- **Tek uygulama, üç giriş** — menü çubuğu uygulaması, `trailwarden` CLI, `trailwarden-mcp` sunucusu; altı arayüz dili.

## Ekran görüntüleri

Açık temada Oturumlar, filtreler ve denetçi paneli:

![Oturumlar](docs/screenshots/timeline-light.tr.png)

Koyu temada İçgörüler:

![İçgörüler](docs/screenshots/usage-dark.tr.png)

Bütün ekran görüntüleri uydurma bir veritabanından alındı (`scripts/seed-demo.py`),
bu yüzden hiçbirinde gerçek bir proje görünmez.

İlk kısa film, 21 saniye, kâğıttan:

https://github.com/user-attachments/assets/b8307aa8-886a-447e-a963-74ed10bd1fda

## Kurulum

| Yöntem | Ne kurar |
|---|---|
| `brew install --cask trailwarden` | menü çubuğu uygulaması |
| `brew install trailwarden-cli` | CLI + MCP sunucusu |
| [Releases](https://github.com/tnalbant/trailwarden/releases) sayfasından DMG | menü çubuğu uygulaması |
| `npm install -g trailwarden-mcp` | MCP sunucusu |
| `git clone … && make install` | CLI + MCP sunucusu |

Her yöntemin ayrıntısı ve MCP sunucusunu bir istemciye bağlama için
[docs/INSTALL.tr.md](docs/INSTALL.tr.md) dosyasına bak.

## Gereksinimler

- macOS 14 (Sonoma) veya üstü
- Kaynaktan derlerken Swift 6 araç zinciri (Xcode 16+)

## Komut satırı

```bash
trailwarden scan                           # index new transcript lines, list findings
trailwarden watch                          # live: print each finding as it happens
trailwarden who Sources/App.swift          # which agent touched this file
trailwarden scan --since 1d --fail-on warn # CI gate: exit 1 on a warning or worse
trailwarden export --md --since 7d > audit.md
trailwarden rules test "git push --force origin main"
trailwarden rules apply                    # re-run the rules over the whole index
trailwarden scan --include-reviewed       # gözden geçirdiğin bulguları da listele
trailwarden doctor --share                 # hata raporu için sayılar: yol, komut ya da ad yok
trailwarden doctor --formats               # ajanların hangi kayıt türlerini yazıyor
trailwarden doctor
```

Çıkış kodları: `0` temiz, `1` `--fail-on` düzeyinde (varsayılan `critical`) veya
üstünde bulgu var, `2` kullanım hatası.

## Kendi verin olmadan dene

```bash
swift build
python3 scripts/seed-demo.py /tmp/trailwarden-demo.sqlite   # 30 invented days, real rules

# after `xcodegen generate` + an xcodebuild, point the app at the demo index:
TRAILWARDEN_DB=/tmp/trailwarden-demo.sqlite \
  "$(xcodebuild -project Trailwarden.xcodeproj -scheme Trailwarden -configuration Debug \
      -showBuildSettings 2>/dev/null | awk -F' = ' '/ BUILT_PRODUCTS_DIR/ {print $2; exit}')/Trailwarden.app/Contents/MacOS/Trailwarden"
```

CLI aynı dosyayı okur: `trailwarden who --db /tmp/trailwarden-demo.sqlite src/router.ts`.

`TRAILWARDEN_DB`, uygulamayı, komut satırı aracını ve MCP sunucusunu başka bir
indekse yönlendirir: demoya ya da hata bildirimi için alınmış bir kopyaya. Komut
satırında `--db` verilirse o geçerli olur. Böyle bir indeks için canlı bekçi kapalı kalır
(yoksa gerçek transkriptlerini içine yazardı); `TRAILWARDEN_LIVE=1` verilirse açılır.

## Geliştirme

```bash
swift build          # TrailwardenCore, trailwarden (CLI), trailwarden-mcp
swift test
xcodegen generate    # produces Trailwarden.xcodeproj for the menu-bar app
open Trailwarden.xcodeproj
```

Xcode projesi üretilir, repoya eklenmez: gerçek kaynak `project.yml` dosyasıdır.
XcodeGen'i `brew install xcodegen` ile kurabilirsin.

### Yapı

```
Sources/TrailwardenCore   parsers, event model, rule engine, store, redaction
Sources/CZstd             vendored Zstandard decompressor (BSD-3-Clause, unmodified)
Sources/TrailwardenCLI    `trailwarden` command line tool
Sources/TrailwardenMCP    stdio MCP server
Sources/TrailwardenApp    SwiftUI menu-bar app (driven by project.yml)
Tests/                  synthetic fixtures only — real transcripts are never committed
```

## Gizlilik

Trailwarden, ajan transkriptlerinin hiçbir yere yüklenmesini istemeyen insanlar için
yapıldı. Bundan iki kural çıkar ve ikisi de CI'da zorunlu tutulur:

1. `Sources/` altında iki dosya dışında ağ kodu yoktur. İlki
   `Sources/TrailwardenApp/Update/UpdateChecker.swift` içindeki güncelleme
   denetimidir. Bu denetim, sen tıkladığında ya da Ayarlar'dan açabileceğin
   haftalık/aylık takvimde çalışır (varsayılan olarak kapalı). CI bunun iki
   yanını da denetler: başka bir yerde görünen ağ API'si derlemeyi bozar, o dosya
   da varlık nedenini yitirirse derleme yine bozulur. "Fiyatları güncelle" bu
   depodaki herkese açık `prices.json` için tek bir GET'tir, yalnızca
   tıkladığında yapılır.
   İkinci dosya, `Sources/TrailwardenApp/Balance/BalanceClient.swift`,
   Ayarlar › Kalan haklar'a bir API anahtarı kaydedene kadar hiçbir şey yapmaz.
   Sonra "Şimdi sor" o servisin kendi adresine anahtarla tek bir GET gönderir;
   ajanların ya da Mac'inle ilgili hiçbir şey göndermez. Kendiliğinden sormaz.
   Anahtar yalnızca bu Mac'te, macOS Anahtar Zinciri'nde durur. Canlı bekçi FSEvents'i
   (çekirdekten gelen dosya değişikliği bildirimleri) ve yerel bildirimleri
   kullanır; ikisi de ağa dokunmaz.
2. Repoda gerçek bir `.jsonl` transkripti yoktur; testler yalnızca elle yazılmış
   sentetik örnekler kullanır.

İndeks veritabanı ve her dışa aktarım `0600` izniyle yazılır. Tehdit modeli ve
bildirme süreci [THREATMODEL.tr.md](THREATMODEL.tr.md) ve
[SECURITY.tr.md](SECURITY.tr.md) dosyalarındadır.

## Lisans

Apache-2.0. Her kaynak dosyada bir SPDX başlığı bulunur.

### Üçüncü taraf yazılımlar

- [swift-argument-parser](https://github.com/apple/swift-argument-parser)
  (Apache-2.0), yalnızca komut satırı.
- [Zstandard](https://github.com/facebook/zstd) v1.5.7, yalnızca çözücü,
  Telif hakkı (c) Meta Platforms, Inc. ve bağlı kuruluşları, BSD-3-Clause
  lisansı altında kullanılır. Lisans metni
  [Sources/CZstd/LICENSE](Sources/CZstd/LICENSE) dosyasındadır ve uygulamanın
  içinde `Acknowledgements.txt` olarak gönderilir.
