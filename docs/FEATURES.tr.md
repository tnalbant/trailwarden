<!-- SPDX-License-Identifier: Apache-2.0 -->
# Trailwarden ne yapar

Tam liste. [README](../README.tr.md) ilk gün karşılaşacaklarını gösterir; geri kalanı burada, aynı sözlerle, sonunda her ajanın geçmişinin nasıl okunduğuna dair bir notla.

- **Gelen kutusu** — henüz bakmadığın bulgular, en kötüsü başta. Birini Gözden geçirildi, Bu projede beklenen ya da Yanlış alarm diye işaretle; menü çubuğundaki rozet yalnızca gözden geçirilmemiş kritik bulguları sayar.
- **İzinler** — bir komutun, bir projedeki bir kuralın, bir desenin ya da her yerde bir kuralın sorun olmadığını bir gün, 30 gün ya da süresiz söyle. İzinli eşleşmeler bildirim üretmez, gelen kutusuna girmez. Kurallar sekmesi hepsini listeler.
- **Başlıklar** — oturumlar ne hakkında olduklarıyla adlanır; kenar çubuğu onları Bugün, Dün, Bu hafta, Daha eski diye gruplar. Kaynak dosyası silinen oturum kalır, "Kaynak silindi — Trailwarden'da saklanıyor" diye işaretlenir.
- **Arşiv (varsayılan kapalı)** — Claude Code, Codex, Gemini CLI ve Copilot transkriptlerinin sıkıştırılmış kopyası; ajan temizlik yapsa da silinmez. Özel (0600/0700), yalnızca eklenir, `~/Library/Application Support/Trailwarden/Archive/` altında.
- **Saklama** — kayıt varsayılan olarak sonsuza kadar tutulur; Ayarlar'dan 1 yıl ya da 90 gün seçilebilir.
- **Arama** — Herhangi bir sekmede ⌘K, her oturumdaki mesajı bulur ve kelimelerin vurgulandığı pasajı gösterir. Filtreler: `agent:` `project:` `rule:` `since:` (`7d`, `2w`, `today`, `yesterday`, `2026-11-20`) ve "tırnaklı ifadeler". Komutu kopyala, oturumu sürdüren komutu kopyalar; Aç oturuma götürür.
- **Turlar** — Bir oturum "Sen: …", ardından gelen eylemler (düzenlemeler, komutlar, uyarılar) ve "Ajan: …" olarak okunur. Eylemleri görmek için bir turu aç; ham akış tek dokunuş uzakta.
- **Değişiklikler** — Her düzenleme maskelenmiş bir fark (diff) olarak saklanır (en fazla 16 KB), onu doğuran istekle birlikte; oturum değiştirdiği dosyaları listeler.
- **Proje dışında yapılanlar** — LaunchAgent'lar, crontab, kabuk başlangıç dosyaları, `~/.ssh`, `~/.aws`, ajan ayarları, genel kurulumlar ve proje dışındaki silmeler; oturumda ve İçgörüler'de. Bildirim göndermez.
- **Korumanız işledi mi?** — Trailwarden koyduğun yasak listelerini okur (Claude Code `permissions.deny`, Gemini CLI araç dışlamaları) ve neyin ne zaman geçerli olduğunun maskelenmiş bir anlık görüntüsünü tutar. Bir ajan kendi yasak listenin durdurması gereken bir şeyi çalıştırdıysa "Korumanız işlemedi" (R30) kritik olur ve varsayılan olarak bildirim gönderir; bir izin bunu susturur, "Claude Code'a engelletebileceklerin" ise kopyalanacak metin olarak sunulur; her girdinin bir onay kutusu vardır ve gündelik komutlar asla önerilmez. Korumalar yalnızca okunur, asla yazılmaz. Codex'in yasak listesi yoktur, bu yüzden R30 de yoktur.
- **Oturum modları** — bir rozet, oturumun Gözetimsiz, Korumalı alanda ya da Otomatik çalıştığını gösterir (olağan modda rozet yoktur); İçgörüler, modu bilinen oturumların ne kadarının gözetimsiz çalıştığını söyler.
- **Sade dille uyarılar** — her uyarı ne olduğunu söyler ("Bir program kuruldu ve açıldı") ve altı türden birine girer: silme, parola ve anahtarlar, program kurma ve çalıştırma, Mac ayarları ve güvenliği, ajan denetimi, internette değişiklik. Gelen kutusu tek türe süzülür; Kopyala, uyarıyı açıklamasıyla panoya koyar, bir yapay zekâ asistanına ne anlama geldiğini sormaya hazır.
- **Şimdi ne yapmalı?** — her bulgunun yanında toparlanmak için sade adımlar vardır, bazılarında kopyalanacak bir komut bulunur. Trailwarden bunları asla çalıştırmaz.
- **Diziler** — bir sırrın okunup yerel olmayan bir sunucuya gönderilmesi, art arda çok sayıda silme, aynı yere tekrarlanan taşımalar: bir oturum içinde uyarıdır, asla bildirim değildir.
- **Oturum bitti (varsayılan olarak kapalı)** — Ayarlar › Canlı bekçi › "Uzun bir oturum bitince haber ver": en az 30 dakika ve 50 eylem süren gözetimsiz bir oturum 10 dakika sessiz kalınca komutları, değişen dosyaları, uyarıları ve tahmini maliyetiyle tek bir not.
- **macOS teması** — Ayarlar › Görünüm › Tema: Kâğıt (varsayılan) ya da vurgu rengini ve "Kontrastı artır" ayarını izleyen macOS.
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
- **Ajan izi** — `trailwarden who src/App.swift`, bir dosyayı değiştiren, okuyan
  veya o dosya üzerinde komut çalıştıran her ajanı en yeniden başlayarak listeler.
  Dosyayı en son değiştiren oturumu sürdürme komutunu da verir. Klasörlerde de
  çalışır.
