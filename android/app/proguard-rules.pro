# libVLC's native code looks up these Java classes by name when it loads.
# Without these rules the release shrinker renames or removes them and the player crashes on open.
-keep class org.videolan.** { *; }
-dontwarn org.videolan.**
