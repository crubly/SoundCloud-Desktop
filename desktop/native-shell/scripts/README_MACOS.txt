============================================================
SoundCloud Desktop — macOS Gatekeeper Fix
============================================================

[EN]
If macOS says "SoundCloud is damaged and can't be opened":
1. Drag SoundCloud.app into the Applications folder.
2. Open Terminal and run:

   xattr -cr /Applications/SoundCloud.app

3. Open SoundCloud from Applications.

------------------------------------------------------------

[RU]
Если macOS пишет «Файл повреждён» или не даёт открыть:
1. Перетащите SoundCloud.app в папку Applications (Программы).
2. Откройте Терминал и выполните команду:

   xattr -cr /Applications/SoundCloud.app

3. Запустите SoundCloud из Applications (Программ).
============================================================
