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

```text
Media
├─ Series
│  └─ Harbour Lights
│     ├─ Season 1
│     └─ Season 2
├─ Anime
├─ Movies
└─ Videos
```

In PlayBooth, open **Library**, choose **Add folder**, and pick your media folder.
Put a `poster.jpg` in a title's folder to use your own picture.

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
