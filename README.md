# 破空 MR · 破晓海岸

## [⬇️ 下载《破空 MR》参赛版 APK](https://github.com/warriorz007zn/skybreak-mr-pico/releases/download/v0.3.2/SkyBreak-MR-0.3.2-arm64.apk)

PICO Space Pro · Android ARM64 · v0.3.2 · [安装说明](#安装到-pico-space-pro) · [试玩指南](#试玩)

在 PICO Space Pro 上坐姿游玩的立体纵版射击游戏。战场竖立在正前方约 1.2 米处，双眼从不同角度观察海岸、编队和弹幕。驾驶 F-16 穿过港区，击破 TU-160「白天鹅」的掠空、裂翼和机甲三种形态。

本参赛版包含完整第一关，从机库出击到结算和模型展示。

## 技术栈

《破空 MR》采用 **Godot 4.6.3 + OpenXR** 开发，战斗逻辑、双目相机控制和手势交互主要用 **GDScript** 编写。

| 模块 | 技术与实现 |
| --- | --- |
| 运行平台 | **PICO Space Pro**，Android ARM64。游戏独占沉浸式空间，[启动时将战场定位在玩家正前方](sky-break-godot/mr/space.gd)，坐姿平视即可游玩。 |
| XR 接入 | 通过 **OpenXR** 获取头显姿态和手部关节位置。Android 构建使用 [Godot OpenXR Vendors 5.2.1](tools/mr/build_apk.py)，并在[导出配置](sky-break-godot/export_presets.cfg)中启用 PICO 插件。 |
| 双目渲染 | 使用 Godot 兼容性渲染器（**OpenGL ES 3**）。[左右眼相机](sky-break-godot/mr/stereo_stage.gd)从不同角度渲染同一个三维战场，弹幕和主角机的命中判定点按各自视角投影。 |
| 裸手操控 | 通过拇指与食指的指尖距离[识别捏合](sky-break-godot/mr/hand_pointer.gd)。默认模式下，捏合后用手的相对位移控制飞机，松开即停。 |

## 试玩

1. 在头显中开启手部追踪，面朝正前方坐好，启动《破空 MR》。按提示允许手部追踪。移动手让指针对准菜单，拇指和食指捏合确认。
2. 选 **开始游戏**。主角机自动开火，捏合后移动手来操纵飞机。松开即停，可以把手移回舒适位置再捏合。
3. 想先看完整流程，进入 **CPU 演示**，确认 CPU 水平为 **高级**，再选 **开始演示**。手动试玩时可在标题页开启无敌模式或无限生命。
4. 在 **设置** 中调整操控、手部灵敏度、立体深度和画质。飞行时可暂停、切换视角。通关后可拖动旋转模型，或重新出击。

| 操控 | 操作 |
| --- | --- |
| 捏合拖动（默认） | 捏住移动，松开即停 |
| 随手飞行 | 张手平移，手离开追踪范围即停 |
| 虚拟摇杆 | 靠近握柄至变绿，捏住后向任意方向推，松手回中 |
| 双速精飞 | 张手快速移动，捏合精细调整 |

## 安装到 PICO Space Pro

准备好随作品提供的 ARM64 APK，或按下节自行构建。按 [PICO 官方指南](https://developer-cn.picoxr.com/document/pico-cli-installation-guide.md) 安装 PICO CLI。头显开启开发者模式和 USB 调试，用数据线连接电脑并在头显内允许调试。

在同一终端先执行 `pico-cli device list --long`。将下面的设备 ID 和 APK 路径换成实际值，再逐行执行。核对型号后安装，安装成功且版本正确再启动。

```sh
TARGET="实际设备 ID"
APK="/实际路径/SkyBreak-MR.apk"
pico-cli device info --device "$TARGET"
pico-cli app install "$APK" --replace --device "$TARGET"
pico-cli app info com.warriorz007zn.skybreakmr --device "$TARGET"
pico-cli app launch com.warriorz007zn.skybreakmr --device "$TARGET"
```

同包名覆盖安装要求签名一致。看到标题画面后可拔线独立试玩。详见 [PICO CLI 命令参考](https://developer-cn.picoxr.com/document/pico-cli/command-reference/)。

## 从源码运行

以下命令均在仓库根目录执行。工程入口为 [mr/space.tscn](sky-break-godot/mr/space.tscn)。

**桌面检查**　安装 Godot 4.6.3 稳定版，将可执行文件加入 PATH。使用鼠标点击和拖动，检查菜单与关卡流程。裸手追踪、双目深度和实际流畅度以头显为准。

```sh
godot --headless --xr-mode off --path sky-break-godot --import
godot --xr-mode off --path sky-break-godot
```

**构建 APK**　准备 Python 3.10+、JDK 21、Android SDK Platform 36、Platform-Tools、Build-Tools 36.1.0 和 Godot 4.6.3 对应的导出模板（含 `android_source.zip`）。按 [Godot Android 导出指南](https://docs.godotengine.org/en/4.6/tutorials/export/exporting_for_android.html) 设置 Java、Android SDK 和本机调试签名。确保终端可执行 `godot`、`java`、`aapt`、`apksigner` 和 `zipalign`。

```sh
python3 -B tools/mr/fingerprint.py
python3 -B tools/mr/build_apk.py ../SkyBreak-MR.apk
```

构建脚本在临时目录中导出，默认使用本机调试签名。首次构建需要联网获取 Gradle 依赖和 [Godot OpenXR Vendors 5.2.1](https://github.com/GodotVR/godot_openxr_vendors/releases/tag/5.2.1-stable)。已有插件压缩包时可加 `--vendors-zip /实际路径/godotopenxrvendorsaddon.zip`，脚本会核对 SHA-256。修改游戏源码或资源后，用 `python3 -B tools/mr/fingerprint.py --write` 更新构建清单。

游戏使用 Noto CJK 字体子集，见[字体许可](sky-break-godot/assets/FONT-LICENSE.txt)。