- **Oturumlar** — Her oturum, her araç çağrısı, projeye göre gruplanmış;
  ajanın çalıştığı dal ve çalışma dizini de görünür.
- **CI kapısı** — `trailwarden scan --since 1d --fail-on critical`, pencere içinde
  eşik düzeyinde veya üstünde bir bulgu varsa 1 koduyla çıkar.
- **Denetim dışa aktarımı** — `trailwarden export --md`, bir tarih aralığı için
  insanın okuyabileceği, maskelenmiş bir kayıt üretir (API anahtarları, jetonlar,
  özel anahtarlar ve uzun base64 blokları maskelenir; ev dizini yolları `~` olarak
  kısaltılır).
- **İçgörüler** — Bir dönemin (7, 30, 90 gün ya da Tümü) ajan işi tek sayfada: komutlar, düzenlemeler, değişen dosyalar, işi kimin yaptığı, en çok değişen dosyalar ve bakmaya değer bulgular; "Özeti kopyala" yalnızca sayıları ve kural adlarını verir, yapıştırması güvenlidir. Ardından ajana göre yığılmış token grafiği, model bazında ayrılmış ajan dökümü ve oturum ile proje başına "API karşılığı" maliyet. Bu bir fatura değil, tahmindir: abonelikte aynı token başka bir tutara denk gelir. Fiyatlar uygulamayla gelir, elle güncellenebilir ve senin girdiğin (ya da ücretsiz işaretlediğin) fiyat her zaman önceliklidir. Kota da transkriptlerden gelir ve tahmin diye etiketlenir: Codex hız sınırı doluluğu ve sıfırlanma zamanı, Claude Code "kullanım sınırına ulaşıldı" olayları. Gösterecek bir şey yoksa gizlenir.
- **Sorarsan kalan haklar** — Ayarlar'a bir API anahtarı kaydet, İçgörüler'deki "Şimdi sor" opencode Go, DeepSeek, OpenRouter, Kimi, MiniMax, Vercel AI Gateway, Novita ya da Synthetic'te ne kaldığını göstersin: her pencerenin dolan kısmı ve sıfırlanma zamanı ya da bakiye ve son okumalara göre yaklaşık ne kadar yeteceği. Her tıklamada servisin kendisine tek istek gider; anahtar macOS Anahtar Zinciri'nde kalır. OpenAI, Anthropic ve Google listede yok: bakiyeyi yalnızca kurumun yönetici anahtarına gösteriyorlar ya da hiç göstermiyorlar.
- **Bir bakışta** — İçgörüler üç grafik gösterir (Ajana göre token, API fiyatıyla maliyet, Kural tetiklenmeleri); toplam ortada durur, tutar üzerine gelince görünür, ajan başına günlük token da üzerine gelince görünür, uzun listeler "Tümünü göster (N)" düğmesinin arkasında katlanır, kritik ve uyarı kutuları Gelen kutusunu o seviyeye göre süzerek açar.
- **Sürdürme** — Bir oturumdan devam etmek için tam komut (`claude --resume`,
  `codex resume`, `gemini --resume`, `opencode --session`, `hermes --resume`),
  tırnaklanmış ve kopyalamaya hazır.
