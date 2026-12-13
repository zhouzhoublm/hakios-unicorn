# hakios-arm64e-unicorn：在小米 12S Pro 上运行 iOS 26

[English](README.md) | 简体中文

在小米 12S Pro（代号 `unicorn`，骁龙 8+ Gen 1 / SM8475）上启动 Apple 开源的 XNU 内核
（xnu-12377.121.6，即 iOS 26 的内核），并在其上运行 iOS 26 的 arm64e 用户态。

本项目基于 [dada 移植](https://github.com/superboyyy/hakios-arm64e-dada)（小米 15 / SM8750），
而 dada 移植建立在 [HakiOS](https://github.com/oosexgang/hakios-xnu-kernel) 之上；这里加入了本机的板级支持。

> 实验性项目，且尚处早期：板级实测数据与构建脚手架已就位，但内核还没有在这台手机上跑起来。
> 需要解锁 bootloader，可能造成数据丢失。请确认你能接受风险后再尝试。

## 状态

| 部分 | 状态 |
| --- | --- |
| PAC / arm64e 可行性 | **已在真机确认**：8 个核全部报告 `paca` 与 `pacg`，`HAS_STD_PAC` 的 arm64e 内核可原生运行（见 `docs/UNICORN.md`） |
| 板级数据 | 已从本机 live 设备树实测：内存窗口、GIC、UFS、splash、CPU 拓扑 |
| 内核与 loader | 沿用 dada 移植，未改动；已在 `xnuloader` 注册 unicorn 设备描述 |
| UEFI | `unicornPkg` 由 Mu-Silicium 的 `ingresPkg`（同为 taro 平台）派生；内存映射待真机确认 |
| 真机内核 | 尚未 |
| iOS 镜像 | 尚未构建 |

dada 移植自身做到的程度（主屏、GPU、音频、蓝牙）是本项目要达到的上限；目前还没有一项在本机得到验证。

## 目录

| 目录 | 内容 | 许可证 |
| --- | --- | --- |
| `kernel/` | `xnu-12377.121.6-dada.patch`：相对 Apple xnu-12377.121.6 的全部内核改动；`apply.sh` 生成内核源码树 | APSL 2.0 |
| `base/` | 带 dada 改动的 HakiOS 内核仓：EFI loader（`xnuloader/`）、构建与刷机脚本（`tools/unicorn-*.sh`）、设备配置、文档 | 同 HakiOS（APSL 2.0） |
| `userland/` | 带 dada 改动的 HakiOS 用户态：iOS 26 bring-up、注入、Metal 插件、音频 HAL 插件 | 同 HakiOS（APSL 2.0） |
| `uefi-unicorn/` | unicorn 的 UEFI：从 Mu-Silicium `ingresPkg` 派生 `unicornPkg`、启动 XNU loader 的补丁、构建环境 Dockerfile | BSD-2-Clause-Patent |
| `gpu2/` | GPU 路径：metal2vulkan、UniXNU NativeMetal、Mesa Turnip 的补丁与构建脚本 | 各补丁沿用被改项目的许可证（见 NOTICE.md） |
| `tools/` | `export-from-work.sh` 从工作树导出本仓库；`check-publishable.sh` 在提交前检查不该公开的内容 | MIT |

## 从哪里看起

- `docs/UNICORN.md` —— 本机所有实测数据、PAC 裁决、板级事实，以及本机专属的移植清单。
- `base/docs/PORTING.md` —— 从 HakiOS 继承的移植方法。
- `base/docs/ARM64E.md` —— 内核里的 arm64e 工作，以及 iOS 26 的 rebase 记录。

## 构建

内核（Linux 或 WSL2；需要 theos 的 cctools 与 iPhoneOS 16.5 SDK）：

```sh
cd base
xnu/apply.sh
xnu-deps/setup.sh
./xnu-build.sh -j8 -k
tools/unicorn-build.sh loader      # XNU loader 与启动镜像
```

UEFI：

```sh
uefi-unicorn/apply.sh
docker build -t hakios-uefi -f uefi-unicorn/Dockerfile $HOME/unicorn-uefi-build
```

GitHub 上的 `kernel` 与 `uefi` 工作流在 runner 上做同样的事，均需手动触发（`workflow_dispatch`）。

## 不包含什么

本仓库不包含任何来自 Apple、高通、小米或第三方的二进制与固件。设备树、IPSW、GPU/ADSP/Wi-Fi 固件、
iOS 镜像都从手机读取并在本地准备；`tools/check-publishable.sh` 与 `validate` 工作流会检查不应公开的内容。

## 致谢

- [dada 移植](https://github.com/superboyyy/hakios-arm64e-dada)：本仓库改编自它的架构；它的
  `HISTORY.txt` 与 `docs/ARM64E.md` 是新板子的地图。
- [HakiOS](https://github.com/oosexgang/hakios-xnu-kernel)：那项工作的基础。
- [ios-unicorn](https://github.com/zhouzhoublm/ios-unicorn)：本机的硬件事实来源，从 live 设备树到
  FocalTech 触摸、Adreno 730 的 bring-up 记录。
- [Project-Silicium/Mu-Silicium](https://github.com/Project-Silicium/Mu-Silicium)：UEFI。
- Apple 的开源发布（xnu、IOHIDFamily、libpthread、hfs）、BearSSL，以及高通/小米公开的 Linux 内核源码。
