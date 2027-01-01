# Install AirKnob

[简体中文](#安装与授权) · [How to use AirKnob](../README.md#first-run) · [Build from source](../README.md#build-from-source)

AirKnob runs from the Mac menu bar. One download covers Apple silicon and Intel Macs running macOS 14 or later. **The app is ad hoc signed. The disk image is unsigned. Neither is notarized by Apple.** macOS may block the first launch. Use the instructions below only for a copy you trust.

## Download and check

1. Go to [BrianCyan/AirKnob Releases](https://github.com/BrianCyan/AirKnob/releases/latest). Download the file ending in `-unnotarized.dmg`. The ZIP is for Sparkle updates. The source archives are for developers.
2. Compare the DMG’s SHA-256 value with its line in **SHA256SUMS** on that same release. For 1.0.0 in your Downloads folder, run this command in Terminal.

   ```sh
   shasum -a 256 "$HOME/Downloads/AirKnob-1.0.0-unnotarized.dmg"
   ```

   The check detects a changed download. It cannot identify the publisher. **Stop if the values differ**, the file is damaged, or macOS reports malware or says the app will damage your computer.
3. Quit any running copy of AirKnob. Open the DMG and drag **AirKnob.app** to **Applications**. Eject the disk image, then open the app from Applications.
4. If the warning is only about an unverified developer or missing notarization, review [Apple’s instructions for opening a trusted app](https://support.apple.com/en-us/102445). After trying to open the app, you may see **System Settings → Privacy & Security → Open Anyway** for AirKnob. Use that option only after checking the source and the file. Leave system-wide security settings unchanged.

Developers can also [verify the app against the signed update ZIP](Updates.md#verify-the-files) using a trusted checkout of the release.

## Connect Music

The dial appears in the menu bar. Click **Open Music** if needed, then **Connect**. Allow AirKnob to control Music. Start a song and select one or more AirPlay speakers in the panel. Music handles playback. You can also listen on your Mac.

**Menu only** needs no Input Monitoring. To use an [optional hardware knob](../README.md#optional-controls), pair it in Bluetooth settings, select it under **HID knob** and click **Enable knob**. Grant Input Monitoring only if you want direct control. Wait for **Knob connected** before turning it.

## After an update

Settings and the selected knob are saved locally. A new ad hoc build may need fresh macOS consent. Quit any older copy and check **System Settings → Privacy & Security**.

- **Music** — Under **Automation**, allow AirKnob to control Music. If there’s no entry, open Music and click **Connect** in AirKnob.
- **Knob** — Under **Input Monitoring**, enable AirKnob and reopen it. If access still fails with the switch on, quit AirKnob, remove **only AirKnob** with **−**, add `/Applications/AirKnob.app` with **+**, enable it and reopen it. Keep your Bluetooth pairing.

If an output is missing, check Music’s own AirPlay menu and refresh AirKnob. Fixed-volume receivers may have no slider. For read-only checks, see [Checking permissions](Updates.md#checking-permissions).

---

## 安装与授权

[中文使用说明](使用说明.md) · [从源码构建](使用说明.md#从源码构建)

同一份安装包适用于 macOS 14 及以上的 Apple 芯片和 Intel Mac。**应用采用 Ad Hoc 签名，磁盘映像未签名，两者均未经 Apple 公证。** macOS 可能会阻止首次打开。请先确认你信任文件来源。

1. 从 [BrianCyan/AirKnob 发布页](https://github.com/BrianCyan/AirKnob/releases/latest)下载以 `-unnotarized.dmg` 结尾的文件。ZIP 用于应用内更新，源码包供开发者使用。
2. 如果 1.0.0 安装包在「下载」文件夹中，请在终端运行以下命令，核对输出与同一版本 **SHA256SUMS** 中 DMG 对应的值。

   ```sh
   shasum -a 256 "$HOME/Downloads/AirKnob-1.0.0-unnotarized.dmg"
   ```

   校验值可以发现文件变化，无法证明发布者身份。**如果校验不符、文件损坏、系统提示恶意软件或会损坏电脑，请停止安装。**
3. 退出旧版，打开 DMG，将 **AirKnob.app** 拖入「应用程序」。推出磁盘映像，从「应用程序」打开 AirKnob。
4. 仅当系统提示无法验证开发者或应用尚未公证，并且你已核对来源和文件时，才考虑按 [Apple 的安全说明](https://support.apple.com/zh-cn/102445)操作。尝试打开一次后，如「系统设置 → 隐私与安全性」中出现 AirKnob 对应的「仍要打开」，可单独确认本次打开。请保留系统全局安全设置。
5. 在菜单栏点旋钮图标。按提示打开「音乐」，点「连接」并允许控制「音乐」。播放一首歌，勾选想一起播放的多台 AirPlay 音箱。如果没有外接设备，也能用 Mac 播放。

开发者也可以用同一版本的可信源码[离线核验更新签名并比对 DMG 与 ZIP](Updates.md#verify-the-files)。

默认「无硬件」模式无需输入监控。使用实体旋钮时，先在蓝牙设置中配对，再到「HID 直读」里选择目标旋钮并点「启用直读」。仅在需要直读时授权，等显示「HID 直读中」再转动。

### 更新后无法控制

新构建可能需要重新授权。先退出旧版，再打开「系统设置 → 隐私与安全性」。

- **无法控制「音乐」**　到「自动化」中允许 AirKnob 控制「音乐」。如果没有记录，先打开「音乐」，再回到 AirKnob 点「连接」。
- **旋钮未接管**　在「输入监控」中开启 AirKnob 并重新打开应用。若开关已开仍然无效，退出 AirKnob，用 **−** 仅移除 AirKnob，再用 **+** 从「应用程序」添加 AirKnob，开启并重新打开。保留原来的蓝牙配对。
- **找不到音箱**　先检查「音乐」的隔空播放菜单，再回到 AirKnob 刷新。固定音量的接收设备可能没有滑块。