- **MCP sunucusu** — `trailwarden-mcp`, stdio üzerinden JSON-RPC konuşur; böylece
  başka ajanlar da aynı soruları sorabilir (`search_events`, `list_sessions`,
  `get_event`, `file_history`, `audit_summary`, `search_sessions`, `session_summary`). `file_history`, bir ajanın bir
  dosyayı düzenlemeden önce o dosya üzerinde başka kimin çalıştığına bakmasını
  sağlar. `search_sessions`, soran ajana mesajlarından kısa, maskelenmiş pasajlar döndürür. Ayarlar › Ajanların için, sunucuyu Claude Code, Codex veya Cursor'a eklemek için gereken satırı Kopyala düğmesiyle gösterir; Trailwarden onların dosyalarını asla düzenlemez.
- **Günlük kullanıma uygun** — girişte başlatma (başarısız olursa gösterilir, gizlenmez), Standart, Büyük ve Daha büyük yazı boyutu ve varsayılan olarak sade satırlar: kural kimliklerini, ham araç adlarını ve ham hataları görmek için "Teknik ayrıntıları göster"i açın. VoiceOver her satırı tek cümle olarak okur; Oturumlar listesi ↑/↓, ⏎, Esc ve ⌘C ile kullanılır.

Codex'in yeni "code mode"u her çağrıyı küçük bir JavaScript programına sarar.
Trailwarden kabuk komutlarını ve yamalanan dosyaları bu programın içinden çıkarır;
böylece Oturumlar'da `text(await tools.exec_command({cmd:…` yerine
`git push --force` görünür. Codex eski oturumları `.jsonl.zst` olarak sıkıştırır;
Trailwarden bunları da okur. Resmi Zstandard çözücüsü uygulamanın içindedir (ek
kurulum gerekmez), böylece aylarca Codex geçmişi Oturumlar'da eksik kalmaz.

Geçmişini SQLite'ta tutan ajanlar (Hermes: `~/.hermes/state.db`, opencode:
`~/.local/share/opencode/opencode.db`) kaldığı yerden okunur:
her tarama yalnızca yeni kayıtları ayrıştırır. Yalnızca geçmiş tabloları okunur;
opencode'un `credential` tablosu hiç açılmaz.

Cursor ajan sohbetlerini editörün durum veritabanında tutar
(`~/Library/Application Support/Cursor/User/globalStorage/state.vscdb`).
Trailwarden bunun içinden yalnızca sohbet ve adım kayıtlarını (`composerData:*`,
`bubbleId:*`) okur; yanlarında duran editör ayarlarına ve oturum açma verilerine
asla dokunmaz. GitHub Copilot'un ajanı (Copilot CLI ve Copilot uygulaması) her
oturum için `~/.copilot/session-state/<id>/events.jsonl` altına bir günlük yazar;
bu günlük, diğer transkriptler gibi okunur. VS Code içindeki Copilot Chat henüz
okunmuyor.

Trailwarden **salt okunur bir gözlemcidir**: ajan çalıştırmaz, ajanları araya
girerek denetlemez, onların dosyalarını değiştirmez. `~/.claude`, `~/.codex`,
`~/.gemini`, `~/.copilot` ve yukarıdaki veritabanlarını senin okuyacağın şekilde
okur. Kendi SQLite indeksini `~/Library/Application Support/Trailwarden/` altında
tutar.
