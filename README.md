# dd-doctor

**Docker / Dokploy Doctor** — Docker ve Dokploy ortamlarında yaşanan daemon kilitlenmeleri, takılı kalan `systemd` cgroup scope kayıtları ve hayalet konteyner metadata'ları için güvenli, tek dosyalık Bash bakım ve kurtarma scripti.

## Neden Var?

Dokploy deploy'ları veya ani sunucu yeniden başlatmaları sonrasında şu sorunlar görülebilir:

- `docker` veya `containerd` servislerinin kilitlenmesi
- `docker-<ID>.scope` birimlerinin `failed` / `already loaded` durumunda takılı kalması
- `No such container` hatası veren hayalet konteyner metadata klasörleri
- `Dead` veya `Exited` durumda biriken ve normal komutlarla silinemeyen konteynerler

`dd-doctor.sh`, bu durumları **veritabanı ve uygulama verilerine dokunmadan** kontrollü şekilde çözmek için tasarlanmıştır.

## Veri Güvenliği

- `/var/lib/docker/volumes/` dizinine **kesinlikle dokunmaz**.
- Yalnızca hedef alınan `systemd` scope dosyaları ve `/var/lib/docker/containers/<ID>*` metadata kayıtları üzerinde işlem yapar.
- `fix-id` komutu, yanlış eşleşmeleri önlemek için en az 6 karakterlik geçerli hex konteyner ID'si ister.

## Kurulum / Kullanım

Doğrudan çalıştırmak için:

```bash
chmod +x dd-doctor.sh
sudo ./dd-doctor.sh status
```

Sistem genelinde `dd-doctor` komutu olarak kullanmak istersen (isteğe bağlı):

```bash
sudo install -m 0755 dd-doctor.sh /usr/local/bin/dd-doctor
sudo dd-doctor status
```

### Komutlar

| Komut | Ne Yapar? |
| --- | --- |
| `status` | `containerd`/`docker` durumunu, başarısız `systemd` birimlerini, takılı `docker-*.scope` kayıtlarını ve `Dead`/`Exited` konteyner sayısını gösterir. |
| `heal` | Başarısız `docker-*.scope` birimlerini temizler, `systemd` yeniler (`daemon-reload`, `reset-failed`), `containerd` ve `docker` servislerini yeniden başlatır. |
| `fix-id <ID>` | Hata veren belirli bir konteyner ID'sinin scope, transient ve `/var/lib/docker/containers/<ID>*` kayıtlarını temizleyip Docker'ı yeniler. |
| `prune-dead` | Yalnızca `Dead` ve `Exited` konteynerleri siler. |
| `prune-dead --force-fs` | Standart silmeye direnen `Dead`/`Exited` konteynerlerin scope ve metadata klasörlerini temizleyip Docker'ı yeniler. |

### Örnekler

```bash
# Mevcut durumu kontrol et
sudo ./dd-doctor.sh status

# Kilitlenen containerd / docker servislerini toparla
sudo ./dd-doctor.sh heal

# Dokploy logunda hata veren tek bir konteyner ID'sini temizle
sudo ./dd-doctor.sh fix-id a1b2c3d4e5f6

# Dead ve Exited konteynerleri temizle
sudo ./dd-doctor.sh prune-dead

# Silinmeyen hayalet Dead/Exited kayıtlarını zorla temizle
sudo ./dd-doctor.sh prune-dead --force-fs
```

## Gereksinimler

- Linux (`systemd` tabanlı)
- `bash`, `docker`, `systemctl`
- `root` veya `sudo` yetkisi

## Sorumluluk Reddi

> [!WARNING]
> Bu araç `root` yetkisiyle `systemd`, `containerd`, `docker` servisleri ve `/var/lib/docker/containers/` metadata dizini üzerinde doğrudan değişiklik ve silme işlemleri yapar.
>
> - Script `/var/lib/docker/volumes/` dizinine dokunmayacak şekilde yazılmıştır; ancak üretim ortamlarında işlem öncesi **güncel yedek almanız** şiddetle önerilir.
> - Bu aracın kullanımından doğabilecek veri kaybı, servis kesintisi veya yanlış konteyner/metadata silinmesi gibi durumların tüm sorumluluğu kullanıcıya aittir.
> - Yazılım "olduğu gibi" (*as-is*), açık veya zımni hiçbir garanti verilmeden sunulmaktadır.

## Geliştirici

- **GitHub:** [@OsmanYavuz-web](https://github.com/OsmanYavuz-web)
- **E-posta:** omnyvz.yazilim@gmail.com

## Lisans

Bu proje [MIT Lisansı](LICENSE) ile lisanslanmıştır.
