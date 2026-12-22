# PlayBooth

An offline player for the series, anime, movies and videos you already have, on Windows and Android.
No account, no ads, and no internet needed.

![PlayBooth on Windows](docs/pc-1-home.png)

## Download

Get the latest version from the [Releases page](../../releases/latest).

| Device | File |
| --- | --- |
| **Windows PC** (Windows 10 or 11, 64-bit) | `PlayBooth-…-Windows-Setup.exe` |
| **Phone - Android** (Android 10 or newer, 64-bit) | `PlayBooth-…-Phone-Android.apk` |

**Windows:** open the file and follow the steps. Windows may say "Windows protected your PC", because the
installer has no paid certificate. Choose **More info**, then **Run anyway**.

**Phone - Android:** open the APK on the phone. Android asks you to allow installs from that app the first time.

## What it does

- Finds your titles, seasons and episodes from your folders, and remembers where you stopped.
- Takes a picture from each video when there is no `poster.jpg`.
- Plays almost every format, using VLC's engine, with subtitles, audio tracks and speed control.
- On the phone: picture-in-picture, double-tap to skip, and pull down to fill the upright screen.
- Syncs your watch progress between the PC and the phone over your own Wi-Fi. The videos are not copied.

<p>
<img src="docs/phone-1-home.png" width="220" alt="Home on the phone">
<img src="docs/phone-4-show.png" width="220" alt="A series with its episodes">
<img src="docs/phone-9-player-vertical.png" width="220" alt="The player, upright">
</p>

The titles and posters in these pictures are made up.

## How to arrange your folders

PlayBooth reads your folders; it never moves or renames files. Make one media folder with a folder for each kind:

```text
Media
├─ Series
│  └─ Harbour Lights
│     ├─ poster.jpg
│     ├─ Season 1
│     │  ├─ Harbour Lights S01E01.mkv
│     │  ├─ Harbour Lights S01E01.srt
│     │  └─ Harbour Lights S01E02.mkv
│     └─ Season 2
├─ Anime
│  └─ Paper Orbit
│     ├─ Paper Orbit - 01.mkv
│     └─ Paper Orbit - 02.mkv
├─ Movies
│  ├─ Quiet Meridian (2021).mkv
│  ├─ Quiet Meridian (2021).jpg
│  └─ Northern Signal (2019)
│     └─ Northern Signal (2019).mp4
└─ Videos
   └─ Holiday 2024.mp4
```

- **Kind folders:** `Series` (or `TV Shows`), `Anime`, `Movies` and `Videos`. A number before or after the name is fine,
  such as `01 - Movies` or `Movies - 01`. You can have more than one of each.
- **Series and anime:** one folder per title. Seasons go in `Season 1`, `Season 2` and so on; a title with one season
  needs no season folder. Episode numbers are read from names such as `S01E02`, `1x02`, `Episode 2`, `- 02` or a
  leading `02 -`. A folder such as `OVA` or `Specials` beside the seasons becomes Specials.
- **Movies and videos:** each video file is one title. A movie can also have its own folder.
- **Pictures:** put `poster.jpg` (or `folder.jpg` or `cover.jpg`) in a title's folder, or an image with the same name as a
  movie file. Without one, PlayBooth takes a picture from the video.
- **Subtitles:** an `.srt` with the same name as the video, next to it or in a `Subs` folder. Add the language at the
  end, such as `Movie.en.srt`, to tell them apart.
- **Videos outside the kind folders** still show up: a folder of numbered files becomes a series, anything else goes
  to Videos.

**Adding the folder:** in PlayBooth, open **Library**, choose **Add folder**, and pick your media folder (or one kind
folder). You can add several, such as phone storage and an SD card; the same title in both is shown once.

**On the phone:** allow **All files access** when PlayBooth asks, or it cannot see your videos. Keep the folder in
ordinary storage, such as `Movies` or `Download`; Android hides `Android/data` from other apps.

**After a change:** PlayBooth reads the folders again each time it starts. To do it straight away, use **Rescan now** in
**Library**.

## Build it yourself

Needs [Flutter](https://docs.flutter.dev/get-started/install) 3.50 or newer.

```sh
flutter pub get
flutter test
flutter build windows --release
flutter build apk --release --split-per-abi --target-platform android-arm64
```

`installer/playbooth.iss` makes the Windows installer with [Inno Setup](https://jrsoftware.org/isinfo.php).

## Licence

GPL-3.0. See [LICENSE](LICENSE) and [THIRD_PARTY.md](THIRD_PARTY.md).
