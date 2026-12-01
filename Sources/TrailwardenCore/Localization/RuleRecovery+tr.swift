// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

extension RuleRecovery {
    static let turkish: [RecoveryStepID: String] = [
        .gitStatus: "Projede hangi dosyaların değiştiğine bak.",
        .gitRestore: "Bir dosyayı son commit'teki haline döndür. Dosyadaki kaydedilmemiş değişiklikler silinir.",
        .gitReflog: "Son dal konumlarını listele; kayıp görünen bir commit genelde burada bulunur.",
        .snapshots: "Bu Mac'teki Time Machine anlık görüntülerini listele, sonra Time Machine'den geri yükle.",
        .backup: "Başka bir şey değiştirmeden önce yakın tarihli bir yedeğin olduğundan emin ol.",
        .launchBootout: "Arka plan öğesini durdur ve kaldır. Ardından tanımıyorsan plist dosyasını sil.",
        .launchDaemon: "Sistem hizmeti için yönetici yetkisi gerekir (komut sudo kullanır). Kaldır, tanımadığın plist dosyasını sil.",
        .launchInspect: "Arka plan öğesinin neyi başlattığını oku.",
        .rotateKey: "Anahtarı veya parolayı açığa çıkmış say: yenisini oluştur, eskisini iptal et. Tekrar kullanma.",
        .providerDashboard: "Sağlayıcının panelini aç ve senin başlatmadığın bir hareket var mı bak.",
        .moveSecret: "Sırrı ayar dosyasından çıkar ve ajana ortam değişkeni olarak ver.",
        .reviewRan: "Bu penceredeki komutu veya işlemi baştan sona oku. Bunu istemediysen oturumu durdur.",
        .checkDenyList: "Ajanın izin ayarlarını aç ve yasak listesinde ilgili kaydın olduğunu kontrol et. "
            + "{insights}'de kopyalayabileceğin önerilen bir yasak bloğu var.",
        .shellFile: "Başlangıç dosyasını oku ve senin yazmadığın satırları sil.",
        .stopRemote: "Bağlantı dinleyen her şeyi listele; tanımadığın bir şeyi kapat.",
        .undoPermissions: "Şu anki izinlere bak, sonra eski haline getir.",
        .securityStatus: "macOS korumasının durumuna bak ve Sistem Ayarları'ndan tekrar aç.",
        .ciReview: "Bir sonraki çalıştırmadan önce işlem hattı dosyasındaki son değişiklikleri oku.",
        .noticeTeam: "Bu projeyi veya paketi paylaşan kişilere haber ver, kimse değişikliğin üstüne yapmasın.",
        .cloudCheck: "Bulut konsolunu aç, nelerin silindiğine bak; yedekten veya anlık görüntüden geri yükle.",
        .dbRestore: "Veritabanına yazan her şeyi durdur, sonra veriyi yedekten geri yükle.",
        .removeInstalled: "Neyin kurulduğuna bak (brew list, npm ls -g). İstemediysen onu ve bıraktığı dosyaları kaldır."
    ]
}
