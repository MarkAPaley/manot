## What's new in 1.0.1

- **Desktop icon offer:** manot now offers to put an icon on the desktop each time it starts, until you choose No (before, it asked only once, even if no icon was made). On Linux it also adds manot to the applications menu. Tools > Create a desktop icon makes one at any time.
- **Centred question:** the offer now opens in the middle of the screen; in the Linux AppImage it used to appear against the left edge.
- **Windows build under Wine:** it now makes a Linux launcher (`manot-Wine.desktop`, on the desktop and in the applications menu) that starts that copy of `manot.exe` through Wine, instead of a Windows shortcut nobody could see.

## Downloads

| File | For |
|---|---|
| `manot-1.0.1.0-x86_64.AppImage` | Linux (64-bit): make it executable and run it. It carries its own Qt 6. |
| `manot-1.0.1.0-win64.zip` | Windows (64-bit): unzip anywhere and run `manot\manot.exe`. |
| `manot-1.0.1.0-win32.zip` | Windows (32-bit), the same. |
| `manot-1.0.1.0-x64.msix` | The Microsoft Store package (unsigned; the Store signs it). |
| `manot-1.0.1.0-SHA256SUMS.txt` | Checksums: `sha256sum -c manot-1.0.1.0-SHA256SUMS.txt --ignore-missing` |

