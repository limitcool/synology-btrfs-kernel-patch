# 群晖 Btrfs 内核补丁 - Linux 6.x 兼容方案

> 解决群晖 DSM 7.x Btrfs 卷在 Linux 6.x 内核上无法挂载的问题

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)
[![Kernel](https://img.shields.io/badge/Kernel-6.12.18-blue.svg)](https://kernel.org/)
[![DSM](https://img.shields.io/badge/DSM-7.x-orange.svg)](https://www.synology.com/)

## 📋 目录

- [问题描述](#问题描述)
- [解决方案](#解决方案)
- [兼容性](#兼容性)
- [快速开始](#快速开始)
- [开机自动挂载](#开机自动挂载)
- [内核升级处理](#内核升级处理)
- [重要提示](#重要提示)
- [技术细节](#技术细节)
- [故障排查](#故障排查)
- [参考资料](#参考资料)

## 问题描述

群晖 DSM 7.x 的 Btrfs 使用了自定义 root flag `0x400000000`，导致 Linux 内核 5.4+ 拒绝挂载，报错：

```
BTRFS critical: corrupt leaf: root=1 block=xxx slot=17, 
invalid root flags, have 0x400000000 expect mask 0x1000000000001
BTRFS error: open_ctree failed: -5
```

**影响范围**：
- 从群晖迁移到其他 Linux 系统（Ubuntu、Debian、FNOS 等）
- 在 Linux 系统上直接挂载群晖硬盘
- 使用 PVE 等虚拟化平台直通群晖硬盘

## 解决方案

本仓库提供了一个内核补丁，跳过 root flags 验证检查，允许 Linux 系统挂载群晖 Btrfs 卷。

**工作原理**：
- 修改 `fs/btrfs/tree-checker.c` 文件
- 注释掉 root flags 验证代码
- 重新编译 btrfs.ko 内核模块
- 替换系统的 btrfs 模块

### 为什么不用其他方法？

在找到内核补丁方案之前，我们尝试了以下方法，但都失败了：

#### ❌ 方案 1：删除群晖特殊子卷

**尝试操作**：
```bash
# 在群晖上执行
btrfs subvolume delete /volume2/@sharesnap/homes
rm /volume2/@sharesnap/@homes.meta
btrfs subvolume delete /volume2/@sharesnap
btrfs subvolume delete /volume2/@synologydrive/@sync
btrfs subvolume delete /volume2/@synologydrive/@tmp
btrfs subvolume delete /volume2/@synologydrive
btrfs subvolume delete /volume2/@img_bkp_cache
```

**结果**：
- ✅ 子卷删除成功
- ❌ 但 root tree 中的 `0x400000000` flag 未清除
- ❌ Linux 系统仍然无法挂载

**原因**：`0x400000000` flag 存储在 **root tree** 的 root item 中，是文件系统级别的元数据。删除子卷只删除了子卷本身，不会修改 root tree。

#### ❌ 方案 2：轻量级 Balance

**尝试操作**：
```bash
# 在群晖上执行
btrfs balance start -dusage=0 /volume2  # 数据块
btrfs balance start -musage=0 /volume2  # 元数据块
```

**结果**：
- `relocated 0 out of 111 chunks` - 没有空块
- ❌ flag 未清除
- ❌ Linux 系统仍然无法挂载

**原因**：轻量级 balance 只处理空块，不会重写包含 root tree 的元数据块。

#### ❌ 方案 3：完整 Metadata Balance

**尝试操作**：
```bash
# 在群晖上执行
btrfs balance start -m /volume2
```

**结果**：
- ⏳ Balance 执行完成（耗时约 20-30 分钟）
- ❌ flag 仍然存在
- ❌ Linux 系统仍然无法挂载

**原因**：虽然 metadata balance 会重写元数据块，但群晖的 btrfs-progs 工具在重写时仍然会保留 `0x400000000` flag，因为这是群晖自己的扩展。

#### ❌ 方案 4：使用旧内核挂载

**尝试操作**：
- 使用 Ubuntu 18.04 (Linux 4.15) 挂载
- 在旧内核上执行 balance

**结果**：
- ✅ 旧内核可以挂载（因为没有 flag 检查）
- ❌ 但 balance 后 flag 仍然存在
- ❌ 新内核仍然无法挂载

**原因**：即使在旧内核上执行 balance，btrfs-progs 工具仍然会保留群晖的自定义 flag。

### ✅ 最终方案：内核补丁

经过多次尝试，我们发现唯一可行的方案是**修改内核模块**，跳过 flag 验证检查。这个方案：

- ✅ 不修改数据，完全安全
- ✅ 可以正常挂载和使用
- ✅ 保留所有 Btrfs 功能（快照、压缩等）
- ⚠️ 需要每次内核升级后重新编译

## 兼容性

| 项目 | 版本/说明 |
|------|----------|
| **测试环境** | Linux 内核 6.12.18 |
| **理论支持** | Linux 内核 5.4+ |
| **群晖 DSM** | 7.x |
| **文件系统** | 群晖 DSM 创建的 Btrfs 卷 |
| **测试系统** | Ubuntu 18.04, FNOS |

## 快速开始

### 前置要求

- Linux 系统（Ubuntu、Debian、FNOS 等）
- root 权限
- 互联网连接（下载内核源码）
- 约 2GB 磁盘空间（编译临时文件）

### 1. 安装编译工具

```bash
sudo apt update
sudo apt install -y build-essential bc kmod cpio flex \
  libncurses5-dev libelf-dev libssl-dev dwarves bison
```

### 2. 下载内核源码

```bash
cd /tmp
wget https://cdn.kernel.org/pub/linux/kernel/v6.x/linux-6.12.18.tar.xz
tar xf linux-6.12.18.tar.xz
cd linux-6.12.18
```

> 💡 **提示**：如果你的内核版本不是 6.12.18，请替换为对应版本。查看内核版本：`uname -r`

### 3. 下载并应用补丁

```bash
wget https://raw.githubusercontent.com/limitcool/synology-btrfs-kernel-patch/main/btrfs-synology-compat.patch
patch -p1 < btrfs-synology-compat.patch
```

### 4. 编译 Btrfs 模块

```bash
# 复制当前内核配置
cp /boot/config-$(uname -r) .config

# 准备编译环境
make oldconfig
make prepare
make scripts

# 复制符号表（如果存在）
cp /lib/modules/$(uname -r)/build/Module.symvers . 2>/dev/null || true

# 编译 btrfs 模块
make M=fs/btrfs modules
```

编译完成后会生成 `fs/btrfs/btrfs.ko` 文件。

### 5. 替换内核模块

```bash
# 备份原始模块
sudo cp /lib/modules/$(uname -r)/kernel/fs/btrfs/btrfs.ko \
        /lib/modules/$(uname -r)/kernel/fs/btrfs/btrfs.ko.backup

# 卸载当前模块（确保没有 btrfs 文件系统被挂载）
sudo modprobe -r btrfs

# 替换模块
sudo cp fs/btrfs/btrfs.ko /lib/modules/$(uname -r)/kernel/fs/btrfs/
sudo depmod -a

# 加载新模块
sudo modprobe btrfs
```

### 6. 挂载群晖卷

```bash
# 如果使用群晖的 LVM 配置，先激活 LVM
sudo vgscan
sudo vgchange -ay

# 查看可用的卷
sudo lvs

# 创建挂载点
sudo mkdir -p /vol1 /vol2

# 挂载（根据实际设备名调整）
sudo mount /dev/mapper/vg1-volume_1 /vol1
sudo mount /dev/mapper/vg2-volume_2 /vol2

# 验证挂载
df -h | grep vol
```

## 开机自动挂载

编辑 `/etc/fstab` 文件：

```bash
sudo nano /etc/fstab
```

添加以下内容（根据实际设备名调整）：

```
# 群晖存储卷
/dev/mapper/vg1-volume_1  /vol1  btrfs  defaults,noatime  0  2
/dev/mapper/vg2-volume_2  /vol2  btrfs  defaults,noatime  0  2
```

测试自动挂载：

```bash
sudo umount /vol1 /vol2
sudo mount -a
df -h | grep vol
```

## 内核升级处理

当系统升级内核后（如从 6.12.18 升到 6.12.20），需要为新内核重新编译模块。

### 使用自动化脚本

下载并运行重建脚本：

```bash
wget https://raw.githubusercontent.com/limitcool/synology-btrfs-kernel-patch/main/rebuild-btrfs-module.sh
chmod +x rebuild-btrfs-module.sh
sudo ./rebuild-btrfs-module.sh
```

### 手动重新编译

重复[快速开始](#快速开始)中的步骤 2-5，使用新的内核版本。

## 重要提示

### ⚠️ 数据安全

- ✅ 补丁只是跳过验证检查，**不会修改你的数据**
- ✅ 原始数据完全不变
- ✅ 保留了原始模块备份
- ⚠️ 操作前请务必备份重要数据

### ⚠️ 内核更新

- 每次内核更新后都需要重新编译模块
- 保留补丁文件和重建脚本以备将来使用
- 建议在 `/root` 或 `/usr/local/src` 保存补丁文件

### ⚠️ 长期方案

**如果你需要长期使用，建议考虑以下方案**：

1. **迁移到 ext4**（推荐）
   - 兼容性最好
   - 不需要修改内核
   - 性能稳定

2. **文件级拷贝**
   - 使用 rsync 等工具拷贝数据
   - 避免直接挂载的兼容性问题

3. **继续使用 Btrfs**
   - 保留快照、压缩等特性
   - 需要每次内核升级后重新编译模块

## 技术细节

### 补丁内容

补丁注释掉了 `fs/btrfs/tree-checker.c` 中的 root flags 验证：

```c
/* Synology compatibility: ignore unknown flags (0x400000000) */
/*
if (unlikely(btrfs_root_flags(&ri) & ~valid_root_flags)) {
    generic_err(leaf, slot,
                "invalid root flags, have 0x%llx expect mask 0x%llx",
                btrfs_root_flags(&ri), valid_root_flags);
    return -EUCLEAN;
}
*/
```

### 为什么需要这个补丁？

1. **Linux 内核变更**：2020 年的 [commit 259ee775](https://github.com/torvalds/linux/commit/259ee7754b6793af8bdd77f9ca818bc41cfe9541) 加入了 root flags 严格检查
2. **群晖自定义扩展**：DSM 使用 `0x400000000` flag 标记特殊子卷（`@sharesnap`、`@img_bkp_cache`、`@synologydrive`）
3. **兼容性问题**：新内核拒绝挂载带有未知 flag 的 Btrfs

### 群晖特殊子卷

群晖 DSM 创建的特殊子卷：

- `@sharesnap` - 共享文件夹快照
- `@img_bkp_cache` - 镜像备份缓存
- `@synologydrive` - Synology Drive 数据
- `@syno` - 主数据卷

### Btrfs Balance 原理

**什么是 Balance？**

Balance 是 Btrfs 的一个维护操作，它会：
1. 从旧 chunk 读取数据
2. 写入新 chunk
3. 删除旧 chunk
4. **重写元数据**（包括 root tree）

**Balance 类型**：

| 命令 | 作用 | 速度 | 能否清除 flag |
|------|------|------|--------------|
| `-dusage=0` | 只处理空数据块 | 快 | ❌ 不能 |
| `-musage=0` | 只处理空元数据块 | 快 | ❌ 不能 |
| `-m` | 重写所有元数据 | 中等 | ❌ 不能 |
| 完整 balance | 重写所有数据和元数据 | 慢 | ❌ 不能 |

**为什么 Balance 无法清除 flag？**

即使 balance 重写了元数据，群晖的 btrfs-progs 工具在重写时仍然会保留 `0x400000000` flag，因为：
- 这是群晖的自定义扩展
- btrfs-progs 工具被群晖修改过
- 重写时会保留原有的 flag

因此，**唯一的解决方案是修改内核模块**，让它接受这个 flag。

## 故障排查

### 问题 1: 编译失败

**错误信息**：`make: *** [Makefile:xxx] Error 2`

**解决方法**：
1. 确认安装了所有编译工具
2. 检查内核版本是否匹配
3. 查看详细错误信息：`make M=fs/btrfs modules V=1`

### 问题 2: 模块加载失败

**错误信息**：`insmod: ERROR: could not insert module`

**解决方法**：
```bash
# 查看详细错误
dmesg | tail -20

# 检查模块依赖
modinfo fs/btrfs/btrfs.ko

# 确认内核版本匹配
uname -r
```

### 问题 3: 挂载失败，仍然报 "invalid root flags"

**原因**：使用了原始的 btrfs.ko 模块

**解决方法**：
```bash
# 确认当前模块
ls -lh /lib/modules/$(uname -r)/kernel/fs/btrfs/btrfs.ko*

# 检查模块是否被替换
md5sum /lib/modules/$(uname -r)/kernel/fs/btrfs/btrfs.ko
md5sum /lib/modules/$(uname -r)/kernel/fs/btrfs/btrfs.ko.backup

# 重新加载模块
sudo modprobe -r btrfs
sudo modprobe btrfs
```

### 问题 4: LVM 卷未激活

**症状**：`ls /dev/mapper/` 看不到 vg1-volume_1 和 vg2-volume_2

**解决方法**：
```bash
# 扫描并激活 LVM
sudo vgscan
sudo vgchange -ay

# 查看卷状态
sudo lvs
sudo vgs
```

### 问题 5: 权限问题

**症状**：挂载后无法访问文件

**解决方法**：
```bash
# 修改权限
sudo chown -R 1000:1000 /vol1/your-folder
sudo chmod -R 755 /vol1/your-folder
```

## 恢复原始模块

如果需要恢复原始的 btrfs 模块：

```bash
sudo modprobe -r btrfs
sudo cp /lib/modules/$(uname -r)/kernel/fs/btrfs/btrfs.ko.backup \
        /lib/modules/$(uname -r)/kernel/fs/btrfs/btrfs.ko
sudo depmod -a
sudo modprobe btrfs
```

## 参考资料

- [Linux 内核提交 259ee775](https://github.com/torvalds/linux/commit/259ee7754b6793af8bdd77f9ca818bc41cfe9541) - 引入 root flags 验证
- [Btrfs 文档](https://btrfs.readthedocs.io/)
- [群晖 DSM 文档](https://www.synology.com/zh-cn/support/documentation)

## 许可证

MIT License - 详见 [LICENSE](LICENSE) 文件

## 贡献

欢迎提交 Issue 和 Pull Request！

如果这个项目帮助了你，请给个 ⭐️ Star！

## 致谢

感谢所有为解决这个问题做出贡献的开发者和社区成员。

---

**维护者**: [@limitcool](https://github.com/limitcool)
